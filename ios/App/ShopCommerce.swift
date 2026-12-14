import SwiftUI
import NovaCore

struct StorePlans:View {
    let item:Cabinet.Membership?
    @EnvironmentObject var shop:Shop
    @EnvironmentObject var m:Model
    @Environment(\.dismiss) private var dismiss
    @State private var pending:Order?
    @State private var info:String?
    @State private var busy = false
    @State private var done = false
    private struct Order:Identifiable {
        let id = UUID()
        let title,path:String
        let price:Int
        let body:[String:Any]
    }
    private var switching:Bool {item?.active == true && item?.isTrial != true && item?.tariffId != nil}
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    @State private var revision = UUID()
    private var inactive:Bool {busy || shop.changing || done || pending != nil}

    var body:some View {
        ScrollView(showsIndicators:false) {
            VStack(alignment:.leading,spacing:20) {
                Text(item == nil ? "Тарифы" : "Тариф и продление")
                    .font(.title.bold()).accessibilityAddTraits(.isHeader)
                balanceCard.padding(.top,-6)
                if let item {renewal(item)}
                offers
            }
            .padding(.horizontal,19).padding(.top,5).padding(.bottom,24)
            .frame(maxWidth:544,alignment:.leading).frame(maxWidth:.infinity)
        }
        .background(PlanNight().ignoresSafeArea())
        .foregroundStyle(.white).tint(.profileAccent)
        .buttonStyle(.plain)
        .disabled(inactive)
        .overlay {
            if busy || shop.changing {
                ProgressView().padding(18).background(.regularMaterial,in:RoundedRectangle(cornerRadius:15))
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible,for:.navigationBar)
        .toolbarBackground(.automatic,for:.navigationBar)
        .refreshable {
            guard !inactive else {return}
            await shop.reload(m)
            revision = UUID()
        }
        .fullScreenCover(item:$pending) {order in
            PlanConfirmation(title:order.title,price:order.price,cancel:{pending = nil}) {
                guard pending?.id == order.id,!busy,!shop.changing,phase == .active else {return}
                pending = nil
                Task {await submit(order)}
            }
        }
        .onChange(of:phase) {if $0 == .background {pending = nil}}
        .alert("Магазин",isPresented:Binding(get:{info != nil},set:{if !$0 {info = nil}})) {
            Button("OK"){if done {dismiss()}}
        } message:{Text(info ?? "")}
    }

    private var balanceCard:some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading,spacing:12)) :
            AnyLayout(HStackLayout(spacing:8))
        return layout {
            VStack(alignment:.leading,spacing:2) {
                Text("Баланс").font(.subheadline).foregroundStyle(.white.opacity(0.82))
                Text(shop.profile.map{shopMoney($0.balanceKopeks)} ?? "—")
                    .font(.title.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.52)
                    .privacySensitive()
            }.frame(maxWidth:.infinity,alignment:.leading)
            NavigationLink(value:ProfileRoute.topUp) {
                Text("Пополнить").font(.subheadline.weight(.medium))
                    .padding(.horizontal,13).padding(.vertical,7)
                    .background(LinearGradient(colors:[.white.opacity(0.22),.indigo.opacity(0.75)],
                                               startPoint:.topLeading,endPoint:.bottomTrailing),in:Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.55),lineWidth:0.6))
                    .frame(minHeight:44)
            }.fixedSize(horizontal:true,vertical:false)
        }
        .padding(.horizontal,18).padding(.vertical,12)
        .frame(maxWidth:.infinity,minHeight:78)
        .background(PlanGlass(highlight:true))
    }

    private func renewal(_ current:Cabinet.Membership) -> some View {
        VStack(alignment:.leading,spacing:10) {
            ViewThatFits(in:.horizontal) {
                HStack(spacing:20) {
                    Text("Продление").font(.title3.bold())
                    Text("Текущий тариф").font(.footnote).foregroundStyle(Color.novaMuted)
                }.fixedSize(horizontal:true,vertical:false)
                Text("Продление").font(.title3.bold())
            }.accessibilityAddTraits(.isHeader)
            Text(verbatim:current.title).font(.headline)
            if current.isTrial == true {
                StoreNotice(text:"Выберите платный тариф ниже.")
            } else {
                StorePage(shopPath("subscription/renewal-options",current.id),[Cabinet.Renewal].self) {periods in
                    if periods.isEmpty {StoreNotice(text:"Нет доступных периодов продления.")}
                    else {
                        periodGrid(periods.map{($0.periodDays,$0.priceKopeks)}) {days,price in
                            pending = Order(title:"Продлить «\(current.title)» на \(PlanText.duration(days))?",
                                path:shopPath("subscription/renew",current.id),price:price,
                                body:["period_days":days,"subscription_id":current.id])
                        }.background(PlanGlass())
                    }
                }.id(revision)
            }
        }
    }

    private func periodGrid(_ values:[(Int,Int)],select:@escaping (Int,Int)->Void) -> some View {
        let columns = typeSize.isAccessibilitySize ? 1 : min(3,max(values.count,1))
        return Grid(horizontalSpacing:0,verticalSpacing:0) {
            ForEach(Array(stride(from:0,to:values.count,by:columns)),id:\.self) {start in
                if start > 0 {line.gridCellUnsizedAxes(.horizontal)}
                GridRow {
                    ForEach(0..<columns,id:\.self) {offset in
                        if start+offset < values.count {
                            let (days,price) = values[start+offset]
                            Button {select(days,price)} label:{
                                VStack(spacing:4) {
                                    Text(PlanText.duration(days)).font(.subheadline).foregroundStyle(Color.novaViolet)
                                    Text(shopMoney(price)).font(.title3.bold()).monospacedDigit()
                                }.lineLimit(1).minimumScaleFactor(0.6)
                                    .padding(.horizontal,5).frame(maxWidth:.infinity,minHeight:74)
                                    .contentShape(Rectangle())
                            }
                            .disabled(price < 0 || days <= 0)
                            .overlay(alignment:.leading) {
                                if offset != 0 {Rectangle().fill(Color.profileAccent.opacity(0.35)).frame(width:0.6).padding(.vertical,11)}
                            }
                        } else {Color.clear.gridCellUnsizedAxes(.vertical)}
                    }
                }
            }
        }
    }

    private var offers:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(switching ? "Смена тарифа" : "Выбор тарифа")
                .font(.title3.bold()).accessibilityAddTraits(.isHeader)
            StorePage(shopPath("subscription/purchase-options",item?.id),Cabinet.Offers.self) {offers in
                let plans = (offers.tariffs ?? []).filter {$0.isAvailable != false && !(switching && $0.id == item?.tariffId)}
                if plans.isEmpty {
                    StoreNotice(text:"Других готовых тарифов нет.")
                    Link("Открыть веб-кабинет",destination:Cabinet.home)
                }
                ForEach(plans) {plan in planCard(plan)}
            }.id(revision)
        }
    }

    private var line:some View {Rectangle().fill(Color.profileAccent.opacity(0.28)).frame(height:0.6)}
    private func detail(_ name:String,_ value:String) -> some View {
        HStack {
            Text(name)
            Spacer(minLength:12)
            Text(verbatim:value).foregroundStyle(.white.opacity(0.73)).multilineTextAlignment(.trailing)
        }.font(.subheadline).padding(.vertical,6)
    }
    private func planCard(_ plan:Cabinet.Plan) -> some View {
        VStack(alignment:.leading,spacing:0) {
            Text(verbatim:plan.name).font(.title3.bold()).padding(.vertical,9)
                .accessibilityAddTraits(.isHeader)
            line
            detail("Трафик",plan.trafficLimitLabel ?? "—")
            line
            detail("Устройства",plan.deviceLimit.map{$0 > 0 ? String($0) : "Без лимита"} ?? "—")
            if plan.isDaily == true,let price = plan.dailyPriceKopeks {
                line
                detail("Ежедневно",shopMoney(price))
            }
            line
            if switching || plan.isDaily == true {
                Button {Task {await preview(plan,days:1)}} label:{
                    HStack {
                        Text(switching ? "Рассчитать переход" : "Рассчитать покупку")
                        Spacer()
                        Image(systemName:"chevron.right")
                    }.font(.subheadline.weight(.medium)).foregroundStyle(Color.novaViolet)
                        .frame(minHeight:44).contentShape(Rectangle())
                }
            } else if plan.periods.isEmpty {
                Link("Выбрать параметры в магазине",destination:Cabinet.home).frame(minHeight:44)
            } else {
                periodGrid(plan.periods.map{($0.days,$0.priceKopeks)}) {days,_ in
                    Task {await preview(plan,days:days)}
                }
            }
        }.padding(.horizontal,16).background(PlanGlass())
    }
    @MainActor private func preview(_ plan:Cabinet.Plan,days:Int) async {
        guard !inactive,phase == .active else {return}
        busy = true
        defer {busy = false}
        let base = switching ? "subscription/tariff/switch" : "subscription/purchase-tariff"
        let target = switching || item?.tariffId == plan.id ? item?.id : nil
        var body:[String:Any] = ["tariff_id":plan.id,"period_days":days]
        if let target {body["subscription_id"] = target}
        if !switching,let count = plan.deviceLimit,count > 0 {body["selected_device_limit"] = count}
        do {
            let quote = try await shop.call(shopPath(base+"/preview",target),Cabinet.Quote.self,verb:"POST",data:body)
            guard let price = quote.price,price >= 0,let balance = quote.balanceKopeks else {throw ShopFailure.invalid}
            if quote.recurrentCheckoutPending == true {info = "Предыдущая оплата ещё обрабатывается.";return}
            guard price <= balance,quote.canSwitch != false else {
                info = "Проверьте условия перехода и баланс. Требуется "+shopMoney(price)+", доступно "+shopMoney(balance)+"."
                return
            }
            var title = PlanText.confirmation(plan.name,switching:switching,days:days)
            if plan.isDaily == true,let daily = quote.nextDailyChargeKopeks ?? plan.dailyPriceKopeks {
                title += "\nДалее ежедневно "+shopMoney(daily)
            }
            if !switching {
                body["checkout_id"] = UUID().uuidString
                if body["selected_device_limit"] != nil {
                    guard let key = quote.quoteId else {throw ShopFailure.invalid}
                    body["quote_id"] = key
                }
            }
            guard !Task.isCancelled,phase == .active,!shop.locked else {return}
            pending = Order(title:title,path:shopPath(base,target),price:price,body:body)
        } catch {info = Shop.message(error)}
    }
    @MainActor private func submit(_ order:Order) async {
        guard !done,!busy,!shop.changing,!shop.locked,phase == .active else {return}
        busy = true
        defer {busy = false}
        do {
            try await shop.runChange {
                let result = try await shop.call(order.path,Cabinet.Result.self,verb:"POST",data:order.body)
                guard result.success == true || (result.success == nil && result.amountPaidKopeks != nil) else {
                    throw ShopFailure.notice("Операция не подтверждена. Проверьте историю и баланс.")
                }
                done = true
                await shop.reload(m,forceImport:true)
                info = "Операция выполнена. Данные подписки можно проверить в профиле."
            }
        } catch {info = Shop.message(error)}
    }
}

