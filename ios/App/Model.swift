import Foundation
import Network
import NetworkExtension
import NovaCore
import SwiftUI
import UIKit

struct Library: Codable {
    var records:[Subscription] = []
    var favorites:Set<UUID> = []
    var selected:UUID?
    var history:[Entry] = []
    var pending:[PendingProbe]?
    var accepted = false
    var agent:Agent?
    var otherAgents:[Agent]?
    var agents:[Agent] { [agent].compactMap{$0} + (otherAgents ?? []) }
    mutating func selectAgent(_ new:Agent) {
        let rest = agents.filter { $0.origin != new.origin }
        agent = new
        otherAgents = rest
    }
    mutating func removeAgent(_ old:Agent) {
        pending?.removeAll{$0.origin == old.origin}
        let rest = agents.filter { $0.origin != old.origin }
        agent = rest.first
        otherAgents = Array(rest.dropFirst())
    }
    var onDemand = false
    var pingOptions: PingSettings?
    // Optional for compatibility with encrypted libraries from builds 001–003.
    var sourceAccess:SourceAccess?
    // Only records created by the store are removed on sign-out.
    var shopRecords:[String:UUID]?
    // Explicit deletion suppresses background imports until Add to VPN is used again.
    var suppressedShopImports:Set<String>?
    var suppressedSubscriptionSources:Set<String>?
    var installedServer:UUID?
}
struct SourcePrompt:Identifiable {
    let id = UUID()
    let url:URL
    let origin:String
    var shopKey:String? = nil
    var reveal = false
    var restoreDeleted = false
    var adding = false
}

@MainActor final class Model: ObservableObject {
    @Published var library = Library()
    @Published var status = NEVPNStatus.invalid
    @Published var busy = false
    enum SubscriptionActivity: Equatable {
        case adding
        case refreshing(UUID)
    }
    @Published private(set) var subscriptionActivity: SubscriptionActivity?
    @Published var subscriptionAddFailure:SubscriptionAddFailure?
    @Published var message:String?
    @Published var bytes:[UInt64] = [0,0]
    @Published var speed:[UInt64] = [0,0]
    @Published var since:Date?
    @Published private(set) var internetStatus = VPNInternetStatus.checking
    @Published private(set) var telegramUsed: UInt64?
    @Published private(set) var telegramServer: TelegramServer?
    @Published private var telegramLoadFailed = false
    var telegramLoadingText: String {
        if !available { return "Сервер Telegram появится при подключении к интернету." }
        return telegramLoadFailed ? "Сервер Telegram не ответил. Повторим загрузку автоматически." : "Загружаем бесплатный сервер Telegram…"
    }

    func updateTelegramServer() async {
        guard let url = TelegramDirectory.address else { return }
        telegramLoadFailed = false
        var delay: UInt64 = 5
        while !Task.isCancelled && available {
            do {
                let (next, data) = try await TelegramDirectory.fetch(from:url, previous:telegramServer)
                try Task.checkCancellation()
                if next != telegramServer {
                    if let old = telegramServer, old.endpoint != next.endpoint {
                        stopChecking([old.node.id])
                        latency[old.node.id] = nil
                    }
                    if !idle, runningSnapshot == nil, current?.1.isTelegram == true { runningSnapshot = current }
                    telegramServer = next
                }
                if TelegramDirectory.cached() != next { try? TelegramDirectory.cache(data) }
                telegramLoadFailed = false
                return
            } catch {
                guard !Task.isCancelled else { return }
                telegramLoadFailed = true
                do { try await Task.sleep(nanoseconds:delay * 1_000_000_000) } catch { return }
                delay = min(300, delay * 4)
            }
        }
    }

    private func telegramConfiguration() throws -> Data {
        guard let server = telegramServer else { throw ImportError.invalid }
        return try server.configuration()
    }
    let cellularIndicator = CellularIndicator()
    private var dashboardVisible = false
    private var refreshInternet = true
    private var internetSampleAt = ProcessInfo.processInfo.systemUptime
    private var statsRequest: UInt64 = 0
    private var appliedStats: UInt64 = 0

    func watchInternet(_ visible: Bool) {
        guard visible != dashboardVisible else { return }
        dashboardVisible = visible
        resetInternetStatus()
        if visible { sync() } else { cellularIndicator.stop() }
    }

    func retryInternet() {
        guard dashboardVisible, status == .connected, available, internetStatus != .checking else { return }
        resetInternetStatus()
        sync()
    }

    private func resetInternetStatus() {
        appliedStats = statsRequest
        internetStatus = .checking
        internetSampleAt = ProcessInfo.processInfo.systemUptime
        refreshInternet = true
    }
    @Published var diagnosticTask:Task<Void,Never>?
    @Published var agentTask:Task<Void,Never>?
    private let pathMonitor = NWPathMonitor()
    @Published private(set) var path = JournalNetwork.unknown.label
    @Published private(set) var available = false
    private var lastNetwork:JournalNetwork?

