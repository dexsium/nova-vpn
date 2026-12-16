import Foundation
import CryptoKit

public enum JournalNetwork:String,CaseIterable {
    case wifi, cellular, ethernet, offline, unknown

    public var label:String {
        switch self {
        case .wifi:return "Wi-Fi"
        case .cellular:return "Сотовая сеть"
        case .ethernet:return "Ethernet"
        case .offline:return "Нет сетевого пути"
        case .unknown:return "Сеть не определена"
        }
    }

    // A VPN interface or a metered path alone doesn't identify the physical link.
    public init(online:Bool,wifi:Bool,cellular:Bool,wired:Bool) {
        guard online else {self = .offline;return}
        switch (wifi,cellular,wired) {
        case (true,false,false):self = .wifi
        case (false,true,false):self = .cellular
        case (false,false,true):self = .ethernet
        default:self = .unknown
        }
    }

    public init(snapshot:String?) {
        let name = snapshot?.split(separator:"·",maxSplits:1).first?.trimmingCharacters(in:.whitespaces)
        self = Self.allCases.first { $0.label == name } ?? .unknown
    }
}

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
        var fields = [sub.id.uuidString,node.name,node.address,node.transport,node.security]
        if node.isRTC {fields.append(node.options["room"] ?? "")}
        let seed = fields.joined(separator:"\u{0}")
        let tag = SHA256.hash(data:Data(seed.utf8)).prefix(5).map { String(format:"%02X",$0) }.joined()
        alias = "Узел " + tag
    }
}

public struct JournalAgent:Codable,Equatable {
    public let name:String
    public let id:String
    public let port:Int
    public var label:String { "Агент " + id + " · порт " + String(port) }
    public init(origin:URL,certificate:Data?,name:String?) {
        self.name = String((name ?? "Агент").prefix(64))
        port = origin.port ?? 443
        let identity = certificate ?? Data(origin.absoluteString.utf8)
        id = SHA256.hash(data:identity).prefix(6).map { String(format:"%02X",$0) }.joined()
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
    public let agent:JournalAgent?
    public let network:String?
    public var connection:JournalNetwork { JournalNetwork(snapshot:network) }
    public let attempt:UUID?
    public let state:String?
    public let inspection:InspectionRecord?
    public let appVersion:String?

    public init(stage:String,result:String,milliseconds:Int,target:JournalTarget? = nil,
                network:String? = nil,attempt:UUID? = nil,state:String? = nil,agent:JournalAgent? = nil,time:Date = Date(),
                inspection:InspectionRecord? = nil,appVersion:String? = nil) {
        id = UUID()
        self.time = time
        self.stage = stage
        self.result = result
        self.milliseconds = milliseconds
        self.target = target
        self.agent = agent
        self.network = network
        self.attempt = attempt
        self.state = state
        self.inspection = inspection
        self.appVersion = appVersion
    }

    public var title:String {
        switch stage {
        case "inspection":return "Тест с iPhone"
        case "nova.link":return "Nova Link · TURN и шлюз"
        case "nova.https":return "Nova Link · контроль HTTPS"
        case "rtc":return "Видеосвязь · olcRTC"
        case "ping.https":return "Пинг интернета · HTTPS через VPN"
        case "network.path":return "Сеть iPhone"
        case "network.change":return "Смена сети"
        case "dns":return "DNS сервера"
        case "tls":return "TLS агента"
        case "transport":return "Соединение с VPS"
        case "data":return "Контрольный запрос"
        case "xray":return "Контроль HTTPS через Xray"
        case "xray.dial":return "Xray · подключение к VPN-узлу"
        case "agent.window":return "VPS · входящие соединения агента"
        case "agent.session":return "Сеанс агента"
        case "agent.probe":return "Запрос к агенту"
        case "tcp.vpn":return "TCP при включённом VPN"
        case "tcp.direct":return "Прямой TCP · Nova отключена"
        case "stop":return "Проверка остановлена"
        case "tcp":return "TCP · VPN-сервер"
        case "ping":return "Пинг TCP"
        case "ping.icmp":return "Пинг ICMP"
        case "ping.proxy":return "Пинг через прокси"
        case "agent.http":return "Агент · HTTPS"
        case "agent.pair":return "Привязка агента"
        case "vpn.session":return "Подключение VPN"
        case "subscription":return "Подписка"
        default:return "Событие"
        }
    }

    public func matches(_ filter:String,connection selected:JournalNetwork? = nil) -> Bool {
        if let selected,connection != selected {return false}
        let term = filter.trimmingCharacters(in:.whitespacesAndNewlines)
        let fields:[String?] = [title,stage,result,network,target?.profile,target?.name,target?.address,target?.alias,agent?.name,agent?.id,attempt?.uuidString,inspection?.destination.address,inspection?.destination.sni]
        return term.isEmpty || (fields + [appVersion]).compactMap{$0}.contains { $0.localizedCaseInsensitiveContains(term) }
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
                object["agent_id"] = e.agent?.id
                object["agent_port"] = e.agent?.port
                object["network"] = e.network
                object["network_type"] = e.connection.rawValue
                object["attempt_id"] = e.attempt?.uuidString
                object["state"] = e.state
                object["app_version"] = e.appVersion
                guard let data = try? JSONSerialization.data(withJSONObject:object,options:.sortedKeys) else {return nil}
                return String(decoding:data,as:UTF8.self)
            }
            let duration = e.state == "started" || e.milliseconds == 0 ? nil : "\(e.milliseconds) мс"
            let attempt = e.attempt.map {"№"+String($0.uuidString.prefix(8))}
            var snapshot = e.network ?? e.connection.label
            if e.connection == .unknown && !snapshot.hasPrefix(e.connection.label) {
                snapshot = e.connection.label + " · " + snapshot
            }
            let pieces:[String?] = [ts,attempt,e.title,e.appVersion,e.target?.alias,e.agent?.label,snapshot,e.result,duration]
            return pieces.compactMap{$0}.joined(separator:" · ")
        }.joined(separator:"\n")
    }
}
