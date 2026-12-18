import SwiftUI
import NovaCore

extension Servers {
    var subscriptionList: some View {
        ScrollViewReader { proxy in
            List {
                HStack(spacing:8) {
                    NovaPageHeading("Серверы", font:.system(size:28,weight:.bold))
                        .shadow(color:.white.opacity(0.13),radius:4)
                    Button { add = true } label:{
                        Image(systemName:"plus.circle").font(.system(size:31,weight:.light))
                            .foregroundStyle(Color.serverLilac).frame(width:44,height:44)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(m.busy).accessibilityLabel("Добавить подписку")
                }
                .padding(.leading,16).padding(.trailing,8).padding(.bottom,11)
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
                ForEach(m.library.records) { sub in
                    card(sub)
                }
                if let server = m.telegramServer, !favorite,
                   search.isEmpty || server.title.localizedCaseInsensitiveContains(search) {
                    TelegramCard(node:server.node,tab:$tab).padding(.horizontal,16).padding(.bottom,16).serverListRow()
                } else if m.telegramServer == nil, !favorite, search.isEmpty, TelegramDirectory.address != nil {
                    Text(m.telegramLoadingText).font(.footnote).foregroundStyle(Color.novaMuted)
                        .padding(.horizontal,20).padding(.bottom,12).serverListRow()
                }
                if m.library.records.isEmpty {
                    emptyLibrary.serverListRow()
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .environment(\.defaultMinListRowHeight,0)
            .background { ServerSky() }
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
        let all = sub.snapshot.serviceError == nil ? ServerListing.rows(sub.snapshot.nodes) : []
        let matches = all.filter { row in
            (!favorite || m.library.favorites.contains(row.id)) &&
            (search.isEmpty || (row.node.name+" "+row.title+" "+row.node.address+" "+row.node.kind)
                .localizedCaseInsensitiveContains(search))
        }
        let grouped = Dictionary(grouping:matches,by:\.group)
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:0) {
                actions(sub,count:all.count)
                SubscriptionControls(sub:sub, nodes:all.map(\.node), work:$work)
            }
            .padding(.trailing,5).frame(minHeight:54)
            .background {
                let shape = RoundedRectangle(cornerRadius:13,style:.continuous)
                shape.fill(LinearGradient(colors:[.white.opacity(0.085),Color.indigo.opacity(0.16),.white.opacity(0.045)],
                                          startPoint:.leading,endPoint:.trailing))
                    .overlay(shape.strokeBorder(Color.serverRule,lineWidth:0.65))
            }
            if sub.revoked {
                Label(sub.deviceLimitReached == true ? "Достигнут лимит устройств" : "Подписка отозвана",systemImage:"exclamationmark.triangle")
                    .foregroundStyle(.orange).padding(.top,10)
            }
            if let issue = sub.snapshot.serviceError {
                ServiceNotice(sub:sub,issue:issue).padding(.vertical,12)
            } else {
                SubscriptionMeter(sub:sub)
                if matches.isEmpty {
                    Text(all.isEmpty ? (sub.deletedServerCount > 0 ? "Серверы удалены. Вернуть их можно в меню подписки." : "В подписке нет серверов") : "Нет серверов по этому фильтру")
                        .foregroundStyle(Color.novaMuted).font(.subheadline).padding(.vertical,10)
                }
            }
            if sub.snapshot.skipped > 0 {
                Text("Пропущено строк: \(sub.snapshot.skipped)").font(.caption).foregroundStyle(.orange).padding(.top,8)
            }
        }
        .padding(.horizontal,14).serverListRow().id(sub.id)

        ForEach(ServerGroup.allCases, id:\.self) { group in
            if let rows = grouped[group] {
                if group != .other || all.contains(where: { $0.group != .other }) {
                    Text(group.rawValue.uppercased())
                        .font(.subheadline.weight(.bold)).tracking(0.6)
                        .foregroundStyle(Color.serverLilac)
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .padding(.horizontal,18).padding(.top,20).padding(.bottom,8)
                        .accessibilityAddTraits(.isHeader).serverListRow()
                }
                ForEach(rows) { row in
                    serverLine(row, for:sub)
                }
            }
        }
        Color.clear.frame(height:18).serverListRow().accessibilityHidden(true)
    }

    private func serverLine(_ row:ServerListing, for sub:Subscription) -> some View {
        let node = row.node
        return ServerRow(row:row,tab:$tab)
            .disabled(!m.canPing || m.busy || sub.revoked)
            .padding(.horizontal,12)
            .overlay(alignment:.bottom) {
                Rectangle().fill(Color.serverRule).frame(height:0.55).padding(.horizontal,18)
            }
            .serverListRow()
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

    private func actions(_ sub:Subscription, count:Int) -> some View {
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
            HStack(spacing:0) {
                Image(systemName:"square.3.layers.3d")
                    .font(.system(size:23,weight:.regular)).foregroundStyle(Color.serverLilac)
                    .frame(width:56)
                ServerVerticalRule()
                VStack(alignment:.leading,spacing:2) {
                    Text(sub.title).font(.body.weight(.medium)).foregroundStyle(.white)
                        .lineLimit(2).minimumScaleFactor(0.78)
                    Text(ServerListing.countLabel(count)).font(.caption).foregroundStyle(Color.serverSecondary)
                }.padding(.leading,11).padding(.trailing,4).padding(.vertical,6)
                Spacer(minLength:0)
            }.frame(maxWidth:.infinity,minHeight:48).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(sub.title + ", " + ServerListing.countLabel(count))
            .accessibilityHint("Меню подписки")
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

private extension View {
    func serverListRow() -> some View {
        listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.clear)
    }
}
