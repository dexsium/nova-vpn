import SwiftUI
import NovaCore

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