    private func updateNetwork(_ p:Network.NWPath) {
        cellularIndicator.updatePath(p)
        let online = p.status == .satisfied
        let link = JournalNetwork(online:online,wifi:p.usesInterfaceType(.wifi),
                                  cellular:p.usesInterfaceType(.cellular),wired:p.usesInterfaceType(.wiredEthernet))
        var details = [link.label]
        if online {
            if p.supportsIPv4 {details.append("IPv4")}
            if p.supportsIPv6 {details.append("IPv6")}
            if p.isConstrained {details.append("Экономия данных")}
            if p.isExpensive {details.append("Тарифицируемая сеть")}
        }
        let next = details.joined(separator:" · ")
        if path != next,let node = current?.1,node.isRTC {
            if checking.contains(node.id) {stopChecking([node.id])}
            diagnosticTask?.cancel()
            latency[node.id] = nil
        }
        if path != next { resetInternetStatus() }
        path = next
        available = online
        let previous = lastNetwork
        lastNetwork = link
        guard previous != link else {return}
        if let previous {
            diagnosticTask?.cancel()
            agentTask?.cancel()
            stopChecking()
            latency.removeAll()
            log("network.change",previous.label + " → " + link.label)
        }
        if online {retryPending(manual:true)}
    }

    deinit {pathMonitor.cancel()}
    var nextRetry = Date.distantPast
    @Published var reconciling = false
    var currentTarget:JournalTarget? { current.map { JournalTarget($0.0,$0.1) } }
    @Published var sourcePrompt:SourcePrompt?
    @Published var revealSubscription:UUID?
    var access:SourceAccess { library.sourceAccess ?? SourceAccess() }
    private func subscriptionProblem(_ reason:String, adding:Bool) {
        if adding {subscriptionAddFailure = SubscriptionAddFailure(reason)}
        else {message = reason}
    }
    func askForID(_ url:URL, shopKey:String? = nil, reveal:Bool = false, restoreDeleted:Bool = false, adding:Bool = false) {
        guard let origin = SourceAccess.origin(url) else {subscriptionProblem("Некорректная ссылка подписки.",adding:adding);return}
        guard !sessionOnly else {subscriptionProblem("Для постоянного ID нужен доступ к защищённому хранилищу. Разблокируйте iPhone и повторите запуск.",adding:adding);return}
        sourcePrompt = SourcePrompt(url:url,origin:origin,shopKey:shopKey,reveal:reveal,restoreDeleted:restoreDeleted,adding:adding)
    }
    func approve(_ prompt:SourcePrompt) async {
        guard !busy,!sessionOnly,SourceAccess.origin(prompt.url) == prompt.origin else {return}
        var updated = access
        updated.authorize(prompt.url)
        guard persistAccess(updated,adding:prompt.adding) else {return}
        await load(prompt.url.absoluteString,shopKey:prompt.shopKey,reveal:prompt.reveal,restoreDeleted:prompt.restoreDeleted,adding:prompt.adding)
    }
    private func persistAccess(_ updated:SourceAccess,adding:Bool) -> Bool {
        guard !sessionOnly else {
            subscriptionProblem("Для сохранения ID устройства разблокируйте iPhone и перезапустите Nova.",adding:adding)
            return false
        }
        // Persist before the request so a timeout or crash cannot register a second identity.
        let earlier = library.sourceAccess
        library.sourceAccess = updated
        save()
        guard !sessionOnly else {
            library.sourceAccess = earlier
            subscriptionProblem("Не удалось сохранить ID. Он не отправлен.",adding:adding)
            return false
        }
        return true
    }
    var pingSettings: PingSettings {
        get { library.pingOptions ?? PingSettings() }
        set {
            guard newValue != pingSettings else { return }
            if !newValue.sameMeasurement(as: pingSettings) {
                stopChecking()
                latency.removeAll()
            }
            library.pingOptions = newValue
            save()
        }
    }

    var pingUnavailable: String? {
        if pingSettings.method == .icmp && !idle {
            return "Для ICMP отключите Nova VPN или выберите пинг через прокси в настройках VPN."
        }
        return nil
    }

    func supportsPing(_ node: Endpoint) -> Bool {
        if node.isTelegram { return telegramServer != nil }
        switch pingSettings.method {
        case .tcp: return node.supportsTCPProbe
        case .icmp: return !node.isRTC
        case .get, .head:
            return node.restriction == nil && (!node.isRTC || activeRTC?.id == node.id)
        }
    }

