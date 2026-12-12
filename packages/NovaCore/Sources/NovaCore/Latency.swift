import Foundation
import Network

public enum Latency: Equatable, Sendable {
    case milliseconds(Int)
    case timeout, failed, cancelled

    public var label:String {
        switch self {
        case .milliseconds(let ms): return "\(ms) мс"
        case .timeout: return "Таймаут"
        case .failed: return "Нет связи"
        case .cancelled: return "Пинг"
        }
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
                case .failed: stream.yield(.failed)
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
}
