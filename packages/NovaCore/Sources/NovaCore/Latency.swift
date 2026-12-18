import Foundation
import Network

public enum Latency: Equatable, Sendable {
    case milliseconds(Int)
    case timeout, failed, cancelled, dns, refused, reset, limit
    public var outcome:String {
        switch self {
        case .milliseconds:return "ok"
        case .timeout:return "timeout"
        case .cancelled:return "cancelled"
        default:return "failed"
        }
    }
    public var summary:String {
        switch self {
        case .milliseconds:return "TCP-соединение установлено"
        case .timeout:return "Таймаут · нет ответа за 5 с"
        case .failed:return "Не удалось открыть TCP-соединение"
        case .cancelled:return "Проверка остановлена"
        case .dns:return "Ошибка DNS"
        case .refused:return "Сервер отклонил TCP-соединение"
        case .limit:return "Лимит Telegram исчерпан"
        case .reset:return "TCP-соединение сброшено"
        }
    }

    public var label:String {
        switch self {
        case .milliseconds(let ms): return "\(ms) мс"
        case .timeout: return "Таймаут"
        case .failed,.refused,.reset: return "Нет связи"
        case .limit:return "Лимит"
        case .dns:return "DNS"
        case .cancelled: return "Пинг"
        }
    }

    public func detail(active:Bool,port:Int) -> String {
        let mode = active ? "VPN включён · доступность удалённого порта не подтверждена" : "Прямой TCP при отключённой Nova"
        return mode + " · порт \(port) · " + summary
    }

    /// Measures the connection handshake, including name resolution. No payload is sent.
    public static func measure(host:String, port:Int) async -> Latency {
        guard let value = UInt16(exactly:port), let number = NWEndpoint.Port(rawValue:value) else {return .failed}
        let connection = NWConnection(host:NWEndpoint.Host(host),port:number,using:.tcp)
        let queue = DispatchQueue(label:"nova.tcp")
        let stream = AsyncStream<Latency> { stream in
            let start = DispatchTime.now().uptimeNanoseconds
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let delta = DispatchTime.now().uptimeNanoseconds - start
                    stream.yield(.milliseconds(max(1,Int((delta+500_000)/1_000_000))))
                case .failed(let error):
                    switch error {
                    case .dns:stream.yield(.dns)
                    case .posix(.ECONNREFUSED):stream.yield(.refused)
                    case .posix(.ECONNRESET):stream.yield(.reset)
                    default:stream.yield(.failed)
                    }
                case .cancelled: stream.yield(.cancelled)
                default: return
                }
                stream.finish()
            }
            let timeout = DispatchWorkItem {
                stream.yield(.timeout)
                stream.finish()
            }
            stream.onTermination = { _ in
                timeout.cancel()
                connection.stateUpdateHandler = nil
                connection.cancel()
            }
            queue.asyncAfter(deadline:.now()+5,execute:timeout)
            connection.start(queue:queue)
        }
        for await result in stream {return Task.isCancelled ? .cancelled : result}
        return .cancelled
    }

    public static func timed(_ node:Endpoint) async -> (UUID,Latency,Int) {
        let start = ProcessInfo.processInfo.systemUptime
        let value = await measure(host:node.host,port:node.port)
        let ms = Int((ProcessInfo.processInfo.systemUptime-start)*1000)
        if case .milliseconds(let t) = value { return (node.id,value,t) }
        return (node.id,value,ms)
    }
}