    @Published var latency:[UUID:Latency] = [:]
    var activeRTC:Endpoint? {
        guard status == .connected,!switching,let (sub,node) = current,node.isRTC,!sub.revoked else {return nil}
        return node
    }
    var canPing:Bool { idle || status == .connected }
    var route:String {
        if idle { return "Nova VPN отключён" }
        return current?.1.isTelegram == true ? "VPN включён · Telegram, профиль и оплата" : "VPN включён · маршрут неизвестен"
    }
    private struct PingSource {
        let node: Endpoint
        let subscription: Subscription
    }
    private var pings = PingQueue<PingSource>()
    private var pingTasks: [UUID: Task<Void, Never>] = [:]
    @Published private(set) var checking: Set<UUID> = []

    var batchChecks: Set<UUID> { pings.batchIDs }

    func stopChecking(_ ids: Set<UUID>? = nil) {
        let stopped = ids.map { checking.intersection($0) } ?? checking
        guard !stopped.isEmpty else { return }
        pings.cancel(stopped)
        for id in stopped { pingTasks.removeValue(forKey: id)?.cancel() }
        startPendingPings()
    }

    func measure(_ endpoints: [Endpoint]) {
        guard canPing, !busy, !switching, diagnosticTask == nil else { return }
        if let pingUnavailable, endpoints.contains(where: { !$0.isTelegram }) {
            message = pingUnavailable
            return
        }
        let requested = Set(endpoints.filter { supportsPing($0) }.map(\.id)).subtracting(checking)
        guard !requested.isEmpty else { return }
        var records = library.records
        if let server = telegramServer, requested.contains(server.node.id) {
            records.append(server.subscription)
        }
        var sources: [UUID: PingSource] = [:]
        for sub in records where !sub.revoked {
            for node in sub.snapshot.nodes where requested.contains(node.id) {
                sources[node.id] = PingSource(node: node, subscription: sub)
            }
        }
        guard !sources.isEmpty else { return }
        latency = latency.filter { sources[$0.key] == nil }
        let deadline: TimeInterval? = endpoints.count > 1 ? ProcessInfo.processInfo.systemUptime + 45 : nil
        for node in endpoints {
            guard let source = sources.removeValue(forKey: node.id) else { continue }
            pings.enqueue(node.id, source, deadline: deadline)
        }
        startPendingPings()
    }

    private func startPendingPings() {
        let settings = pingSettings
        let active = status == .connected
        let testRoute = path + " · " + route
        if pings.dropExpired(at: ProcessInfo.processInfo.systemUptime) {
            message = "Проверка завершена по лимиту времени. Оставшиеся узлы можно проверить отдельно."
        }
        while let job = pings.take() {
            let node = job.value.node
            // Build temporary outbounds only when a slot is available.
            let useTunnel = !node.isTelegram && active && node.id == current?.1.id &&
                settings.method.isProxy && !(node.usesMux && settings.disableMux)
            let tunnel = useTunnel ? manager?.connection as? NETunnelProviderSession : nil
            let snapshot = settings.method.isProxy && !useTunnel && !node.isTelegram ? job.value.subscription.snapshot : nil
            let ping = ServerPing(node: node, settings: settings, tunnel: tunnel, snapshot: snapshot,
                                  telegramProfile: node.isTelegram ? (try? telegramConfiguration()) : nil)
            pingTasks[node.id] = Task { [weak self] in
                let reading = await ping.run(active: active)
                guard let self, self.pings.finish(job) else { return }
                self.pingTasks[node.id] = nil
                self.latency[node.id] = reading.latency
                let stage = node.isTelegram || settings.method.isProxy ? "ping.proxy" :
                    (settings.method == .icmp ? "ping.icmp" : "ping")
                self.library.history.insert(Entry(stage: stage, result: reading.detail, milliseconds: reading.elapsed,
                                                  target: JournalTarget(job.value.subscription, node), network: testRoute,
                                                  state: reading.latency.outcome), at: 0)
                self.startPendingPings()
            }
        }
        checking = pings.ids
        if checking.isEmpty {
            trimHistory()
            save()
        }
    }

