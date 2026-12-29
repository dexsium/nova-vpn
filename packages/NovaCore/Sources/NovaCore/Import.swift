import Foundation
import Yams

public enum ImportError: LocalizedError {
    case invalid, limit, html, denied, expired, redirect, http(Int), unsupported, appNotSupported, deviceRequired, deviceLimit
    public var errorDescription: String? {
        switch self {
        case .invalid: return "Список пуст или повреждён."
        case .limit: return "Превышен лимит размера, вложенности или числа узлов."
        case .html: return "Получена веб-страница. Проверьте ссылку и правила выдачи подписки."
        case .denied: return "Доступ запрещён."
        case .expired: return "Подписка отозвана или истекла."
        case .redirect: return "Перенаправление остановлено. Проверьте новый адрес."
        case .http(let code): return "Ошибка HTTP \(code)"
        case .unsupported: return "Формат или параметры не поддерживаются."
        case .appNotSupported:
            let notice = SubscriptionAddFailure.providerNotice
            return [notice.reason,notice.suggestion].compactMap { $0 }.joined(separator:" ")
        case .deviceRequired: return "Провайдер требует ID установки (HWID). Для получения серверов обновите подписку по исходной HTTPS-ссылке."
        case .deviceLimit: return "Достигнут лимит устройств подписки. Управление устройствами доступно у провайдера."
        }
    }
}

public struct Endpoint: Codable, Identifiable, Hashable {
    public let name, host, kind, transport, security: String
    public let port: Int
    public let options: [String:String]
    public let authRef: UUID
    public let restriction: String?
    public var id: UUID { authRef }
    public var address: String { if isRTC {return host};return (host.contains(":") ? "[\(host)]" : host) + ":\(port)" }
}
public struct Snapshot: Codable {
    public var nodes: [Endpoint] = []
    public var credentials: [UUID:String] = [:]
    public var skipped = 0
    public var profileTitle:String?
}
public enum SubscriptionParser {
    static func title(_ field:String?) -> String? {
        guard var value = field?.trimmingCharacters(in:.whitespacesAndNewlines) else { return nil }
        if value.lowercased().hasPrefix("base64:") {
            guard let decoded = try? decode(String(value.dropFirst(7))) else { return nil }
            value = decoded
        } else { value = value.removingPercentEncoding ?? value }
        value = value.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty,!value.contains("://") else { return nil }
        return String(value.prefix(160))
    }
    typealias Map = [String:Any]
    public static let limit = 5 * 1024 * 1024
    static func decode(_ s: String) throws -> String {
        var b = s.components(separatedBy: .whitespacesAndNewlines).joined()
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        b += String(repeating: "=", count: (4 - b.count % 4) % 4)
        guard let d = Data(base64Encoded: b), let text = String(data:d, encoding:.utf8) else { throw ImportError.invalid }
        return text
    }
    static func checkDepth(_ s: String) throws {
        var depth = 0, quoted = false, escaped = false
        for c in s.utf8 {
            if escaped { escaped = false; continue }
            if quoted && c == 92 { escaped = true; continue }
            if c == 34 { quoted.toggle() }
            if !quoted {
                if c == 91 || c == 123 { depth += 1 }
                if c == 93 || c == 125 { depth -= 1 }
                if depth > 32 || depth < 0 { throw ImportError.limit }
            }
        }
    }
    public static func parse(_ data: Data) throws -> Snapshot {
        try parse(data, previous: nil)
    }

