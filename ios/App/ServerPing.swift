import Control
import Foundation
import NetworkExtension
import NovaCore

struct ServerPing {
    let node: Endpoint
    let settings: PingSettings
    let tunnel: NETunnelProviderSession?
    let profile: Data?

    struct Reading {
        let id: UUID
        let latency: Latency
        let detail: String
        let elapsed: Int
    }

    private struct Reply: Decodable {
        let Code: String
        let Milliseconds: Int
        let Status: Int

        var latency: Latency {
            switch Code {
            case "ok" where Milliseconds > 0: return .milliseconds(Milliseconds)
            case "cancelled": return .cancelled
            case "timeout": return .timeout
            case "notFound": return .dns
            case "refused": return .refused
            case "reset": return .reset
            default: return .failed
            }
        }

        var summary: String {
            switch Code {
            case "ok": return Status > 0 ? "HTTP \(Status)" : "Получен эхо-ответ"
            case "http": return "Неожиданный ответ HTTP \(Status)"
            case "large": return "Ответ больше 256 КБ"
            case "profile": return "Не удалось открыть выбранный профиль"
            case "icmpUnavailable", "denied": return "ICMP недоступен"
            case "invalid": return "Проверьте параметры пинга"
            case "timeout": return "Время ожидания истекло"
            case "notFound": return "Ошибка DNS"
            case "cancelled": return "Проверка остановлена"
            default: return "Не получен полный ответ"
            }
        }
    }

    func run(active: Bool) async -> Reading {
        if settings.method == .tcp {
            let (id, value, ms) = await Latency.timed(node)
            return Reading(id: id, latency: value, detail: value.detail(active: active, port: node.port), elapsed: ms)
        }
        let start = ProcessInfo.processInfo.systemUptime
        let proxy = settings.method.isProxy
        let parameters: [String: Any] = proxy ? [
            "method": settings.method.rawValue, "mode": settings.mode.rawValue,
            "timeout": settings.timeout, "url": settings.url, "disableMux": settings.disableMux,
            "tag": node.outboundTag
        ] : ["method": "ICMP", "host": node.host, "port": node.port]
        var reply: Reply?
        if !Task.isCancelled, let request = try? JSONSerialization.data(withJSONObject: parameters) {
            let data: Data?
            if let tunnel {
                data = await self.send(request, via: tunnel)
            } else if let handle = ControlNewPingRun(), !proxy || profile != nil {
                data = await withTaskCancellationHandler(operation: {
                    await Task.detached(priority: .utility) {
                        handle.measure(request, profile: profile)
                    }.value
                }, onCancel: { handle.stop() })
            } else {
                data = nil
            }
            if let data { reply = try? JSONDecoder().decode(Reply.self, from: data) }
        }
        let value: Latency = Task.isCancelled ? .cancelled : (reply?.latency ?? .failed)
        let ms: Int
        if case .milliseconds(let t) = value { ms = t }
        else { ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000) }
        let kind = proxy ? "\(settings.method.rawValue) · \(settings.mode.rawValue) · \(settings.timeout) с" : "ICMP"
        let summary = reply?.summary ?? (tunnel == nil ? "Проверка недоступна" : "Нет ответа от расширения VPN")
        return Reading(id: node.id, latency: value, detail: kind + " · " + summary, elapsed: ms)
    }

    private func send(_ request: Data, via session: NETunnelProviderSession) async -> Data? {
        let id = Data(UUID().uuidString.utf8)
        let stream = AsyncStream<Data> { replies in
            let timer = Task {
                try? await Task.sleep(nanoseconds: UInt64(settings.timeout + 2) * 1_000_000_000)
                if !Task.isCancelled { replies.finish() }
            }
            replies.onTermination = { reason in
                timer.cancel()
                if case .cancelled = reason {
                    try? session.sendProviderMessage(Data([8]) + id, responseHandler: nil)
                }
            }
            do {
                try session.sendProviderMessage(Data([7]) + id + request) { data in
                    if let data { replies.yield(data) }
                    replies.finish()
                }
            } catch { replies.finish() }
        }
        for await data in stream { return data }
        return nil
    }
}