    var manager:NETunnelProviderManager?
    @Published private(set) var restoring = true
    @Published private(set) var storageNotice:String?
    @Published private(set) var vpnNotice:String?
    @Published private(set) var manualOnly = false
    private var libraryScope:Vault.Scope?
    private var preferencesLoaded = false
    @Published private var startingVPN = false
    var controlState:VPNControlState {
        VPNControlState(status:status,loaded:preferencesLoaded || vpnNotice != nil,
                        selected:current != nil,starting:startingVPN,switching:switching)
    }
    var sessionOnly:Bool { !restoring && libraryScope == nil }
    var lastState:NEVPNStatus?
    private var connectedAt:Date?
    private var userStop = false
    private var failures = ReconnectWindow()
    @Published private(set) var switching = false
    // An installed tunnel keeps its own configuration until it disconnects.
    // If the provider rotates or removes that endpoint, never silently select its replacement.
    private var runningSnapshot:(Subscription,Endpoint)?
    var canRefresh:Bool {
        (idle || status == .connected) && !busy && !restoring && !switching && sourcePrompt == nil
    }
    var current:(Subscription,Endpoint)? {
        if !idle,let runningSnapshot {return runningSnapshot}
        if let server = telegramServer, library.selected == server.node.id {
            return (server.subscription,server.node)
        }
        for sub in library.records {
            if sub.snapshot.serviceError == nil, let node = sub.snapshot.nodes.first(where:{$0.id == library.selected}) { return (sub,node) }
        }
        return nil
    }
    var provider:String? {
        guard let url = Bundle.main.builtInPlugInsURL?.appendingPathComponent("PacketTunnel.appex"),
              let bundle = Bundle(url:url),
              let ext = bundle.infoDictionary?["NSExtension"] as? [String:Any],
              ext["NSExtensionPointIdentifier"] as? String == "com.apple.networkextension.packet-tunnel"
        else { return nil }
        return bundle.bundleIdentifier
    }
    var state:String {
        if switching {return "Переключение сервера…"}
        switch status {
        case .connected:
            if !available {return "Туннель запущен · нет сети"}
            if current?.1.isTelegram == true {
                if internetStatus == .unconfirmed {return "Telegram · сервер не ответил"}
                guard let used = telegramUsed else {return "Telegram · проверяем лимит…"}
                if used >= TelegramQuota.limit {return "Лимит исчерпан до 00:00 МСК"}
                return "Telegram и профиль · осталось " + TelegramQuota.remaining(used)
            }
            let tunnelName = activeRTC == nil ? "Туннель запущен" : "olcRTC"
            return tunnelName + " · " + internetStatus.title
        case .connecting:return "Подключение"
        case .reasserting:return "Переподключение"
        case .disconnecting:return "Отключение"
        default:return "Отключено"
        }
    }
    var idle:Bool { status == .invalid || status == .disconnected }
    private func openLibrary(_ scope:Vault.Scope) throws -> Library? {
        let data:Data
        do { data = try Vault.read("library",scope:scope) }
        catch CocoaError.fileReadNoSuchFile { return nil }
        return try JSONDecoder().decode(Library.self,from:data)
    }
    private func temporary(_ error:Error) {
        libraryScope = nil
        let detail:String
        if case Vault.Failure.keychain(let code) = error {
            detail = "Нет доступа к ключу в Keychain (код \(code))."
        } else {
            detail = "Не удалось открыть или сохранить защищённую библиотеку."
        }
        storageNotice = detail + " Изменения доступны только до закрытия приложения. Сохранённые данные не перезаписываются."
        manualOnly = true
        library.onDemand = false
    }
    func restore() async {
        guard restoring else { return }
        telegramServer = TelegramDirectory.cached()
        do {
            var shared:URL?
            do { shared = try Vault.folder(.shared).appendingPathComponent("library") }
            catch Vault.Failure.missingGroup {
                manualOnly = true
            }
            let local = try Vault.folder(.local).appendingPathComponent("library")
            let location = try LibraryLocation.choose(shared:shared,local:local)
            let scope:Vault.Scope = location == .shared ? .shared : .local
            library = try openLibrary(scope) ?? Library()
            libraryScope = scope
            let count = library.history.count
            trimHistory()
            if count != library.history.count {save()}
            if manualOnly { library.onDemand = false }
        } catch { temporary(error) }
        restoring = false
        pathMonitor.pathUpdateHandler = { [weak self] p in
            Task { @MainActor [weak self] in self?.updateNetwork(p) }
        }
        pathMonitor.start(queue:DispatchQueue(label:"NovaVPN.network"))
        await loadPreferences()
    }
    private func loadPreferences() async {
        guard let provider else {
            vpnNotice = "В установленном приложении нет расширения PacketTunnel. При подписи сохраните .appex и назначьте ему отдельный профиль."
            return
        }
        do {
            manager = try await NETunnelProviderManager.loadAllFromPreferences().first {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == provider
            }
            preferencesLoaded = true
            sync()
        } catch {
            vpnNotice = "iOS не разрешила загрузить VPN-профиль (код \((error as NSError).code)). Проверьте Network Extensions в обоих профилях подписи."
        }
    }
    func save() {
        guard let scope = libraryScope else { return }
        do { try Vault.put(JSONEncoder().encode(library),id:"library",scope:scope) }
        catch { temporary(error) }
    }
    func trimHistory() {
        library.history.removeAll { $0.time < Date().addingTimeInterval(-604800) }
        if library.history.count > 1500 {library.history = Array(library.history.prefix(1500))}
    }
    func log(_ stage:String,_ result:String,_ start:TimeInterval = ProcessInfo.processInfo.systemUptime,
             target:JournalTarget? = nil,network:String? = nil,attempt:UUID? = nil,state:String? = nil,duration:Int? = nil,agent:JournalAgent? = nil) {
        let ms = duration ?? Int(max(0,ProcessInfo.processInfo.systemUptime-start)*1000)
        let node = target ?? (stage == "vpn.session" ? currentTarget : nil)
        let version = stage == "vpn.session" ? Bundle.main.novaVersion : nil
        library.history.insert(Entry(stage:stage,result:result,milliseconds:ms,target:node,network:network ?? path,attempt:attempt,state:state,agent:agent,appVersion:version),at:0)
        trimHistory()
        save()
    }
    func sync() {
        retryPending()
        status = manager?.connection.status ?? .invalid
        if idle {runningSnapshot = nil}
        if status != lastState || (status == .connected && since != manager?.connection.connectedDate) {
            resetInternetStatus()
            telegramUsed = nil
            diagnosticTask?.cancel()
            latency.removeAll()
            if !checking.isEmpty {stopChecking()}
        }
        let newDate = manager?.connection.connectedDate
        // While the app was suspended the system may have replaced the session.
        if status == .connected, lastState == .connected, let since, let newDate, newDate != since {
            connectedAt = newDate
            log("vpn.session","iOS сообщает о новом сеансе VPN. Момент разрыва неизвестен.")
        }
        since = newDate
        if status != lastState {
            if status == .connected {
                connectedAt = since ?? Date()
                userStop = false
            }
            if lastState != nil {
                if idle && lastState != .invalid && lastState != .disconnected {
                    let elapsed = connectedAt.map {max(0,Int(Date().timeIntervalSince($0)*1000))}
                    let target = currentTarget
                    log("vpn.session",userStop ? "Остановлено по команде Nova" : "Отключение без команды Nova",target:target,duration:elapsed)
                    connectedAt = nil
                    if !userStop,let manager {
                        let disconnectPath = path
                        manager.connection.fetchLastDisconnectError { [weak self] error in
                            guard let e = error as NSError? else {
                                Task { @MainActor in
                                    self?.log("vpn.session","iOS не сообщила причину отключения",target:target,network:disconnectPath)
                                }
                                return
                            }
                            let domain = e.domain == NEVPNConnectionErrorDomain ? "iOS" : "Расширение"
                            let code = e.code
                            Task { @MainActor in
                                self?.log("vpn.session","\(domain) · код отключения \(code)",target:target,network:disconnectPath,state:"failed")
                            }
                        }
                        if manager.isOnDemandEnabled,failures.record(ProcessInfo.processInfo.systemUptime) {
                            disableRetries(manager)
                        }
                    }
                    userStop = false
                } else if !idle {log("vpn.session",state)}
            }
            lastState = status
        }
        if dashboardVisible {
            cellularIndicator.poll(phase: controlState, session: manager?.connection as? NETunnelProviderSession)
        }
        guard status == .connected, let session = manager?.connection as? NETunnelProviderSession else {
            bytes = [0,0]; speed = [0,0];return
        }
        statsRequest += 1
        let request = statsRequest
        let started = since
        let sent = ProcessInfo.processInfo.systemUptime
        let watchingTelegram = current?.1.isTelegram == true && UIApplication.shared.applicationState == .active
        let tag = (dashboardVisible || watchingTelegram) && available && !switching ? current?.1.outboundTag : nil
        var command = Data([1])
        if let tag {
            if sent - internetSampleAt > VPNInternetStatus.maxSampleAge {
                internetStatus = .unconfirmed
            }
            command.append(refreshInternet ? 3 : 2)
            command.append(contentsOf: tag.utf8)
            refreshInternet = false
        } else if dashboardVisible && available {
            internetStatus = .unconfirmed
        }
        try? session.sendProviderMessage(command) { [weak self] data in
            guard let data, let values = try? JSONDecoder().decode([UInt64].self,from:data),
                  (2...4).contains(values.count) else { return }
            Task { @MainActor in
                guard let self, request > self.appliedStats,
                      let connection = self.manager?.connection, connection === session,
                      connection.status == .connected, connection.connectedDate == started else { return }
                self.appliedStats = request
                let counters = Array(values.prefix(2))
                self.speed = zip(counters,self.bytes).map { $0 >= $1 ? $0 - $1 : 0 }
                self.bytes = counters
                guard let tag, self.available, self.current?.1.outboundTag == tag else { return }
                if self.current?.1.isTelegram == true {
                    self.internetSampleAt = sent
                    guard values.count == 4, values[3] <= TelegramQuota.limit,
                          ProcessInfo.processInfo.systemUptime - sent <= VPNInternetStatus.maxSampleAge else {
                        self.telegramUsed = nil
                        self.internetStatus = .unconfirmed
                        return
                    }
                    self.telegramUsed = values[2] == 3 ? values[3] : nil
                    if values[2] == 3 {
                        self.internetStatus = values[3] >= TelegramQuota.limit ? .partial : .verified
                    } else {
                        self.internetStatus = values[2] == 0 ? .checking : .unconfirmed
                    }
                    return
                }
                guard self.dashboardVisible else { return }
                self.internetSampleAt = sent
                self.internetStatus = VPNInternetStatus(stats: values, age: ProcessInfo.processInfo.systemUptime - sent)
            }
        }
    }
    func load(_ input:String, replacing previous:Subscription? = nil,shopKey:String? = nil,
              reveal:Bool = false,restoreDeleted:Bool = false,adding:Bool = false) async {
        guard !busy,!restoring,sourcePrompt == nil else { return }
        stopChecking()
        busy = true
        defer {
            subscriptionActivity = nil
            busy = false
        }
        let start = ProcessInfo.processInfo.systemUptime
        let importPath = path
        let text = input.trimmingCharacters(in:.whitespacesAndNewlines)
        let source = text.lowercased().hasPrefix("https://") ? URL(string:text) : nil
        let boundID = shopKey.flatMap { library.shopRecords?[$0] }
        let old = previous ?? source.flatMap { url in library.records.first { $0.source == url } }
            ?? library.records.first { $0.id == boundID }
        subscriptionActivity = old.map { SubscriptionActivity.refreshing($0.id) } ?? .adding
        @MainActor func report(_ error:Error) {
            if adding {subscriptionAddFailure = SubscriptionAddFailure(error:error)}
            else {message = (error as? ImportError)?.errorDescription ?? "Не удалось обновить подписку. Проверьте адрес и соединение."}
        }
        do {
            if old != nil && !idle && status != .connected {
                subscriptionProblem("Дождитесь завершения переключения VPN.",adding:adding)
                return
            }
            if let source {
                var policy = access
                if try policy.prepareForDownload(source) {
                    guard persistAccess(policy,adding:adding) else {return}
                }
            }
            let requestRecord = restoreDeleted ? old?.restoringDeletedServers() : old
            let item = try await Subscription.load(input,previous:requestRecord,access:access)
            try Task.checkCancellation()
            if let old {
                guard let i = library.records.firstIndex(where:{$0.id == old.id}) else { return }
                let retained = Set(item.snapshot.nodes.map(\.id))
                if let installed = library.installedServer,
                   let node = item.snapshot.nodes.first(where:{$0.id == installed && $0.isXrayJSON}),
                   old.snapshot.credentials[installed] != item.snapshot.credentials[installed] {
                    guard updateInstalledXray(item,node:node) else {return}
                }
                if let installed = library.installedServer, old.snapshot.nodes.contains(where:{$0.id == installed}),
                   !retained.contains(installed) {library.installedServer = nil}
                if let selected = library.selected,old.snapshot.nodes.contains(where:{$0.id == selected}),
                   !retained.contains(selected) {
                    if !idle {
                        runningSnapshot = current
                        message = "Список обновлён. Текущий сервер изменился или удалён. VPN продолжает работать до отключения. Для следующего подключения выберите сервер."
                    }
                    library.selected = nil
                }
                library.favorites.subtract(old.snapshot.nodes.map(\.id).filter{!retained.contains($0)})
                for node in old.snapshot.nodes {latency[node.id] = nil}
                library.records[i] = item
            } else { library.records.append(item) }
            if let source {library.suppressedSubscriptionSources?.remove(source.absoluteString)}
            if let shopKey, old == nil || old?.id == boundID {
                var ids = library.shopRecords ?? [:]
                ids[shopKey] = item.id
                library.shopRecords = ids
                library.suppressedShopImports?.remove(shopKey)
            }
            log("subscription","Узлов \(item.snapshot.nodes.count), пропущено \(item.snapshot.skipped)",start,network:importPath)
            if reveal {
                if item.snapshot.nodes.isEmpty {message = "В подписке нет доступных серверов."}
                else {revealSubscription = item.id}
            }
        } catch is CancellationError {
            return
        } catch let error as URLError where error.code == .cancelled && Task.isCancelled {
            return
        } catch ImportError.deviceLimit {
            if let source, let old, old.source == source,
               let index = library.records.firstIndex(where:{$0.id == old.id}) {
                library.records[index].markDeviceLimitReached()
            }
            report(ImportError.deviceLimit)
            log("subscription","Достигнут лимит устройств",start,network:importPath,state:"failed")
        } catch ImportError.appNotSupported {
            report(ImportError.appNotSupported)
            log("subscription","Провайдер сообщил, что приложение не поддерживается",start,network:importPath,state:"failed")
        } catch ImportError.deviceRequired {
            log("subscription","Провайдер требует ID установки",start,network:importPath)
            guard let source else {report(ImportError.deviceRequired);return}
            if access.allowed(source) {
                subscriptionProblem("ID отправлен, но провайдер не принял его. Уточните у провайдера поддержку заголовка x-hwid.",adding:adding)
            } else {askForID(source,shopKey:shopKey,reveal:reveal,restoreDeleted:restoreDeleted,adding:adding)}
        } catch {
            if case ImportError.expired = error, let i = library.records.firstIndex(where:{$0.id == old?.id}) { library.records[i].revoked = true }
            report(error)
            log("subscription","Ошибка импорта",start,network:importPath)
        }
    }
    private func disableRetries(_ manager:NETunnelProviderManager) {
        library.onDemand = false
        manager.isOnDemandEnabled = false
        manager.onDemandRules = []
        Task {
            do {
                try await manager.saveToPreferences()
                message = "Три обрыва за 5 минут. Автоподключение выключено. Выберите другой сервер или подключитесь вручную."
                log("vpn.session","Повторные обрывы · автоподключение выключено")
            } catch {
                message = "Не удалось отключить автоподключение. Проверьте настройки VPN в iOS."
                log("vpn.session","Не удалось остановить автоподключение")
            }
        }
    }
    func toggle(switchTo next:Endpoint? = nil) async {
        guard !busy,!restoring else { return }
        stopChecking()
        diagnosticTask?.cancel()
        startingVPN = idle
        cellularIndicator.stop()
        busy = true;defer { busy = false; switching = false; startingVPN = false }
        do {
            if let next {
                guard status == .connected else {return}
                if next.isTelegram {
                    _ = try telegramConfiguration()
                } else {
                    guard let sub = library.records.first(where: { !$0.revoked && $0.snapshot.nodes.contains(next) }) else {return}
                    _ = try sub.tunnelConfiguration(for:next)
                }
                switching = true
                log("vpn.session","Начато переключение сервера")
            }
            if !idle {
                if let m = manager, m.isOnDemandEnabled {
                    m.isOnDemandEnabled = false
                    m.onDemandRules = []
                    try await m.saveToPreferences()
                }
                userStop = true
                manager?.connection.stopVPNTunnel()
                sync()
                guard let next,let connection = manager?.connection else {return}
                for _ in 0..<120 {
                    if connection.status == .disconnected || connection.status == .invalid {break}
                    try await Task.sleep(nanoseconds:100_000_000)
                }
                sync()
                guard idle else {
                    message = "iOS ещё не отключила предыдущий сервер. Новый туннель не запускался."
                    log("vpn.session","Истекло время ожидания отключения",state:"timeout")
                    return
                }
                library.selected = next.id
                save()
            }
            failures = ReconnectWindow()
            userStop = false
            if let vpnNotice { message = vpnNotice; return }
            guard preferencesLoaded, let provider else { message = "Загружаются настройки VPN. Повторите попытку.";return }
            guard let (record,node) = current,!record.revoked else { message = "Сначала выберите доступный узел.";return }
            let data: Data
            if node.isTelegram {
                data = try telegramConfiguration()
            } else {
                data = try record.tunnelConfiguration(for:node)
            }
            let m = manager ?? NETunnelProviderManager()
            let former = (m.protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?["id"] as? String
            let id = UUID().uuidString
            if !manualOnly {
                do { try Vault.put(data,id:id) }
                catch { manualOnly = true; library.onDemand = false }
            }
            let proto = NETunnelProviderProtocol()
            proto.providerBundleIdentifier = provider
            proto.serverAddress = "Nova VPN"
            proto.providerConfiguration = ["id":id]
            proto.includeAllNetworks = !node.isTelegram
            m.protocolConfiguration = proto
            m.localizedDescription = "Nova VPN"
            m.isEnabled = true
            let automatic = library.onDemand && !manualOnly && !node.isTelegram
            m.onDemandRules = automatic ? [NEOnDemandRuleConnect()] : []
            m.isOnDemandEnabled = automatic
            try await m.saveToPreferences()
            try await m.loadFromPreferences()
            manager = m
            library.installedServer = node.id
            if let former,UUID(uuidString:former) != nil { try? Vault.remove(former) }
            log("vpn.session",node.isRTC ? "olcRTC · подключение к комнате " + (node.options["provider"] ?? "") : "Запуск расширения")
            guard let session = m.connection as? NETunnelProviderSession else { throw CocoaError(.featureUnsupported) }
            // Only the selected, validated profile goes over Apple's per-launch channel.
            // The persistent VPN profile contains only the opaque ID.
            if session.status == .disconnected || session.status == .invalid {
                try session.startTunnel(options:["novaID":id,"novaOutbound":data as NSData])
            }
            sync()
        } catch {
            message = (error as? ImportError)?.errorDescription ?? "iOS не запустила VPN. Разрешите создание профиля и проверьте подпись обоих компонентов."
            log("vpn.session","Ошибка запуска")
        }
    }
    // iOS may reconnect without launching Nova. Keep the saved launch
    // configuration in sync without replacing a running tunnel.
    private func updateInstalledXray(_ sub:Subscription,node:Endpoint) -> Bool {
        if !manualOnly,let config = manager?.protocolConfiguration as? NETunnelProviderProtocol,
           let id = config.providerConfiguration?["id"] as? String,UUID(uuidString:id) != nil {
            do {try Vault.put(sub.tunnelConfiguration(for:node),id:id)}
            catch {message = "Не удалось сохранить правила для автоподключения.";return false}
        }
        if !idle {message = "Настройки DNS и маршрутизации изменятся при следующем подключении."}
        return true
    }
    func setXrayRules(_ enabled:Bool, for subscriptionID:UUID) {
        guard !busy,!restoring,!switching,
              let index = library.records.firstIndex(where:{$0.id == subscriptionID}) else {return}
        var sub = library.records[index]
        sub.xrayRulesEnabled = enabled
        if let node = sub.snapshot.nodes.first(where:{$0.id == library.installedServer && $0.isXrayJSON}) {
            guard updateInstalledXray(sub,node:node) else {return}
        }
        library.records[index] = sub
        save()
    }
    func removeServer(_ node:Endpoint,from subscriptionID:UUID) async {
        guard !busy,!restoring,!switching,sourcePrompt == nil,
              let index = library.records.firstIndex(where:{$0.id == subscriptionID}),
              library.records[index].snapshot.nodes.contains(where:{$0.id == node.id}) else {return}
        let installed = (library.installedServer ?? library.selected) == node.id
        guard idle || (!installed && library.selected != node.id) else {
            message = "Сначала отключите VPN на этом сервере."
            return
        }
        stopChecking()
        busy = true
        defer {busy = false}
        if installed,let manager,
           let config = manager.protocolConfiguration as? NETunnelProviderProtocol,
           let id = config.providerConfiguration?["id"] as? String,UUID(uuidString:id) != nil {
            do {
                try await manager.removeFromPreferences()
                self.manager = nil
                try? Vault.remove(id)
            } catch {
                message = "Не удалось удалить конфигурацию этого сервера из iOS."
                return
            }
        }
        guard let i = library.records.firstIndex(where:{$0.id == subscriptionID}),
              library.records[i].removeServer(id:node.id) else {return}
        if library.installedServer == node.id {library.installedServer = nil}
        if library.selected == node.id {library.selected = nil}
        library.favorites.remove(node.id)
        latency[node.id] = nil
        if library.records[i].source == nil && library.records[i].snapshot.nodes.isEmpty {
            library.records.remove(at:i)
        }
        save()
    }

    var canRemoveSubscription:Bool { !busy && !restoring && !switching && sourcePrompt == nil }
    func remove(_ item:Subscription) async {
        guard canRemoveSubscription,let stored = library.records.first(where:{$0.id == item.id}) else {return}
        let nodes = Set(stored.snapshot.nodes.map(\.id))
        let plan = SubscriptionRemovalPlan(subscription:stored.id,nodes:nodes,selected:library.selected,
                                           installed:library.installedServer,
                                           runningSubscription:idle ? nil : current?.0.id,active:!idle)
        stopChecking(nodes)
        busy = true;defer { busy = false }
        do {
            if plan.stopTunnel {
                guard let m = manager else {
                    message = "Не удалось получить активный VPN-профиль. Сначала отключите VPN и повторите удаление."
                    return
                }
                if m.isOnDemandEnabled {
                    m.isOnDemandEnabled = false
                    m.onDemandRules = []
                    try await m.saveToPreferences()
                }
                userStop = true
                m.connection.stopVPNTunnel()
                for _ in 0..<120 {
                    if m.connection.status == .disconnected || m.connection.status == .invalid {break}
                    try await Task.sleep(nanoseconds:100_000_000)
                }
                sync()
                guard idle else {
                    message = "iOS ещё отключает VPN. Подписка сохранена. Повторите удаление после отключения."
                    return
                }
            }
            if plan.removeConfiguration, let m = manager {
                let id = (m.protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?["id"] as? String
                try await m.removeFromPreferences()
                manager = nil
                library.installedServer = nil
                if let id,UUID(uuidString:id) != nil {try? Vault.remove(id)}
                sync()
            }
            if plan.clearSelection {library.selected = nil}
            if library.installedServer.map(nodes.contains) == true {library.installedServer = nil}
            let keys = library.shopRecords?.filter{$0.value == stored.id}.map(\.key) ?? []
            if !keys.isEmpty {
                var hidden = library.suppressedShopImports ?? []
                hidden.formUnion(keys)
                library.suppressedShopImports = hidden
            }
            if let source = stored.source {
                var hidden = library.suppressedSubscriptionSources ?? []
                hidden.insert(source.absoluteString)
                library.suppressedSubscriptionSources = hidden
            }
            library.records.removeAll { $0.id == stored.id }
            library.shopRecords = library.shopRecords?.filter { $0.value != stored.id }
            library.favorites.subtract(nodes)
            for id in nodes {latency[id] = nil}
            save()
        } catch { message = "Не удалось удалить VPN-профиль." }
    }
}