private struct PlanNight:View {
    var body:some View {
        ZStack {
            Color(red:0.008,green:0.015,blue:0.073)
            RadialGradient(colors:[.blue.opacity(0.16),.clear],center:.top,startRadius:4,endRadius:410)
            RadialGradient(colors:[.indigo.opacity(0.13),.clear],center:.bottomTrailing,startRadius:0,endRadius:400)
        }
    }
}

private struct PlanGlass:View {
    var highlight = false
    var radius:CGFloat = 13
    var body:some View {
        let shape = RoundedRectangle(cornerRadius:radius,style:.continuous)
        ZStack {
            LinearGradient(colors:[Color(red:0.095,green:0.13,blue:0.26),
                                   Color(red:0.048,green:0.074,blue:0.17),
                                   Color(red:0.11,green:0.15,blue:0.30)],startPoint:.topLeading,endPoint:.bottomTrailing)
            RadialGradient(colors:[.blue.opacity(highlight ? 0.48 : 0.13),.clear],
                           center:UnitPoint(x:highlight ? 0.25 : 0.72,y:-0.35),startRadius:0,endRadius:175)
            if highlight {
                LinearGradient(colors:[.clear,.white.opacity(0.065),.clear,.indigo.opacity(0.16)],
                               startPoint:.bottom,endPoint:.topTrailing)
            }
        }.clipShape(shape)
            .overlay(shape.strokeBorder(LinearGradient(colors:[.profileAccent,.white.opacity(0.2),.profileAccent.opacity(0.7)],
                                                        startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:0.7))
    }
}

private struct PlanConfirmation:View {
    let title:String
    let price:Int
    let cancel,confirm:()->Void
    @Environment(\.dynamicTypeSize) private var typeSize
    var body:some View {
        if #available(iOS 16.4,*) {
            dialog.presentationBackground(.clear)
        } else {
            dialog.background(PlanNight().ignoresSafeArea())
        }
    }
    private var dialog:some View {
        ZStack {
            Color.black.opacity(0.66).ignoresSafeArea().onTapGesture(perform:cancel)
            ViewThatFits(in:.vertical) {
                panel.fixedSize(horizontal:false,vertical:true)
                ScrollView(showsIndicators:false) {panel}
            }
            .padding(.horizontal,30).frame(maxWidth:510)
        }
        .foregroundStyle(.white).buttonStyle(.plain)
        .interactiveDismissDisabled()
        .accessibilityAction(.escape, cancel)
    }
    private var panel:some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing:10)) : AnyLayout(HStackLayout(spacing:8))
        return VStack(spacing:16) {
            Text(verbatim:title).font(.title3.bold()).multilineTextAlignment(.center)
                .minimumScaleFactor(0.84).accessibilityAddTraits(.isHeader)
            layout {
                Text("Будет списано с баланса").font(.subheadline)
                    .foregroundStyle(.white.opacity(0.78)).frame(maxWidth:.infinity,alignment:.leading)
                Text(shopMoney(price)).font(.title2.bold()).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.65).layoutPriority(1)
            }
            .padding(.horizontal,12).padding(.vertical,9)
            .background(.white.opacity(0.035),in:RoundedRectangle(cornerRadius:9))
            .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(Color.profileAccent.opacity(0.33),lineWidth:0.7))
            layout {
                Button(action:cancel) {
                    Text("Отмена").foregroundStyle(Color.novaMuted).frame(maxWidth:.infinity,minHeight:44)
                        .contentShape(Rectangle()).overlay(RoundedRectangle(cornerRadius:13).strokeBorder(Color.novaViolet,lineWidth:0.85))
                }
                Button(action:confirm) {
                    Text("Подтвердить").frame(maxWidth:.infinity,minHeight:44)
                        .background(LinearGradient(colors:[Color.novaViolet,Color(red:0.30,green:0.38,blue:0.92)],
                                                   startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:13))
                        .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(Color.white.opacity(0.55),lineWidth:0.7))
                }
            }.font(.headline).minimumScaleFactor(0.72)
        }
        .padding(.horizontal,15).padding(.vertical,21)
        .background(PlanGlass(highlight:true,radius:23))
        .overlay(RoundedRectangle(cornerRadius:23).strokeBorder(Color.novaViolet,lineWidth:0.9))
        .shadow(color:.black.opacity(0.38),radius:20,y:10)
    }
}