    static func parse(_ data: Data, previous: Snapshot?) throws -> Snapshot {
        guard data.count <= limit else { throw ImportError.limit }
        guard let raw = String(data:data, encoding:.utf8) else { throw ImportError.invalid }
        var result = Snapshot()
        let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:"\u{feff}"))
        var s = raw.trimmingCharacters(in: trim)
        if !s.contains("://") && !s.hasPrefix("{") && !s.hasPrefix("[") && !s.contains("proxies:") && !s.hasPrefix("<") {
            s = try decode(s).trimmingCharacters(in:trim)
        }
        if s.hasPrefix("<") { throw ImportError.html }
        var count = 0
        var skippedNovaLink = false
        func add(_ m: Map, complex: Bool = false) throws {
            count += 1
            guard count <= 2000 else { throw ImportError.limit }
            func str(_ key:String) -> String { (m[key] as? String) ?? (m[key] as? NSNumber)?.stringValue ?? "" }
            let kind = str("type").lowercased()
            guard kind != "novalink" else {
                skippedNovaLink = true
                result.skipped += 1
                return
            }
            let host = str("server").trimmingCharacters(in:CharacterSet(charactersIn:"[]"))
            guard !kind.isEmpty, !host.isEmpty, host.count <= 255,
                  host.rangeOfCharacter(from: .whitespacesAndNewlines.union(.init(charactersIn:"/@?#"))) == nil,
                  let port = Int(str("port")), (1...65535).contains(port) else { result.skipped += 1; return }
            let id = UUID()
            let auth = ["uuid","password","id"].map(str).first(where:{ !$0.isEmpty }) ?? ""
            let tls = m["tls"] as? Map
            let tr = m["transport"] as? Map
            var opts = [String:String]()
            for key in ["sni","alpn","fp","pbk","sid","flow","path","host","serviceName","method","encryption","udp","scy","aid","spx","mode","extra"] {
                if !str(key).isEmpty { opts[key] = str(key) }
            }
            if let serverName = tls?["server_name"] as? String { opts["sni"] = serverName }
            if let path = tr?["path"] as? String { opts["path"] = path }
            let net = tr?["type"] as? String ?? (str("network").isEmpty ? "tcp" : str("network"))
            let secure = str("security").isEmpty ? ((tls?["enabled"] as? Bool == true || ["1","true","tls"].contains(str("tls"))) ? "tls" : "none") : str("security")
            var reason: String?
            if m["blocked"] != nil { reason = "Неизвестные параметры профиля" }
            if ["vless", "vmess", "trojan"].contains(kind), m["mux"] != nil {
                switch str("mux").lowercased() {
                case "true", "1":
                    if str("flow").isEmpty { opts["mux"] = "1" }
                    else { reason = "Mux несовместим с заданным flow" }
                case "false", "0": break
                default: reason = "Неизвестные параметры Mux"
                }
            }
            if kind == "vless" && reason == nil {
                do {
                    let encryption = try checkedEncryption(opts["encryption"] ?? "none",network:net,security:secure)
                    if net == "xhttp", let extra = opts["extra"] {
                        _ = try checkedXHTTP(extra,mode:opts["mode"] ?? "auto",encryption:encryption,security:secure)
                    }
                } catch {
                    reason = "Неподдерживаемые параметры VLESS или XHTTP"
                }
            }
            if complex { reason = "Только просмотр конфигурации" }
            if !["vless","vmess","trojan","ss","shadowsocks","hysteria2"].contains(kind) { reason = "Протокол не поддержан" }
            else if auth.isEmpty || (["vmess","vless"].contains(kind) && UUID(uuidString:auth) == nil) { reason = "Проверьте учётные данные" }
            if !(kind == "hysteria2" ? net == "hysteria" : ["tcp","raw","ws","grpc","httpupgrade","xhttp"].contains(net)) { reason = "Неизвестный транспорт" }
            if ["1","true"].contains(str("allowInsecure")) || tls?["insecure"] as? Bool == true { reason = "Проверка TLS отключена в профиле" }
            if kind == "hysteria2",reason == nil,str("obfs").lowercased() == "salamander" {
                var tls:Map = ["serverName":opts["sni"] ?? host]
                if let alpn = opts["alpn"] {tls["alpn"] = alpn.components(separatedBy:",")}
                let stream:Map = ["network":"hysteria","security":"tls","tlsSettings":tls,
                                  "hysteriaSettings":["version":2,"auth":auth] as Map,
                                  "finalmask":["udp":[["type":"salamander","settings":["password":str("obfs-password")]] as Map]] as Map]
                let outbound:Map = ["protocol":"hysteria","tag":"proxy","settings":["version":2,"address":host,"port":port] as Map,"streamSettings":stream]
                let (node,profile) = try XrayProfile.parse(["remarks":str("name")],outputs:[outbound])
                result.credentials[node.id] = profile;result.nodes.append(node);return
            }
            result.credentials[id] = auth
            result.nodes.append(Endpoint(name:str("name").isEmpty ? host : str("name"), host:host, kind:kind,
                transport:net, security:secure, port:port, options:opts, authRef:id, restriction:reason))
        }
        if s.hasPrefix("{") || s.hasPrefix("[") {
            try checkDepth(s)
            let json = try JSONSerialization.jsonObject(with: Data(s.utf8))
            let configs = json as? [Any] ?? [json]
            guard configs.count <= 2000 else {throw ImportError.limit}
            var xrayFailure:ImportError?
            for config in configs {
                guard let item = config as? Map else {result.skipped += 1;continue}
                let outputs = item["outbounds"] as? [Map] ?? [item]
                if outputs.contains(where:{$0["protocol"] != nil}) {
                    do {
                        count += 1
                        guard count <= 2000 else {throw ImportError.limit}
                        let (node,profile) = try XrayProfile.parse(item,outputs:outputs)
                        result.nodes.append(node)
                        result.credentials[node.id] = profile
                    } catch ImportError.limit {throw ImportError.limit}
                    catch {
                        xrayFailure = (error as? ImportError) ?? .invalid
                        result.skipped += 1
                    }
                    continue
                }
                for out in outputs {
                    if out["server"] != nil {
                        var node = out
                        node["name"] = out["tag"] ?? out["name"] ?? item["remarks"]
                        node["port"] = out["server_port"] ?? out["port"]
                        try add(node, complex:true)
                    }
                }
            }
            if result.nodes.isEmpty, let xrayFailure {throw xrayFailure}
        } else if s.contains("proxies:") && !s.lowercased().hasPrefix("vless://") {
            guard !s.contains("!"), !s.contains("&"), !s.contains("*"), !s.contains("<<:") else { throw ImportError.unsupported }
            try checkDepth(s)
            var levels = [Int]()
            for line in s.split(whereSeparator:\.isNewline) {
                let indent = line.prefix(while:{$0 == " "}).count
                while let last = levels.last, last >= indent { levels.removeLast() }
                levels.append(indent)
                guard levels.count <= 32 else { throw ImportError.limit }
            }
            guard let root = try Yams.load(yaml:s) as? Map, let nodes = root["proxies"] as? [Map] else { throw ImportError.invalid }
            for node in nodes { try add(node, complex:true) }
        } else {
            // A refresh may keep an existing Nova Link entry once for each
            // saved copy. Never create a new endpoint from a pairing link.
            var savedLinks: [String: [Endpoint]] = [:]
            if let previous {
                for node in previous.nodes.reversed() where node.isNovaLink {
                    if let secret = previous.credentials[node.id] {
                        savedLinks[secret, default: []].append(node)
                    }
                }
            }
            for rawLine in s.split(whereSeparator:\.isNewline) {
                let line = String(rawLine).trimmingCharacters(in:trim)
                if line.hasPrefix("#") {
                    let parts = line.dropFirst().split(separator:":",maxSplits:1)
                    if parts.count == 2, parts[0].trimmingCharacters(in:.whitespaces).lowercased() == "profile-title" {
                        result.profileTitle = title(String(parts[1]))
                    }
                    continue
                }
                do {
                    if line.prefix(NovaLink.prefix.count).lowercased() == NovaLink.prefix {
                        if let node = savedLinks[line]?.popLast() {
                            result.nodes.append(node)
                            result.credentials[node.id] = line
                        } else {
                            skippedNovaLink = true
                            result.skipped += 1
                        }
                    } else if line.hasPrefix("olcrtc://") {
                        let (node,key) = try RTCService.parse(line)
                        result.nodes.append(node)
                        result.credentials[node.id] = key
                    } else {try add(uri(line))}
                }
                catch ImportError.limit { throw ImportError.limit }
                catch { result.skipped += 1 }
                guard result.nodes.count + result.skipped <= 2000 else { throw ImportError.limit }
            }
        }
        if result.nodes.isEmpty && skippedNovaLink { throw ImportError.unsupported }
        guard !result.nodes.isEmpty else { throw ImportError.invalid }
        return result
    }
    static func uri(_ text: String) throws -> Map {
        let parts = text.split(separator:"#",maxSplits:1,omittingEmptySubsequences:false)
        let fragment = parts.count == 2 ? title(String(parts[1])) : nil
        var link = String(parts[0])
        if link.hasPrefix("vmess://") {
            let payload = try decode(String(link.dropFirst(8)))
            try checkDepth(payload)
            guard var m = try JSONSerialization.jsonObject(with:Data(payload.utf8)) as? Map else { throw ImportError.invalid }
            m["server"] = m["add"]; m["name"] = fragment ?? title(m["ps"] as? String); m["network"] = m["net"]; m["type"] = "vmess"
            return m
        }
        if link.hasPrefix("ss://") && !link.contains("@") {
            link = "ss://" + (try decode(String(link.dropFirst(5))))
        }
        guard let c = URLComponents(string:link), let kind = c.scheme, let host = c.host,
              let user = c.user else { throw ImportError.invalid }
        let hy2 = kind == "hy2" || kind == "hysteria2"
        guard let port = c.port ?? (hy2 ? 443 : nil) else {throw ImportError.invalid}
        var m = Map()
        for item in c.queryItems ?? [] {
            guard m[item.name] == nil else { throw ImportError.invalid }
            m[item.name] = item.value ?? ""
        }
        if hy2 {
            let keys:Set<String> = ["sni","insecure","alpn","obfs","obfs-password"]
            if !Set(m.keys).isSubset(of:keys) || !(c.path.isEmpty || c.path == "/") {m["blocked"] = true}
            let obfs = (m["obfs"] as? String ?? "").lowercased()
            if !["","none","salamander"].contains(obfs) || (obfs == "salamander" && (m["obfs-password"] as? String ?? "").isEmpty) {m["blocked"] = true}
            if !["0","false"].contains((m["insecure"] as? String ?? "0").lowercased()) {m["allowInsecure"] = "1"}
            m["password"] = user + (c.password.map {":" + $0} ?? "")
            m["type"] = "hysteria2"
            m["network"] = "hysteria"
            m["server"] = host
            m["port"] = port
            m["security"] = "tls"
            m["name"] = fragment ?? host
            m["uuid"] = nil
            m["id"] = nil
            return m
        }
        // Some VLESS/TCP links carry unused XHTTP settings. Never execute arbitrary JSON
        // or silently discard settings for the active transport.
        if kind == "vless", (m["type"] as? String) == "tcp", (m["security"] as? String) == "reality",
           let extra = m["extra"] as? String, extra.utf8.count <= 16384 {
            try checkDepth(extra)
            let inert:Set<String> = ["path","xmux","seqKey","sessionKey","xPaddingKey","seqPlacement","xPaddingHeader",
                                     "xPaddingMethod","sessionPlacement","uplinkHTTPMethod","xPaddingObfsMode","xPaddingPlacement"]
            if let fields = (try? JSONSerialization.jsonObject(with:Data(extra.utf8))) as? Map,
               fields["xmux"] is Map, Set(fields.keys).isSubset(of:inert) {
                m.removeValue(forKey:"extra")
            }
        }
        var allowed = Set(["type","security","sni","alpn","fp","pbk","sid","flow","path","host","serviceName","encryption","spx","mode","allowInsecure","headerType"])
        if kind == "vless" || kind == "trojan" { allowed.insert("mux") }
        if kind == "vless",m["type"] as? String == "xhttp",let raw = m["extra"] as? String,
           (try? xhttpExtra(raw)) != nil {allowed.insert("extra")}
        if !Set(m.keys).isSubset(of:allowed) || (m["headerType"] as? String ?? "none") != "none" { m["blocked"] = true }
        m["network"] = m["type"] ?? "tcp"; m["type"] = kind; m["server"] = host; m["port"] = port
        m["name"] = fragment ?? host
        m["uuid"] = nil; m["id"] = nil
        if kind == "ss" {
            let pair = try c.password.map { user + ":" + $0 } ?? decode(user)
            let parts = pair.split(separator:":",maxSplits:1)
            guard parts.count == 2 else { throw ImportError.invalid }
            m["method"] = String(parts[0]); m["password"] = String(parts[1])
        } else { m["password"] = user }
        return m
    }
}
