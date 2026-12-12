import Foundation

public enum RTCService:String,CaseIterable {
    case dion, mtslink, ktalk, jitsi
    public var name:String {
        switch self {
        case .dion:return "DION"
        case .mtslink:return "МТС Линк"
        case .ktalk:return "Контур Толк"
        case .jitsi:return "Jitsi"
        }
    }
    public var channel:String { self == .dion || self == .mtslink ? "vp8channel" : "datachannel" }

    private func normalize(_ input:String) throws -> (String,String) {
        var room = input
        if room.hasSuffix("/") {room.removeLast()}
        if self == .dion && !room.contains("/") {room = "https://dion.vc/event/" + room}
        if self == .jitsi && !room.contains("://") {room = "https://" + room}
        guard room.utf8.count <= 512,
              let url = URLComponents(string:room),url.scheme == "https",
              let host = url.host?.lowercased(),host.contains("."),!TestDestination.isIP(host),
              url.user == nil,url.password == nil,url.port == nil,url.query == nil,url.fragment == nil,
              room == "https://" + host + url.path,
              (try? TestDestination(mode:.dns,address:host,port:"",sni:""))?.host == host
        else {throw ImportError.invalid}
        let pattern:String
        switch self {
        case .dion:
            guard host == "dion.vc" else {throw ImportError.invalid}
            pattern = "^/event/[a-zA-Z0-9_-]{1,160}$"
        case .mtslink:
            guard host == "my.mts-link.ru" else {throw ImportError.invalid}
            pattern = "^/j/[0-9]{1,20}/[0-9]{1,20}(/session/[0-9]{1,20})?$"
        case .ktalk:
            guard host.hasSuffix(".ktalk.ru"),host.components(separatedBy:".").count == 3 else {throw ImportError.invalid}
            pattern = "^/[a-zA-Z0-9_-]{3,64}$"
        case .jitsi:pattern = "^/[a-zA-Z0-9_-]{1,160}$"
        }
        guard url.path.range(of:pattern,options:.regularExpression) != nil else {throw ImportError.invalid}
        return (host,room)
    }

    public func profile(room:String,key:String) throws -> String {
        let (_,normalized) = try normalize(room.trimmingCharacters(in:.whitespacesAndNewlines))
        let secret = key.trimmingCharacters(in:.whitespacesAndNewlines)
        guard Self.valid(secret) else {throw ImportError.invalid}
        return "olcrtc://\(rawValue)?\(channel)@\(normalized)#\(secret)"
    }

    private static func valid(_ key:String) -> Bool {
        key.utf8.count == 64 && key.utf8.allSatisfy {(48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)}
    }

    static func parse(_ line:String) throws -> (Endpoint,String) {
        guard line.hasPrefix("olcrtc://"),line.utf8.count <= 4096 else {throw ImportError.invalid}
        func pair(_ text:String,_ separator:Character) throws -> (String,String) {
            guard let index = text.firstIndex(of:separator) else {throw ImportError.invalid}
            return (String(text[..<index]),String(text[text.index(after:index)...]))
        }
        let (provider,body) = try pair(String(line.dropFirst(9)),"?")
        guard let service = RTCService(rawValue:provider) else {throw ImportError.unsupported}
        let (transport,address) = try pair(body,"@")
        let (raw,tail) = try pair(address,"#")
        let (key,label) = tail.contains("$") ? try pair(tail,"$") : (tail,"")
        guard valid(key) else {throw ImportError.invalid}
        let (host,room) = try service.normalize(raw)
        var options = ["room":room,"provider":provider]
        if transport != service.channel {
            let prefix = service.channel + "<"
            guard service.channel == "vp8channel",transport.hasPrefix(prefix),transport.hasSuffix(">") else {throw ImportError.unsupported}
            for setting in transport.dropFirst(prefix.count).dropLast().split(separator:"&",omittingEmptySubsequences:false) {
                let (name,value) = try pair(String(setting),"=")
                guard ["vp8-fps","vp8-batch"].contains(name),options[name] == nil,let n = Int(value),
                      (1...(name == "vp8-fps" ? 60 : 128)).contains(n) else {throw ImportError.unsupported}
                options[name] = String(n)
            }
        }
        let title = SubscriptionParser.title(label).flatMap { $0.contains(key) ? nil : $0 }
        let name = title.map { service.name + " · " + $0 } ?? service.name
        let node = Endpoint(name:name,host:host,kind:"olcrtc",transport:service.channel,security:"OLC2",
                            port:443,options:options,authRef:UUID(),restriction:nil)
        return (node,key)
    }

    static func configuration(_ node:Endpoint,key:String) throws -> Data {
        guard let service = RTCService(rawValue:node.options["provider"] ?? ""),service.channel == node.transport,
              let room = node.options["room"],valid(key),try service.normalize(room).0 == node.host else {throw ImportError.invalid}
        let config:[String:Any] = ["Provider":service.rawValue,"Room":room,"Key":key,"Tag":node.outboundTag,
                                   "FPS":Int(node.options["vp8-fps"] ?? "") ?? 0,"Batch":Int(node.options["vp8-batch"] ?? "") ?? 0]
        return try JSONSerialization.data(withJSONObject:["RTC":config])
    }
}

public extension Endpoint {
    var isRTC:Bool {kind == "olcrtc"}
    var supportsTCPProbe:Bool {!isRTC && kind != "hysteria2"}
}
