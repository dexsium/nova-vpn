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
    var body:some View {
        List {
            if let user = shop.profile {
                LabeledContent("Баланс",value:shopMoney(user.balanceKopeks))
            }
            NavigationLink("Пополнить баланс") {StoreTopUp()}
            if let item {
                Section("Продлить · "+item.title) {
                    if item.isTrial == true {
                        StoreNotice(text:"Выберите платный тариф ниже.")
                    } else {
                        StorePage(shopPath("subscription/renewal-options",item.id),[Cabinet.Renewal].self) {periods in
                            if periods.isEmpty {StoreNotice(text:"Нет доступных периодов продления.")}
                            ForEach(periods) {period in
                                Button("\(period.periodDays) дн. · "+shopMoney(period.priceKopeks)) {
                                    pending = Order(title:"Продлить «\(item.title)» на \(period.periodDays) дн.",
                                                    path:shopPath("subscription/renew",item.id),price:period.priceKopeks,
                                                    body:["period_days":period.periodDays,"subscription_id":item.id])
                                }
                            }
                        }
                    }
                }
            }
            StorePage(shopPath("subscription/purchase-options",item?.id),Cabinet.Offers.self) {offers in
                let plans = (offers.tariffs ?? []).filter {$0.isAvailable != false && !(switching && $0.id == item?.tariffId)}
                if plans.isEmpty {
                    StoreNotice(text:"Других готовых тарифов нет.")
                    Link("Открыть веб-кабинет",destination:Cabinet.home)
                }
                ForEach(plans) {plan in
                    Section(plan.name) {
                        if let traffic = plan.trafficLimitLabel {LabeledContent("Трафик",value:traffic)}
                        if let limit = plan.deviceLimit {LabeledContent("Устройства",value:limit > 0 ? String(limit) : "Без лимита")}
                        if plan.isDaily == true,let price = plan.dailyPriceKopeks {
                            LabeledContent("Ежедневно",value:shopMoney(price))
                        }
                        if switching {
                            Button("Рассчитать переход"){Task {await preview(plan,days:1)}}
                        } else if plan.isDaily == true {
                            Button("Рассчитать покупку"){Task {await preview(plan,days:1)}}
                        } else if plan.periods.isEmpty {
                            Link("Выбрать параметры в магазине",destination:Cabinet.home)
                        } else {
                            ForEach(plan.periods) {period in
                                Button("\(period.days) дн. · "+shopMoney(period.priceKopeks)) {
                                    Task {await preview(plan,days:period.days)}
                                }
                            }
                        }
                    }
                }
            }
        }
        .disabled(busy || shop.changing || done)
        .overlay {if busy || shop.changing {ProgressView().padding().background(.regularMaterial,in:RoundedRectangle(cornerRadius:12))}}
        .navigationTitle(switching ? "Управление тарифом" : "Тарифы").navigationBarTitleDisplayMode(.inline)
        .alert(item:$pending) {order in
            Alert(title:Text(order.title),message:Text("С баланса будет списано "+shopMoney(order.price)+"."),
                  primaryButton:.default(Text("Подтвердить")){Task {await submit(order)}},secondaryButton:.cancel(Text("Отмена")))
        }
        .alert("Магазин",isPresented:Binding(get:{info != nil},set:{if !$0 {info = nil}})) {
            Button("OK"){if done {dismiss()}}
        } message:{Text(info ?? "")}
    }
    @MainActor private func preview(_ plan:Cabinet.Plan,days:Int) async {
        guard !busy,!shop.changing else {return}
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
            var title = switching ? "Перейти на «\(plan.name)»" : "Купить «\(plan.name)» на \(days) дн."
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
            pending = Order(title:title,path:shopPath(base,target),price:price,body:body)
        } catch {info = Shop.message(error)}
    }
    @MainActor private func submit(_ order:Order) async {
        guard !done,!busy else {return}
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
