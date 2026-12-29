import Control
import Foundation
import NetworkExtension
import NovaCore

struct ServerPing {
    let node: Endpoint
    let settings: PingSettings
    let tunnel: NETunnelProviderSession?
    let snapshot: Snapshot?
    let telegramProfile: Data?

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
            case "limit": return .limit
            case "cancelled": return .cancelled
            case "timeout": return .timeout
            case "notFound": return .dns
            case "refused": return .refused
            case "reset": return .reset
            default: return .failed
            }
        }

        func summary(telegram: Bool) -> String {
            switch Code {
            case "limit": return "Лимит Telegram исчерпан"
            case "ok" where telegram: return "Получен ответ Telegram"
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
        if !node.isTelegram, settings.method == .tcp {
            let (id, value, ms) = await Latency.timed(node)
            return Reading(id: id, latency: value, detail: value.detail(active: active, port: node.port), elapsed: ms)
        }
        let start = ProcessInfo.processInfo.systemUptime
        let proxy = node.isTelegram || settings.method.isProxy
        let parameters: [String: Any]
        if node.isTelegram {
            parameters = ["method": "TELEGRAM", "timeout": settings.timeout, "tag": node.outboundTag]
        } else if proxy {
            parameters = [
                "method": settings.method.rawValue, "mode": settings.mode.rawValue,
                "timeout": settings.timeout, "url": settings.url, "disableMux": settings.disableMux,
                "tag": node.outboundTag
            ]
        } else {
            parameters = ["method": "ICMP", "host": node.host, "port": node.port]
        }
        var reply: Reply?
        if !Task.isCancelled, let request = try? JSONSerialization.data(withJSONObject: parameters) {
            let data: Data?
            if let tunnel {
                data = await self.send(request, via: tunnel)
            } else if let assets = try? RoutingAssets.path(),ControlConfigureAssets(assets),let handle = ControlNewPingRun() {
                data = await withTaskCancellationHandler(operation: {
                    await Task.detached(priority: .userInitiated) { () -> Data? in
                        // Build only the selected outbound, off the UI thread.
                        let profile = node.isTelegram ? telegramProfile : (try? snapshot?.configuration(for:node,useProfileRules:false))
                        guard !proxy || profile != nil else { return nil }
                        return handle.measure(request, profile: profile)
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
        let kind = node.isTelegram ? "Telegram · MTProto" : proxy ? "\(settings.method.rawValue) · \(settings.mode.rawValue) · \(settings.timeout) с" : "ICMP"
        let summary = reply?.summary(telegram: node.isTelegram) ?? (tunnel == nil ? "Проверка недоступна" : "Нет ответа от расширения VPN")
        return Reading(id: node.id, latency: value, detail: kind + " · " + summary, elapsed: ms)
    }

    private func send(_ request: Data, via session: NETunnelProviderSession) async -> Data? {
        let id = Data(UUID().uuidString.utf8)
        let stream = AsyncStream<Data> { replies in
            let timer = Task {
                // Allow a short delivery margin after the provider's own deadline.
                try? await Task.sleep(nanoseconds: UInt64(settings.timeout) * 1_000_000_000 + 300_000_000)
                if !Task.isCancelled {
                    try? session.sendProviderMessage(Data([8]) + id, responseHandler: nil)
                    replies.finish()
                }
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
