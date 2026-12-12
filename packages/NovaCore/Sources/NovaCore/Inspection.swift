import Foundation
import Darwin

public enum TestMode:String,Codable,CaseIterable {
    case tls, https, sample, http, tcp, ping, dns
    public var title:String {
        switch self {
        case .tls:return "TLS и SNI"
        case .https:return "HTTPS"
        case .sample:return "Загрузка по HTTPS"
        case .http:return "HTTP"
        case .tcp:return "TCP-порт"
        case .ping:return "Пинг ICMP"
        case .dns:return "DNS"
        }
    }
    public var secure:Bool { self == .tls || self == .https || self == .sample }
    public var usesPort:Bool { self != .dns && self != .ping }
}

public struct TestDestination:Codable,Equatable {
    public let mode:TestMode
    public let host:String
    public let port:Int
    public let sni:String

    public enum Issue:String,Error {
        case address = "Введите IP или домен без схемы, пути и пароля."
        case domain = "Для DNS введите доменное имя."
        case port = "Порт должен быть от 1 до 65535."
        case name = "Укажите домен для SNI без https:// и порта."
    }
    public static func isIP(_ value:String) -> Bool {
        guard !value.utf8.contains(0) else {return false}
        var v4 = in_addr(), v6 = in6_addr()
        return inet_pton(AF_INET,value,&v4) == 1 || inet_pton(AF_INET6,value,&v6) == 1
    }
    private static func clean(_ text:String) -> String {
        var s = text.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        if s.hasSuffix(".") {s.removeLast()}
        return s
    }
    private static func dns(_ s:String) -> Bool {
        guard s.utf8.count <= 253, s.utf8.contains(where:{(97...122).contains($0)}) else {return false}
        return s.components(separatedBy:".").allSatisfy {part in
            (1...63).contains(part.utf8.count) && !part.hasPrefix("-") && !part.hasSuffix("-") &&
            part.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
        }
    }
    public init(mode:TestMode,address:String,port:String,sni:String) throws {
        self.mode = mode
        var h = Self.clean(address)
        let name = Self.clean(sni)
        if h.isEmpty && mode.secure {h = name}
        if h.hasPrefix("["), h.hasSuffix("]"), h.contains(":") {h = String(h.dropFirst().dropLast())}
        guard Self.isIP(h) || Self.dns(h) else {throw Issue.address}
        if mode == .dns && Self.isIP(h) {throw Issue.domain}
        let p = mode.usesPort ? port.trimmingCharacters(in:.whitespacesAndNewlines) : "443"
        guard let n = Int(p),(1...65535).contains(n),p.utf8.allSatisfy({(48...57).contains($0)}) else {throw Issue.port}
        let resolved = name.isEmpty ? h : name
        if mode.secure && (!Self.dns(resolved) || Self.isIP(resolved)) {throw Issue.name}
        self.sni = mode.secure ? resolved : ""
        self.host = h
        self.port = n
    }
    public var address:String {
        guard mode.usesPort else {return host}
        return (host.contains(":") ? "[" + host + "]" : host) + ":" + String(port)
    }
}

public struct Measurement:Codable {
    public let Stage, Code, Version:String
    public let Total, Before, After, Status, Bytes:Int
    public let Addresses:[String]?
    public let DNS, Ping, TCP, TLS, HTTP, Transfer:Int?
    public let Matches:Bool?
    public var outcome:String {
        switch Code {
        case "ok":return "ok"
        case "timeout":return "timeout"
        case "cancelled":return "cancelled"
        default:return "failed"
        }
    }
    public var rate:String? {
        guard Code == "ok",let ms = Transfer,ms > 0,Bytes >= 16384 else {return nil}
        return String(format:"%.2f Мбит/с",Double(Bytes)*8/Double(ms)/1000)
    }
    public var verdict:String {
        if Code == "ok" {
            if Status > 0 {return "Получен HTTP \(Status)"}
            switch Stage {
            case "dns":return "Адрес получен"
            case "ping":return "Получен ответ ICMP"
            case "tcp":return "TCP-соединение установлено"
            default:return "TLS установлен, сертификат проверен"
            }
        }
        let stage = TestMode(rawValue:Stage)?.title ?? "Проверка"
        let reason:String
        switch Code {
        case "timeout":reason = "время ожидания истекло"
        case "notFound":reason = "имя не найдено"
        case "refused":reason = "соединение отклонено"
        case "reset":reason = "соединение сброшено"
        case "unreachable":reason = "нет маршрута"
        case "denied":reason = "нет разрешения"
        case "eof":reason = "соединение закрыто досрочно"
        case "notTLS":reason = "ответ не распознан как TLS"
        case "expired":reason = "срок сертификата истёк"
        case "early":reason = "срок сертификата ещё не начался"
        case "mismatch":reason = "сертификат не соответствует SNI"
        case "untrusted":reason = "цепочка сертификатов не прошла проверку"
        case "icmpUnavailable":reason = "ICMP недоступен на устройстве"
        case "cancelled":reason = "отменено"
        case "invalid":reason = "недопустимый адрес или параметры"
        case "noSample":reason = "нет данных для замера"
        default:reason = "этап не завершён"
        }
        return stage + " · " + reason
    }
    public var times:[(String,Int)] {
        let values:[(String,Int?)] = [("DNS",DNS),("ICMP",Ping),("TCP",TCP),("TLS",TLS),("HTTP",HTTP),("Загрузка с запросом",Transfer)]
        return values.compactMap { name,time in time.map { (name,$0) } }
    }
}

// Full targets stay in the encrypted library. Only summary enters the report.
public struct InspectionRecord:Codable {
    public let destination:TestDestination
    public let measurement:Measurement
    public let vpn:Bool
    public let via:String?
    public init(destination:TestDestination,measurement:Measurement,vpn:Bool,via:String?) {
        self.destination = destination
        self.measurement = measurement
        self.vpn = vpn
        self.via = via
    }
    public func comparable(to other:InspectionRecord) -> Bool {
        destination == other.destination && vpn == other.vpn && (!vpn || (via != nil && via == other.via))
    }
    public var summary:String {
        let r = measurement
        var parts = [destination.mode.title,r.verdict]
        if destination.mode.usesPort {parts.append("порт \(destination.port)")}
        if !r.Version.isEmpty {parts.append(r.Version)}
        if let match = r.Matches {parts.append(match ? "Имя совпало" : "Имя не совпало")}
        if r.Status > 0 && r.Code != "ok" {parts.append("HTTP \(r.Status)")}
        parts += r.times.map { "\($0.0) \($0.1) мс" }
        if r.Bytes > 0 {parts.append("\(r.Bytes) Б")}
        if let rate = r.rate {parts.append(rate)}
        return parts.joined(separator:" · ")
    }
}
