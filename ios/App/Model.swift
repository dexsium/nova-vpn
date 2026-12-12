import Foundation
import NetworkExtension
import NovaCore
import SwiftUI

struct Library: Codable {
    var records:[Subscription] = []
    var favorites:Set<UUID> = []
    var selected:UUID?
    var history:[Entry] = []
    var accepted = false
    var agent:Agent?
    var onDemand = false
    // Optional for compatibility with encrypted libraries from builds 001–003.
    var sourceAccess:SourceAccess?
}
struct SourcePrompt:Identifiable {
    let id = UUID()
    let url:URL
    let origin:String
}
struct Entry: Codable, Identifiable {
    var id = UUID()
    var time = Date()
    let stage:String
    let result:String
    let milliseconds:Int
}

@MainActor final class Model: ObservableObject {
    @Published var library = Library()
    @Published var status = NEVPNStatus.invalid
    @Published var busy = false
    @Published var message:String?
    @Published var bytes:[UInt64] = [0,0]
    @Published var speed:[UInt64] = [0,0]
    @Published var since:Date?
    @Published var diagnostic = ""
    @Published var sourcePrompt:SourcePrompt?
    var access:SourceAccess { library.sourceAccess ?? SourceAccess() }
    func askForID(_ url:URL) {
        guard let origin = SourceAccess.origin(url) else { message = ImportError.invalid.errorDescription;return }
        guard !sessionOnly else { message = "Для постоянного ID нужен доступ к защищённому хранилищу. Разблокируйте iPhone и повторите запуск.";return }
        sourcePrompt = SourcePrompt(url:url,origin:origin)
    }
    func approve(_ prompt:SourcePrompt) async {
        guard !busy,!sessionOnly,SourceAccess.origin(prompt.url) == prompt.origin else {return}
        var updated = access
        updated.authorize(prompt.url)
        // Persist before the request so a timeout or crash cannot register a second identity.
        let earlier = library.sourceAccess
        library.sourceAccess = updated
        save()
        guard !sessionOnly else {
            library.sourceAccess = earlier
            message = "Не удалось сохранить ID. Он не отправлен."
            return
        }
        await load(prompt.url.absoluteString)
    }
    func revoke(_ origin:String) {
        guard !busy else {return}
        library.sourceAccess?.revoke(origin)
        save()
        if sessionOnly { message = "Передача отключена для этой сессии. Не удалось сохранить изменение." }
    }
    @Published var latency:[UUID:Latency] = [:]
    @Published var checking:Set<UUID> = []
    private var checkTask:Task<Void,Never>?
    private var checkID = UUID()
    func stopChecking() {
        checkID = UUID()
        checkTask?.cancel()
        checkTask = nil
        checking.removeAll()
    }
    func measure(_ nodes:[Endpoint]) {
        guard idle,!busy,!nodes.isEmpty else {return}
        stopChecking()
        let run = checkID
        checking = Set(nodes.map(\.id))
        for id in checking { latency[id] = nil }
        checkTask = Task {
            let deadline = ProcessInfo.processInfo.systemUptime + 45
            await withTaskGroup(of:(UUID,Latency).self) { group in
                var iterator = nodes.makeIterator()
                for _ in 0..<2 {
                    if let node = iterator.next() {
                        group.addTask { (node.id,await Latency.measure(host:node.host,port:node.port)) }
                    }
                }
                while let (id,result) = await group.next() {
                    guard run == checkID, idle, !Task.isCancelled else {group.cancelAll();break}
                    latency[id] = result
                    checking.remove(id)
                    if ProcessInfo.processInfo.systemUptime < deadline,let node = iterator.next() {
                        group.addTask { (node.id,await Latency.measure(host:node.host,port:node.port)) }
                    }
                }
            }
            if run == checkID {
                if !checking.isEmpty { message = "Проверка завершена по лимиту времени. Оставшиеся узлы можно проверить отдельно." }
                checking.removeAll()
                checkTask = nil
            }
        }
    }
    var manager:NETunnelProviderManager?
    @Published private(set) var restoring = true
    @Published private(set) var storageNotice:String?
    @Published private(set) var vpnNotice:String?
    @Published private(set) var manualOnly = false
    private var libraryScope:Vault.Scope?
    private var preferencesLoaded = false
    var sessionOnly:Bool { !restoring && libraryScope == nil }
    var lastState:NEVPNStatus?
    var current:(Subscription,Endpoint)? {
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
        switch status {
        case .connected:return "Туннель запущен · связь не подтверждена"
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
            if manualOnly { library.onDemand = false }
        } catch { temporary(error) }
        restoring = false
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
    func log(_ stage:String,_ result:String,_ start:TimeInterval = ProcessInfo.processInfo.systemUptime) {
        library.history.removeAll { $0.time < Date().addingTimeInterval(-604800) }
        library.history.insert(Entry(stage:stage,result:result,milliseconds:Int(max(0,ProcessInfo.processInfo.systemUptime-start)*1000)),at:0)
        library.history = Array(library.history.prefix(1500))
        save()
    }
    func sync() {
        status = manager?.connection.status ?? .invalid
        if !idle && !checking.isEmpty {stopChecking()}
        since = manager?.connection.connectedDate
        if status != lastState {
            if lastState != nil { log("vpn.session",state) }
            lastState = status
        }
        guard status == .connected, let session = manager?.connection as? NETunnelProviderSession else {
            bytes = [0,0]; speed = [0,0];return
        }
        try? session.sendProviderMessage(Data([1])) { [weak self] data in
            guard let data, let values = try? JSONDecoder().decode([UInt64].self,from:data),values.count == 2 else { return }
            Task { @MainActor in
                guard let self else { return }
                self.speed = zip(values,self.bytes).map { $0 >= $1 ? $0 - $1 : 0 }
                self.bytes = values
            }
        }
    }
    func load(_ input:String, replacing previous:Subscription? = nil) async {
        guard !busy,!restoring,sourcePrompt == nil else { return }
        stopChecking()
        busy = true;defer { busy = false }
        let start = ProcessInfo.processInfo.systemUptime
        let text = input.trimmingCharacters(in:.whitespacesAndNewlines)
        let source = text.lowercased().hasPrefix("https://") ? URL(string:text) : nil
        let old = previous ?? source.flatMap { url in library.records.first { $0.source == url } }
        do {
            let item = try await Subscription.load(input,previous:old,access:access)
            try Task.checkCancellation()
            if let old {
                guard let i = library.records.firstIndex(where:{$0.id == old.id}) else { return }
                if let (_,previous) = current,old.snapshot.nodes.contains(previous) {
                    let matches = item.snapshot.nodes.filter { $0.address == previous.address && $0.kind == previous.kind && $0.transport == previous.transport && $0.security == previous.security && $0.options == previous.options && item.snapshot.credentials[$0.id] == old.snapshot.credentials[previous.id] }
                    library.selected = matches.count == 1 ? matches.first?.id : nil
                }
                for node in old.snapshot.nodes {latency[node.id] = nil}
                library.records[i] = item
            } else { library.records.append(item) }
            log("subscription","Узлов \(item.snapshot.nodes.count), пропущено \(item.snapshot.skipped)",start)
        } catch ImportError.deviceRequired {
            log("subscription","Провайдер требует ID установки",start)
            guard let source else {message = ImportError.deviceRequired.errorDescription;return}
            if access.allowed(source) {
                message = "ID отправлен, но провайдер не принял его. Уточните у провайдера поддержку заголовка x-hwid."
            } else {askForID(source)}
        } catch {
            if case ImportError.expired = error, let i = library.records.firstIndex(where:{$0.id == old?.id}) { library.records[i].revoked = true }
            message = (error as? ImportError)?.errorDescription ?? "Не удалось обновить подписку. Проверьте адрес и соединение."
            log("subscription","Ошибка импорта",start)
        }
    }
    func toggle() async {
        guard !busy,!restoring else { return }
        stopChecking()
        busy = true;defer { busy = false }
        do {
            if !idle {
                if let m = manager, m.isOnDemandEnabled {
                    m.isOnDemandEnabled = false
                    try await m.saveToPreferences()
                }
                manager?.connection.stopVPNTunnel()
                sync();return
            }
            if let vpnNotice { message = vpnNotice; return }
            guard preferencesLoaded, let provider else { message = "Загружаются настройки VPN. Повторите попытку.";return }
            guard let (record,node) = current,!record.revoked else { message = "Сначала выберите доступный узел.";return }
            let data = try record.snapshot.configuration(for:node)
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
            proto.includeAllNetworks = true
            m.protocolConfiguration = proto
            m.localizedDescription = "Nova VPN"
            m.isEnabled = true
            let automatic = library.onDemand && !manualOnly
            m.onDemandRules = automatic ? [NEOnDemandRuleConnect()] : []
            m.isOnDemandEnabled = automatic
            try await m.saveToPreferences()
            try await m.loadFromPreferences()
            manager = m
            if let former,UUID(uuidString:former) != nil { try? Vault.remove(former) }
            log("vpn.session","Запуск расширения")
            guard let session = m.connection as? NETunnelProviderSession else { throw CocoaError(.featureUnsupported) }
            // Only a locally generated single outbound goes over Apple's per-launch channel.
            // The persistent VPN profile contains only the opaque ID.
            try session.startTunnel(options:["novaID":id,"novaOutbound":data as NSData])
            sync()
        } catch {
            message = (error as? ImportError)?.errorDescription ?? "iOS не запустила VPN. Разрешите создание профиля и проверьте подпись обоих компонентов."
            log("vpn.session","Ошибка запуска")
        }
    }
    func remove(_ item:Subscription) async {
        guard idle,!busy else {return}
        stopChecking()
        busy = true;defer { busy = false }
        do {
            if vpnNotice == nil, let m = manager, let id = (m.protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?["id"] as? String,UUID(uuidString:id) != nil {
                try await m.removeFromPreferences()
                manager = nil
                try? Vault.remove(id)
            }
            if current?.0.id == item.id { library.selected = nil }
            library.records.removeAll { $0.id == item.id }
            library.favorites.subtract(item.snapshot.nodes.map(\.id))
            save()
        } catch { message = "Не удалось удалить VPN-профиль." }
    }
}
