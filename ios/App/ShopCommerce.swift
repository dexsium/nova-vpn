import SwiftUI
import NovaCore

struct StoreTopUp:View {
    var body:some View {
        List {
            StorePage("balance/payment-methods",[Cabinet.PaymentMethod].self) {methods in
                let enabled = methods.filter(\.isAvailable)
                if enabled.isEmpty {StoreNotice(text:"Сейчас нет доступных способов оплаты.")}
                ForEach(enabled) {method in
                    NavigationLink {InvoiceForm(method:method)} label:{
                        VStack(alignment:.leading,spacing:4) {
                            Text(method.name)
                            Text("От "+shopMoney(method.minAmountKopeks)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }.navigationTitle("Пополнить баланс").navigationBarTitleDisplayMode(.inline)
    }
}

private struct InvoiceForm:View {
    let method:Cabinet.PaymentMethod
    @EnvironmentObject var shop:Shop
    @EnvironmentObject var m:Model
    @Environment(\.openURL) private var openURL
    @State private var amount = ""
    @State private var email = ""
    @State private var option = ""
    @State private var confirm = false
    @State private var payment:Cabinet.Payment?
    @State private var info:String?
    private var kopeks:Int? {
        guard let rubles = Int(amount), (1...20_000_000).contains(rubles) else {return nil}
        let value = rubles*100
        guard value >= method.minAmountKopeks,value <= method.maxAmountKopeks else {return nil}
        return value
    }
    var body:some View {
        Form {
            Section(method.name) {
                if let payment {
                    LabeledContent("Сумма",value:shopMoney(kopeks ?? 0))
                    if let url = payment.link {
                        Button("Перейти к оплате") {shop.paymentOpened();openURL(url)}
                    } else if let payload = payment.qrPayload, !payload.isEmpty {
                        Text("Данные для оплаты").font(.caption)
                        Text(payload).textSelection(.enabled).privacySensitive()
                    } else {StoreNotice(text:"Ссылка для оплаты недоступна. Проверьте историю операций.")}
                    StoreNotice(text:"Счёт создан. После оплаты проверьте зачисление на баланс.")
                    Button("Обновить баланс") {Task {await shop.reload(m)}}
                        .disabled(shop.loading)
                    if let user = shop.profile {LabeledContent("Баланс",value:shopMoney(user.balanceKopeks))}
                } else {
                    TextField("Сумма в рублях",text:$amount).keyboardType(.numberPad)
                    Text(shopMoney(method.minAmountKopeks)+" – "+shopMoney(method.maxAmountKopeks))
                        .font(.caption).foregroundStyle(.secondary)
                    if let options = method.options,!options.isEmpty {
                        Picker("Способ",selection:$option) {
                            Text("Выберите").tag("")
                            ForEach(options) {Text($0.name).tag($0.id)}
                        }
                    }
                    if method.id != "telegram_stars" {
                        TextField("Email для чека, если нужен",text:$email)
                            .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    Button("Создать счёт"){confirm = true}
                        .disabled(kopeks == nil || (method.options?.isEmpty == false && option.isEmpty) || shop.changing)
                }
            }
            if shop.changing {ProgressView()}
            if let info {StoreNotice(text:info)}
        }
        .navigationTitle("Пополнение")
        .confirmationDialog("Создать счёт на "+shopMoney(kopeks ?? 0)+"?",isPresented:$confirm,titleVisibility:.visible) {
            Button("Создать счёт") {Task {await submit()}}
        }
    }
    @MainActor private func submit() async {
        guard let kopeks,payment == nil else {return}
        info = nil
        do {
            try await shop.runChange {
                var body:[String:Any] = ["amount_kopeks":kopeks]
                let stars = method.id == "telegram_stars"
                if !stars {
                    body["payment_method"] = method.id
                    if !option.isEmpty {body["payment_option"] = option}
                    let address = email.trimmingCharacters(in:.whitespacesAndNewlines)
                    if !address.isEmpty {body["customer_email"] = address}
                }
                payment = try await shop.call(stars ? "balance/stars-invoice" : "balance/topup",Cabinet.Payment.self,verb:"POST",data:body)
            }
        } catch {info = Shop.message(error)}
    }
}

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
