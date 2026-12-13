import SwiftUI
import NovaCore

struct StoreDevices:View {
    @EnvironmentObject var shop:Shop
    let item:Cabinet.Membership
    @State private var removing:Cabinet.Device?
    @State private var version = UUID()
    @State private var notice:String?
    var body:some View {
        List {
            if let notice {StoreNotice(text:notice)}
            StorePage(shopPath("subscription/devices",item.id),Cabinet.Devices.self) {list in
                LabeledContent("Устройств",value:String(list.total ?? list.devices.count))
                if list.devices.isEmpty {Text("Список пуст. Если устройство уже подключено, обновите данные.").foregroundStyle(.secondary)}
                ForEach(list.devices) {device in
                    HStack {
                        VStack(alignment:.leading,spacing:4) {
                            Text(device.localName ?? device.deviceModel ?? "Устройство").bold()
                            Text([device.platform,device.createdAt.map {shopDate($0)}].compactMap{$0}.joined(separator:" · ")).font(.caption)
                        }
                        Spacer()
                        Button(role:.destructive) {removing = device} label:{Label("Удалить",systemImage:"trash").labelStyle(.iconOnly)}
                            .buttonStyle(.borderless).disabled(shop.changing || device.escapedID == nil)
                    }
                }
            }.id(version)
        }
        .navigationTitle("Устройства")
        .refreshable {version = UUID()}
        .alert(item:$removing) {device in
            Alert(title:Text("Удалить устройство?"),message:Text(device.localName ?? device.deviceModel ?? "Устройство может потерять доступ к подписке."),
              primaryButton:.destructive(Text("Удалить")){Task {await remove(device)}},secondaryButton:.cancel(Text("Отмена")))
        }
    }
    private func remove(_ device:Cabinet.Device) async {
        guard let escaped = device.escapedID else {return}
        do {
            try await shop.runChange {
                let result = try await shop.call(shopPath("subscription/devices/"+escaped,item.id),Cabinet.Result.self,verb:"DELETE")
                guard result.success == true else {throw ShopFailure.invalid}
                version = UUID()
                notice = "Устройство удалено."
            }
        } catch {notice = Shop.message(error)}
    }
}

