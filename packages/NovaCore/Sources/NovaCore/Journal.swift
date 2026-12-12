import Foundation
import CryptoKit

/// Stored only in the encrypted library. Never serialize this type into a shared report.
public struct JournalTarget:Codable,Equatable {
    public let name:String
    public let address:String
    public let profile:String
    public let alias:String
    public init(agent:URL) {
        name = "Агент диагностики"
        address = agent.host ?? ""
        profile = "HTTPS"
        alias = "Агент"
    }

    public init(_ sub:Subscription,_ node:Endpoint) {
        name = String(node.name.prefix(160))
        address = node.address
        profile = String(sub.title.prefix(160))
        // Subscription UUID is local and stable across refresh. Do not hash the access key.
        let seed = [sub.id.uuidString,node.name,node.address,node.transport,node.security].joined(separator:"\u{0}")
        let tag = SHA256.hash(data:Data(seed.utf8)).prefix(5).map { String(format:"%02X",$0) }.joined()
        alias = "Узел " + tag
    }
}

public struct Entry:Codable,Identifiable {
    public let id:UUID
    public let time:Date
    public let stage:String
    public let result:String
    public let milliseconds:Int
    // Optional so an existing encrypted library still decodes after an upgrade.
    public let target:JournalTarget?
    public let network:String?
    public let attempt:UUID?
    public let state:String?

    public init(stage:String,result:String,milliseconds:Int,target:JournalTarget? = nil,
                network:String? = nil,attempt:UUID? = nil,state:String? = nil) {
        id = UUID()
        time = Date()
        self.stage = stage
        self.result = result
        self.milliseconds = milliseconds
        self.target = target
        self.network = network
        self.attempt = attempt
        self.state = state
    }

    public var title:String {
        switch stage {
        case "network.path":return "Сеть iPhone"
        case "dns":return "DNS сервера"
        case "tls":return "TLS агента"
        case "transport":return "Соединение с VPS"
        case "data":return "Контрольный запрос"
        case "stop":return "Проверка остановлена"
        case "tcp":return "TCP · VPN-сервер"
        case "ping":return "Пинг TCP"
        case "agent.http":return "Агент · HTTPS"
        case "agent.pair":return "Привязка агента"
        case "vpn.session":return "Подключение VPN"
        case "subscription":return "Подписка"
        default:return "Событие"
        }
    }

    public func matches(_ filter:String) -> Bool {
        let term = filter.trimmingCharacters(in:.whitespacesAndNewlines)
        let fields = [title,stage,result,network,target?.profile,target?.name,target?.address,target?.alias]
        return term.isEmpty || fields.compactMap{$0}.contains { $0.localizedCaseInsensitiveContains(term) }
    }
}

public enum Journal {
    /// Only controlled status messages come from the app. Never include remote errors,
    /// node names, URLs, hostnames, raw endpoint IDs or profile labels in the report.
    public static func report(_ entries:[Entry],json:Bool = false) -> String {
        let time = ISO8601DateFormatter()
        time.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        return entries.compactMap { e -> String? in
            let ts = time.string(from:e.time)
            if json {
                var object:[String:Any] = ["schema":1,"id":e.id.uuidString,"ts":ts,"stage":e.stage,
                                           "result":e.result,"duration_ms":e.milliseconds]
                object["node"] = e.target?.alias
                object["network"] = e.network
                object["attempt_id"] = e.attempt?.uuidString
                object["state"] = e.state
                guard let data = try? JSONSerialization.data(withJSONObject:object,options:.sortedKeys) else {return nil}
                return String(decoding:data,as:UTF8.self)
            }
            let duration = e.state == "started" || e.milliseconds == 0 ? nil : "\(e.milliseconds) мс"
            let attempt = e.attempt.map {"№"+String($0.uuidString.prefix(8))}
            let pieces:[String?] = [ts,attempt,e.title,e.target?.alias,e.network,e.result,duration]
            return pieces.compactMap{$0}.joined(separator:" · ")
        }.joined(separator:"\n")
    }
}
