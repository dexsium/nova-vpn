import SwiftUI
import NetworkExtension
import Control
import NovaCore

enum RouteList: String, Identifiable {
    case domains, ips
    var id: String { rawValue }
    var title: String { self == .domains ? "Домены" : "IP-адреса" }
    var icon: String { self == .domains ? "globe" : "network" }
}
extension VPNRules {
    subscript(_ kind: RouteList) -> [String] {
        get { kind == .domains ? domains : ips }
        set { if kind == .domains { domains = newValue } else { ips = newValue } }
    }
}

struct RouteReport: Decodable, Sendable {
    struct Issue: Decodable, Sendable {
        let line: Int
        let reason: String
    }
    let values: [String]
    let issues: [Issue]
    let duplicates: Int

    static func parse(_ kind: RouteList, text: String, existing: [String]) -> RouteReport? {
        struct Request: Encodable { let kind, text: String; let existing: [String] }
        let request = Request(kind: kind.rawValue, text: text, existing: existing)
        guard let data = try? JSONEncoder().encode(request),
              let report = ControlRouteList(data) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: report)
    }
}

@MainActor private final class RouteReply {
    var pending: CheckedContinuation<Data?, Never>?
    func finish(_ data: Data?) {
        pending?.resume(returning: data)
        pending = nil
    }
}

@MainActor final class RoutingModel: ObservableObject {
    @Published private(set) var rules: VPNRules?
    @Published private(set) var applying = false
    @Published private(set) var error: String?
    @Published private(set) var confirmed: Int64?
    private var store: RouteStore { get throws { RouteStore(root: try Vault.folder()) } }

    private func seed() throws -> Data {
        guard let url = Bundle.main.url(forResource: "Jeton", withExtension: "json") else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        let data = try Data(contentsOf: url)
        guard ControlValidateRules(data) else { throw CocoaError(.fileReadCorruptFile) }
        return data
    }

    func load() {
        guard !applying else { return }
        do {
            let data = try store.bootstrap(seed)
            guard ControlValidateRules(data) else { throw CocoaError(.fileReadCorruptFile) }
            rules = try JSONDecoder().decode(VPNRules.self, from: data)
            error = nil
        } catch {
            self.error = "Не удалось открыть правила в общем хранилище. Проверьте доступ приложения и расширения к общей папке."
        }
    }

    func includeCabinetOnce(_ model: Model) async {
        guard !applying, !model.restoring, !model.busy, !model.switching,
              var next = rules, let host = Cabinet.home.host,
              next.seedCabinetOnce(host) else { return }
        switch model.manager?.connection.status ?? model.status {
        case .connected, .disconnected, .invalid:
            await save(next, model: model)
        default:
            break
        }
    }

    private func send(_ bytes: Data, to session: NETunnelProviderSession) async -> RouteStatus? {
        let reply = RouteReply()
        let data: Data? = await withCheckedContinuation { continuation in
            reply.pending = continuation
            do {
                try session.sendProviderMessage(bytes) { response in
                    Task { @MainActor in reply.finish(response) }
                }
            } catch { reply.finish(nil) }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                reply.finish(nil)
            }
        }
        guard let data else { return nil }
        return try? JSONDecoder().decode(RouteStatus.self, from: data)
    }

    func journal(_ m: Model, action: Int) async -> RouteStatus? {
        guard (0...2).contains(action), let session = m.manager?.connection as? NETunnelProviderSession,
              session.status == .connected else { return nil }
        return await send(Data([6, UInt8(action)]), to: session)
    }

    func status(_ m: Model) async -> RouteStatus? {
        guard let session = m.manager?.connection as? NETunnelProviderSession,
              session.status == .connected else { confirmed = nil; return nil }
        let result = await send(Data([5]), to: session)
        confirmed = result?.version
        return result
    }

    func restore(_ kind: RouteList?, model: Model) async {
        guard var next = rules, let initial = try? JSONDecoder().decode(VPNRules.self, from: seed()) else {
            error = "Не удалось прочитать встроенный список Jeton."
            return
        }
        if let kind { next[kind] = initial[kind] }
        else { next.ips = initial.ips; next.domains = initial.domains }
        await save(next, model: model)
    }

    @discardableResult
    func save(_ candidate: VPNRules, model: Model) async -> Bool {
        guard let old = rules, !applying else { return false }
        guard old.version == candidate.version, old.version < Int64.max,
              !model.busy, !model.switching, !model.restoring else {
            error = "Настройки или состояние VPN изменились. Повторите попытку."
            return false
        }
        applying = true
        error = nil
        defer { applying = false }
        var next = candidate
        next.version += 1
        do {
            let data = try JSONEncoder().encode(next)
            let valid = await Task.detached { ControlValidateRules(data) }.value
            guard valid else {
                error = "Правила не применены. Проверьте записи и размер списка (до 2 МБ)."
                return false
            }
            let storage = try store
            let session = model.manager?.connection as? NETunnelProviderSession
            switch session?.status ?? model.status {
            case .disconnected, .invalid:
                guard !model.busy, !model.switching else { throw CocoaError(.fileWriteUnknown) }
                try storage.saveOffline(data)
                rules = next
                confirmed = nil
            case .connected:
                guard model.current?.1.isTelegram != true else {
                    error = "Бесплатный сервер работает только для Telegram. Отключите его, чтобы изменить правила других серверов."
                    return false
                }
                guard let session else { throw CocoaError(.fileWriteUnknown) }
                let id = UUID()
                try storage.stage(data, id: id)
                let reply = await send(Data([4]) + Data(id.uuidString.utf8), to: session)
                let saved = try storage.cancelAndRead(id)
                guard saved == data else { throw CocoaError(.fileWriteUnknown) }
                rules = next
                // A reply may be lost after the provider has already committed.
                var ack = reply
                if ack == nil { ack = await status(model) }
                guard ack?.version == next.version, ack?.enabled == next.enabled else {
                    confirmed = nil
                    error = "Нет ответа от ядра. Состояние неизвестно. Проверьте версию в диагностике."
                    return false
                }
                confirmed = next.version
            default:
                error = "Дождитесь завершения подключения или отключения VPN."
                return false
            }
            return true
        } catch {
            self.error = "Настройки не применены. Проверьте состояние VPN и повторите попытку."
            return false
        }
    }
}
