import SwiftUI
import NovaCore

private struct SupportPage<Content:View>:View {
    let content:Content
    init(@ViewBuilder content:()->Content) {
        self.content = content()
    }
    var body:some View {
        ScrollView(showsIndicators:false) {
            VStack(alignment:.leading,spacing:16) {content}
                .padding(.horizontal,17).padding(.top,5).padding(.bottom,24)
                .frame(maxWidth:544,alignment:.leading).frame(maxWidth:.infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background {
            ZStack {
                Color(red:0.012,green:0.025,blue:0.095)
                RadialGradient(colors:[Color.blue.opacity(0.10),.clear],center:.top,startRadius:5,endRadius:410)
                RadialGradient(colors:[Color.indigo.opacity(0.08),.clear],center:.bottomTrailing,startRadius:0,endRadius:410)
            }.ignoresSafeArea()
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible,for:.navigationBar)
        .toolbarBackground(.automatic,for:.navigationBar)
        .foregroundStyle(.white).tint(Color.profileAccent)
    }
}

struct StoreTickets:View {
    @EnvironmentObject private var shop:Shop
    @Binding var routes:[ProfileRoute]
    @State private var page = 1
    @State private var list:Cabinet.Tickets?
    @State private var loading = false
    @State private var errorText:String?
    @State private var existing:Cabinet.Ticket?

    var body:some View {
        SupportPage {
            Text("Поддержка").font(.title.bold()).accessibilityAddTraits(.isHeader)
            Button {
                if let active = list?.items.first(where:{!$0.isClosed}) {existing = active}
                else {routes.append(.newTicket)}
            } label:{SupportBanner()}.buttonStyle(.plain)
            Text("Мои обращения").font(.title2.bold()).accessibilityAddTraits(.isHeader).padding(.top,2)
            if let errorText {
                StoreNotice(text:errorText)
                Button("Повторить") {Task {await reload(page)}}.disabled(loading)
            }
            if loading && list == nil {ProgressView("Загрузка обращений…")}
            if let list {
                if list.items.isEmpty {StoreNotice(text:"Обращений пока нет.")}
                LazyVStack(spacing:10) {
                    ForEach(list.items) {item in
                        NavigationLink(value:ProfileRoute.ticket(item.id)) {
                            TicketRow(item:item)
                                .overlay(alignment:.topTrailing) {
                                    if shop.inbox.unread[item.id] != nil {
                                        Circle().fill(Color.blue).frame(width:11,height:11).padding(5)
                                            .accessibilityLabel("Новое сообщение")
                                    }
                                }
                        }.buttonStyle(.plain)
                    }
                }
                if list.pages > 1 {
                    HStack {
                        Button("Назад") {Task {await reload(page-1)}}.disabled(page <= 1)
                        Spacer()
                        if loading {ProgressView()} else {Text("\(page) / \(list.pages)").font(.subheadline)}
                        Spacer()
                        Button("Далее") {Task {await reload(page+1)}}.disabled(page >= list.pages)
                    }.disabled(loading).frame(minHeight:44)
                }
            }
        }
        .task {await reload(page)}
        .refreshable {await reload(page)}
        .alert(item:$existing) { ticket in
            Alert(title:Text("Уже есть открытое обращение"),
                  message:Text("Продолжите переписку в обращении «\(ticket.title)»."),
                  primaryButton:.default(Text("Перейти")) {routes.append(.ticket(ticket.id))},
                  secondaryButton:.cancel(Text("Отмена")))
        }
    }

    private func reload(_ number:Int) async {
        guard !loading,number > 0 else {return}
        loading = true
        errorText = nil
        defer {loading = false}
        do {
            let result = try await shop.call("tickets?page=\(number)",Cabinet.Tickets.self)
            try Task.checkCancellation()
            list = result
            page = number
        } catch {if !Task.isCancelled {errorText = Shop.message(error)}}
    }
}

private struct TicketRow:View {
    let item:Cabinet.Ticket
    var body:some View {
        HStack(spacing:12) {
            Image(systemName:"text.bubble").font(.title2)
                .foregroundStyle(Color.profileAccent).frame(width:44,height:44)
                .background(Color.novaInk.opacity(0.64),in:RoundedRectangle(cornerRadius:11))
            VStack(alignment:.leading,spacing:4) {
                Text(verbatim:item.title).font(.headline).lineLimit(2)
                Text(shopDate(item.createdAt ?? item.updatedAt)).font(.caption).foregroundStyle(Color.novaMuted)
            }
            Spacer(minLength:0)
            TicketStatus(item:item,compact:true)
            Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(Color.novaMuted)
        }
        .padding(10).background(Color.white.opacity(0.09),in:RoundedRectangle(cornerRadius:13))
        .contentShape(Rectangle()).accessibilityElement(children:.combine)
    }
}

private struct TicketStatus:View {
    let item:Cabinet.Ticket
    var compact = false
    var body:some View {
        let color:Color = item.canReply ? (item.status == "answered" ? .novaMint : .novaIce) : .novaMuted
        HStack(spacing:6) {
            if !compact && !item.canReply {Image(systemName:"lock")}
            Text(item.statusTitle).lineLimit(2)
        }
        .font(.caption.weight(.medium)).foregroundStyle(compact && !item.canReply ? Color.white : color)
        .padding(.horizontal,10).padding(.vertical,5)
        .background(color.opacity(0.20),in:Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(compact ? 0:0.50),lineWidth:0.7))
        .layoutPriority(1)
    }
}

struct NewTicket:View {
    @Binding var routes:[ProfileRoute]
    var body:some View {
        SupportPage {
            Text("Новое обращение").font(.title.bold()).accessibilityAddTraits(.isHeader)
            TicketComposer(ticketID:nil) { created in
                guard let created,routes.last == .newTicket else {return}
                routes[routes.count-1] = .ticket(created)
            }
        }
    }
}

struct TicketThread:View {
    @EnvironmentObject private var shop:Shop
    let id:Int
    let selected:Bool
    @Environment(\.scenePhase) private var phase
    @State private var visible = false
    @State private var ticket:Cabinet.Ticket?
    @State private var errorText:String?
    @State private var loading = false
    @State private var sent = false
    var body:some View {
        SupportPage {
            if let ticket {
                HStack(alignment:.top) {
                    Text(verbatim:ticket.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                    Spacer(minLength:4)
                    TicketStatus(item:ticket).padding(.top,3)
                }
                TicketMessages(messages:ticket.messages ?? [])
                if sent {Label("Ответ отправлен",systemImage:"checkmark.circle").foregroundStyle(Color.novaMint)}
                if ticket.canReply {
                    TicketComposer(ticketID:id) { _ in
                        sent = true
                        await reload()
                    }
                    .disabled(loading)
                }
            }
            if loading && ticket == nil {ProgressView("Открываем обращение…")}
            if let errorText {
                StoreNotice(text:errorText)
                Button("Обновить переписку") {Task {await reload()}}.disabled(loading)
            }
        }
        .onAppear {visible = true}
        .onDisappear {visible = false}
        .task(id:active) {if active {await reload()}}
        .onChange(of:shop.inbox.unread[id]) { events in
            if active,events != nil {Task {await reload()}}
        }
        .refreshable {await reload()}
    }
    private var active:Bool {selected && visible && phase == .active}
    private func reload() async {
        guard !loading,active else {return}
        loading = true
        errorText = nil
        defer {loading = false}
        do {
            let events = shop.inbox.unread[id] ?? []
            let detail = try await shop.call("tickets/\(id)",Cabinet.Ticket.self)
            try Task.checkCancellation()
            guard detail.id == id else {throw ShopFailure.invalid}
            ticket = detail
            sent = false
            if active {await shop.acknowledge(ticket:id,events:events)}
        } catch {if !Task.isCancelled {errorText = Shop.message(error)}}
    }
}

private struct TicketMessages:View {
    let messages:[Cabinet.Reply]
    var body:some View {
        if messages.isEmpty {StoreNotice(text:"Сообщений пока нет.")}
        LazyVStack(spacing:14) {
            ForEach(messages.indices,id:\.self) { i in
                let reply = messages[i]
                let date = shopDate(reply.createdAt)
                if i == 0 || shopDate(messages[i-1].createdAt) != date {
                    HStack(spacing:12) {
                        rule
                        Text(date).font(.caption).foregroundStyle(Color.novaMuted).fixedSize()
                        rule
                    }
                }
                TicketBubble(reply:reply).id(reply.id)
            }
        }
    }
    private var rule:some View {Rectangle().fill(Color.novaMuted.opacity(0.55)).frame(height:0.5)}
}

private struct TicketBubble:View {
    let reply:Cabinet.Reply
    var body:some View {
        let admin = reply.isFromAdmin
        let shape = RoundedRectangle(cornerRadius:13,style:.continuous)
        VStack(alignment:admin ? .leading:.trailing,spacing:6) {
            HStack(spacing:8) {
                if admin {
                    Image(systemName:"headphones").frame(width:24,height:24)
                        .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(Color.novaMuted,lineWidth:0.6))
                }
                Text(admin ? "Поддержка":"Вы")
            }.font(.subheadline.weight(.medium)).foregroundStyle(Color.novaMuted)
            VStack(alignment:.leading,spacing:8) {
                if let text = reply.messageText,!text.isEmpty {Text(verbatim:text).textSelection(.enabled)}
                let items = reply.attachments
                ForEach(items.indices,id:\.self) { index in
                    let item = items[index]
                    TicketAttachmentView(media:item).id(item.fileId)
                    if let caption = item.caption,!caption.isEmpty,caption != reply.messageText {
                        Text(verbatim:caption).font(.subheadline)
                    }
                }
                if items.isEmpty && reply.hasMedia == true {
                    Link("Открыть вложение в кабинете",destination:Cabinet.home)
                }
            }
            .padding(.vertical,11).padding(.horizontal,14)
            .frame(maxWidth:admin ? .infinity:nil,alignment:.leading)
            .background(LinearGradient(colors:admin
                ? [Color(red:0.12,green:0.16,blue:0.30),Color(red:0.18,green:0.23,blue:0.39)]
                : [Color(red:0.25,green:0.34,blue:0.73),Color(red:0.13,green:0.19,blue:0.54)],
                startPoint:.topLeading,endPoint:.bottomTrailing),in:shape)
            .overlay(shape.strokeBorder(Color.novaMuted.opacity(0.62),lineWidth:0.65))
        }.frame(maxWidth:.infinity,alignment:admin ? .leading:.trailing)
    }
}