struct StoreHistory:View {
    @State private var page = 1
    @State private var version = UUID()
    var body:some View {
        List {
            StorePage("balance/transactions?page=\(page)",Cabinet.Transactions.self) {history in
                if history.items.isEmpty {Text("Операций пока нет.")}
                ForEach(history.items) {item in
                    VStack(alignment:.leading,spacing:6) {
                        Text(item.description ?? item.paymentMethod ?? item.type ?? "Операция")
                        Text(shopMoney(item.amountKopeks)).font(.headline)
                        Text(shopDate(item.createdAt) + (item.isCompleted == false ? " · Не завершена" : "")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                PageControls(page:$page,pages:history.pages)
            }.id("\(page)/\(version)")
        }.navigationTitle("Операции").refreshable {page = 1;version = UUID()}
    }
}
private struct PageControls:View {
    @Binding var page:Int
    let pages:Int
    var body:some View {
        if pages > 1 {
            HStack {
                Button("Назад") {page -= 1}.disabled(page == 1)
                Spacer()
                Text("\(page) / \(pages)")
                Spacer()
                Button("Далее") {page += 1}.disabled(page >= pages)
            }.buttonStyle(.borderless)
        }
    }
}
struct StorePromo:View {
    @EnvironmentObject var shop:Shop
    @EnvironmentObject var m:Model
    @State private var code = ""
    @State private var target:Int?
    @State private var note:String?
    var body:some View {
        Form {
            TextField("Промокод",text:$code).autocorrectionDisabled().textInputAutocapitalization(.never)
            if shop.plans.count > 1 {
                Picker("Подписка",selection:$target) {
                    Text("Выберите подписку").tag(nil as Int?)
                    ForEach(shop.plans){Text($0.title).tag(Optional($0.id))}
                }
            }
            Button("Активировать") {Task {await activate()}}
                .disabled(shop.changing || code.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || (shop.plans.count > 1 && target == nil))
            if let note {StoreNotice(text:note)}
        }.navigationTitle("Промокод")
    }
    private func activate() async {
        do {
            try await shop.runChange {
                var body:[String:Any] = ["code":code.trimmingCharacters(in:.whitespacesAndNewlines)]
                if let target {body["subscription_id"] = target}
                let result = try await shop.call("promocode/activate",Cabinet.Result.self,verb:"POST",data:body)
                guard result.success == true else {throw ShopFailure.notice(result.message ?? "Промокод не принят.")}
                code = ""
                note = result.bonusDescription ?? result.message ?? "Промокод активирован."
                await shop.reload(m,forceImport:true)
            }
        } catch {note = Shop.message(error)}
    }
}
struct StoreInvite:View {
    var body:some View {
        List {
            StorePage("referral",Cabinet.Referral.self) {info in
                if let url = Cabinet.secureURL(info.botReferralLink) ?? Cabinet.secureURL(info.referralLink) {
                    ShareLink(item:url) {Label("Поделиться приглашением",systemImage:"square.and.arrow.up")}
                }
                if let code = info.referralCode {LabeledContent("Код",value:code).textSelection(.enabled)}
                if let count = info.totalReferrals {LabeledContent("Приглашено",value:String(count))}
                if let count = info.activeReferrals {LabeledContent("Активных",value:String(count))}
                if let sum = info.totalEarningsKopeks {LabeledContent("Вознаграждение",value:shopMoney(sum))}
                if let days = info.totalEarningsDays,days > 0 {LabeledContent("Начислено дней",value:String(days))}
            }
        }.navigationTitle("Пригласить друзей")
    }
}
struct StoreTickets:View {
    @State private var page = 1
    @State private var version = UUID()
    var body:some View {
        List {
            NavigationLink {TicketEditor(ticket:nil)} label:{Label("Новое обращение",systemImage:"square.and.pencil")}
            StorePage("tickets?page=\(page)",Cabinet.Tickets.self) {list in
                if list.items.isEmpty {Text("Обращений пока нет.")}
                ForEach(list.items) {ticket in
                    NavigationLink {TicketEditor(ticket:ticket)} label:{
                        VStack(alignment:.leading,spacing:6) {
                            Text(ticket.title).font(.headline)
                            Text(shopDate(ticket.updatedAt)+" · "+(ticket.status.lowercased()=="closed" ? "Закрыто" : "В работе")).font(.caption)
                        }
                    }
                }
                PageControls(page:$page,pages:list.pages)
            }.id("\(page)/\(version)")
        }.navigationTitle("Поддержка").onAppear {version = UUID()}.refreshable {version = UUID()}
    }
}
private struct TicketEditor:View {
    @EnvironmentObject var shop:Shop
    @Environment(\.dismiss) var dismiss
    let ticket:Cabinet.Ticket?
    @State private var subject = ""
    @State private var message = ""
    @State private var note:String?
    @State private var version = UUID()
    var body:some View {
        Form {
            if let ticket {
                StorePage("tickets/\(ticket.id)",Cabinet.Ticket.self) {full in
                    ForEach(full.messages ?? []) {reply in
                        VStack(alignment:.leading,spacing:6) {
                            Text((reply.isFromAdmin ? "Поддержка" : "Вы")+" · "+shopDate(reply.createdAt)).font(.caption.bold()).foregroundStyle(.secondary)
                            if let text = reply.messageText {Text(text).textSelection(.enabled)}
                            if reply.hasMedia == true {Link("Открыть вложение в кабинете",destination:Cabinet.home)}
                        }
                    }
                    if full.isReplyBlocked != true && full.status.lowercased() != "closed" {editor}
                }.id(version)
            } else {
                TextField("Тема",text:$subject)
                editor
            }
            if let note {StoreNotice(text:note)}
        }.navigationTitle(ticket?.title ?? "Обращение").navigationBarTitleDisplayMode(.inline).refreshable {version = UUID()}
    }
    private var editor:some View {
        Section {
            TextField("Сообщение",text:$message,axis:.vertical).lineLimit(3...10)
            Button("Отправить") {Task {await send()}}
                .disabled(shop.changing || message.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || message.count > 4000 || (ticket == nil && !(3...255).contains(subject.trimmingCharacters(in:.whitespacesAndNewlines).count)))
        } footer:{Text("Не отправляйте пароли, коды и ссылки подписки.")}
    }
    private func send() async {
        do {
            try await shop.runChange {
                if let ticket {
                    _ = try await shop.call("tickets/\(ticket.id)/messages",Cabinet.Reply.self,verb:"POST",data:["message":message])
                    message = ""
                    note = nil
                    version = UUID()
                } else {
                    _ = try await shop.call("tickets",Cabinet.Ticket.self,verb:"POST",data:["title":subject,"message":message])
                    dismiss()
                }
            }
        } catch {note = Shop.message(error)}
    }
}
