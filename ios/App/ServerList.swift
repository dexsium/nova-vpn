import SwiftUI
import NovaCore

extension Servers {
    var subscriptionList: some View {
        ScrollViewReader { proxy in
            List {
                NovaPageHeading("Подписки")
                    .padding(.horizontal,16).padding(.top,8).padding(.bottom,16)
                    .serverListRow().id("subscription-top")
                if filtering || favorite {
                    filters.serverListRow()
                }
                if let notice = m.storageNotice {
                    Label(notice,systemImage:"lock.shield").font(.footnote)
                        .padding(.horizontal,20).padding(.bottom,10).serverListRow()
                }
                if m.busy {
                    HStack {
                        ProgressView()
                        Text("Загрузка подписки…")
                        Spacer()
                        Button("Остановить") { work?.cancel() }.buttonStyle(.borderless)
                    }.padding(.horizontal,20).padding(.bottom,10).serverListRow()
                }
                if m.library.records.isEmpty {
                    emptyLibrary.serverListRow()
                }
                ForEach(m.library.records) { sub in
                    card(sub)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .background {
                NightSky().overlay(alignment:.topTrailing) {
                    StarMap().frame(width:158).opacity(0.45)
                        .padding(.trailing,24).offset(y:-66)
                        .allowsHitTesting(false)
                }
            }
            .toolbar {
                ToolbarItem(placement:.navigationBarTrailing) {
                    Button { add = true } label:{
                        Label("Добавить подписку",systemImage:"plus")
                    }
                    .disabled(m.busy)
                }
            }
            .environment(\.colorScheme,.dark)
            .tint(.novaViolet)
            .onChange(of:filtering) { active in
                if active {withAnimation {proxy.scrollTo("subscription-top",anchor:.top)}}
            }
            .onChange(of:favorite) { active in
                if active {withAnimation {proxy.scrollTo("subscription-top",anchor:.top)}}
            }
            .task(id:tab == 1 ? m.revealSubscription : nil) {
                guard tab == 1,let id = m.revealSubscription else {return}
                filtering = false
                favorite = false
                search = ""
                await Task.yield()
                guard !Task.isCancelled,m.revealSubscription == id else {return}
                proxy.scrollTo(id,anchor:.top)
                m.revealSubscription = nil
            }
            .sheet(item:$info) { sub in
                SubscriptionInfo(sub:sub)
            }
        }
    }

    private var filters:some View {
        HStack(spacing:10) {
            Image(systemName:"magnifyingglass").foregroundStyle(Color.novaMuted)
            TextField("Имя или адрес",text:$search).autocorrectionDisabled().textInputAutocapitalization(.never)
            Button { favorite.toggle(); filtering = true } label:{
                Image(systemName:favorite ? "star.fill":"star")
                    .foregroundStyle(favorite ? Color.orange : Color.novaMuted).frame(width:40,height:44)
            }.accessibilityLabel("Только избранные").accessibilityValue(favorite ? "Да":"Нет")
            Button {search = ""; filtering = false; favorite = false} label:{
                Image(systemName:"xmark.circle.fill").frame(width:36,height:44)
            }.accessibilityLabel("Сбросить фильтры")
        }.buttonStyle(.borderless).padding(.leading,14).padding(.trailing,6)
            .background(GlassPanel()).padding(.horizontal,16).padding(.bottom,12)
    }

    private var emptyLibrary:some View {
        VStack(spacing:18) {
            Image(systemName:"server.rack").font(.largeTitle).foregroundStyle(Color.novaIce)
            Text("Добавьте первую подписку").font(.title3.bold())
            Text("Вставьте ссылку, отсканируйте QR-код или выберите файл. После входа через Telegram серверы магазина загрузятся автоматически.")
                .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(Color.novaMuted)
            Button {add = true} label:{
                Label("Добавить подписку",systemImage:"plus").frame(maxWidth:.infinity,minHeight:44)
                    .background(LinearGradient(colors:[.blue,.indigo],startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:12))
            }.buttonStyle(.plain).disabled(m.busy)
            Button {tab = 4} label:{Label("Войти через Telegram",systemImage:"paperplane.fill")}
                .buttonStyle(.borderless)
        }.padding(20).background(GlassPanel(emphasized:true)).padding(.horizontal,16)
    }

    @ViewBuilder private func card(_ sub:Subscription) -> some View {
        let nodes = visibleNodes(sub)
        VStack(alignment:.leading,spacing:0) {
            HStack {
                Text(sub.title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer(minLength:4)
                actions(sub)
            }.padding(.top,3)
            ServerDivider()
            if sub.revoked {
                Label(sub.deviceLimitReached == true ? "Достигнут лимит устройств" : "Подписка отозвана",systemImage:"exclamationmark.triangle").foregroundStyle(.orange).padding(.top,10)
            }
            if let issue = sub.snapshot.serviceError {
                ServiceNotice(sub:sub,issue:issue).padding(.vertical,12)
            } else {
                SubscriptionSummary(sub:sub,work:$work)
                if nodes.isEmpty {
                    Text(sub.snapshot.nodes.isEmpty ? (sub.deletedServerCount > 0 ? "Серверы удалены. Вернуть их можно в меню подписки." : "В подписке нет серверов") : "Нет серверов по этому фильтру")
                        .foregroundStyle(Color.novaMuted).font(.subheadline).padding(.vertical,10)
                }
            }
            if sub.snapshot.skipped > 0 {
                Text("Пропущено строк: \(sub.snapshot.skipped)").font(.caption).foregroundStyle(.orange).padding(.bottom,8)
            }
        }.serverPanel(first:true,last:nodes.isEmpty).id(sub.id)

        ForEach(nodes) { node in
            VStack(spacing:0) {
                ServerDivider()
                ServerRow(node:node,tab:$tab)
                    .disabled(!m.canPing || m.busy || sub.revoked)
            }
            .serverPanel(first:false,last:node.id == nodes.last?.id)
            .swipeActions(edge:.trailing,allowsFullSwipe:sub.source != nil) {
                Button(role:.destructive) {
                    Task {await m.removeServer(node,from:sub.id)}
                } label:{Label("Удалить",systemImage:"trash")}
                    .disabled(m.busy || m.restoring || m.switching || m.sourcePrompt != nil)
            }
            .swipeActions(edge:.leading,allowsFullSwipe:true) {
                Button {
                    if !m.library.favorites.insert(node.id).inserted {m.library.favorites.remove(node.id)}
                    m.save()
                } label:{
                    if m.library.favorites.contains(node.id) {Label("Убрать",systemImage:"star.slash")}
                    else {Label("В избранное",systemImage:"star")}
                }.tint(.orange)
            }
        }
    }

    private func visibleNodes(_ sub:Subscription) -> [Endpoint] {
        guard sub.snapshot.serviceError == nil else {return []}
        return sub.snapshot.nodes.filter { n in
            (!favorite || m.library.favorites.contains(n.id)) &&
            (search.isEmpty || (n.name+" "+n.address+" "+n.kind).localizedCaseInsensitiveContains(search))
        }
    }

    private func actions(_ sub:Subscription) -> some View {
        Menu {
            Button { filtering = true } label:{Label("Поиск серверов",systemImage:"magnifyingglass")}
            Toggle(isOn:$favorite) {Label("Только избранные",systemImage:"star")}
            Button {info = sub} label:{Label("О подписке и пинге",systemImage:"info.circle")}
            Divider()
            if let url = sub.source {
                Button {work = Task {await m.load(url.absoluteString,replacing:sub)}} label:{
                    Label("Обновить",systemImage:"arrow.clockwise")
                }.disabled(!m.canRefresh)
                if m.access.disabled(url) {
                    Button("Обновить с ID установки…") {m.askForID(url)}.disabled(!m.canRefresh)
                }
            }
            if let url = sub.source,sub.deletedServerCount > 0 {
                Button {
                    work = Task {await m.load(url.absoluteString,replacing:sub,restoreDeleted:true)}
                } label:{
                    Label("Вернуть удалённые серверы (\(sub.deletedServerCount))",systemImage:"arrow.uturn.backward")
                }.disabled(!m.canRefresh)
            }
            Button { refreshAll() } label:{
                Label("Обновить все",systemImage:"arrow.triangle.2.circlepath")
            }.disabled(!m.canRefresh || !m.library.records.contains(where:{$0.source != nil}))
            Button {title = sub.title; rename = sub.id} label:{Label("Переименовать",systemImage:"pencil")}
                .disabled(!m.idle || m.busy)
            Button(role:.destructive) {Task {await m.remove(sub)}} label:{Label("Удалить подписку",systemImage:"trash")}
                .disabled(!m.idle || m.busy)
        } label:{
            Image(systemName:"ellipsis.circle").font(.title2).foregroundStyle(Color.novaViolet)
                .frame(width:44,height:44).contentShape(Rectangle())
        }.buttonStyle(.borderless).accessibilityLabel("Меню подписки " + sub.title).padding(.trailing,-9)
    }

    private func refreshAll() {
        work = Task {
            for sub in m.library.records {
                if Task.isCancelled || m.sourcePrompt != nil {return}
                if let url = sub.source {await m.load(url.absoluteString,replacing:sub)}
            }
        }
    }
}

private struct SubscriptionInfo:View {
    @EnvironmentObject private var m:Model
    @Environment(\.dismiss) private var dismiss
    let sub:Subscription
    var body:some View {
        NavigationStack {
            List {
                Section("Подписка") {
                    Text(sub.title).font(.headline)
                    if let date = SubscriptionTraffic(header:sub.usage).expiry {
                        LabeledContent("Действует до",value:date.formatted(date:.abbreviated,time:.omitted))
                    }
                    if let url = sub.source {
                        if m.access.disabled(url) {
                            Label("Передача ID устройства отключена",systemImage:"iphone.slash")
                        } else if m.access.needsRegistration(url,record:sub) {
                            Label("Обновите подписку для передачи ID устройства",systemImage:"arrow.clockwise")
                        } else {
                            Label("ID устройства передан (X-HWID)",systemImage:"iphone")
                        }
                        if sub.hwidLimitActive == true {
                            Label("На сервере включён лимит устройств",systemImage:"checkmark.shield")
                        }
                    }
                }
                Section("Пинг") {
                    switch m.pingSettings.method {
                    case .get, .head:
                        Text("\(m.pingSettings.method.title) · \(m.pingSettings.mode.rawValue) · до \(m.pingSettings.timeout) с. Лучшее время получения полного ответа через выбранный сервер.")
                    case .tcp:
                        Text("Время подключения TCP с учётом DNS. \(m.route).")
                    case .icmp:
                        Text(m.pingUnavailable ?? "Время эхо-ответа ICMP. Сервер может не отвечать на ICMP и при этом работать.")
                    }
                    if sub.snapshot.nodes.contains(where:{$0.isRTC}) {
                        Text("Для olcRTC подключитесь к серверу и выберите пинг через прокси.")
                    }
                    Text("Смахните сервер влево, чтобы удалить его, или вправо, чтобы изменить избранное.")
                    if sub.source != nil {
                        Text("Удаление действует на этом iPhone. Чтобы вернуть серверы, выберите «Вернуть удалённые серверы» в меню подписки.")
                    }
                }
            }.navigationTitle("О подписке").navigationBarTitleDisplayMode(.inline)
                .toolbar {Button("Готово") {dismiss()}}
        }.presentationDetents([.medium,.large])
    }
}

private struct ServerDivider:View {
    var body:some View {
        Rectangle().fill(Color(red:0.62,green:0.74,blue:1).opacity(0.52)).frame(height:0.5)
    }
}

private extension View {
    func serverListRow() -> some View {
        listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.clear)
    }

    // Clip only the inner corners so adjacent native list rows share one outline.
    func serverPanel(first:Bool,last:Bool) -> some View {
        padding(.horizontal,18)
            .padding(.bottom,last ? 6:0)
            .background {
                let shape = RoundedRectangle(cornerRadius:17,style:.continuous)
                shape.fill(LinearGradient(colors:[Color.novaInk.opacity(0.78),Color(red:0.008,green:0.072,blue:0.28).opacity(0.6),Color.novaInk.opacity(0.78)],startPoint:.leading,endPoint:.trailing))
                    .overlay(shape.strokeBorder(.white.opacity(0.44),lineWidth:0.6))
                    .padding(.top,first ? 0:-24)
                    .padding(.bottom,last ? 0:-24)
                    .clipped()
            }
            .padding(.horizontal,16).padding(.bottom,last ? 14:0)
            .serverListRow()
    }
}
