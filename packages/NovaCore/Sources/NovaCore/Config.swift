import Foundation

extension Snapshot {
    public func configuration(for node: Endpoint, useProfileRules:Bool = true) throws -> Data {
        if let serviceError { throw serviceError }
        guard node.restriction == nil, let secret = credentials[node.id], !secret.isEmpty else { throw ImportError.unsupported }
        if node.isXrayJSON {return try XrayProfile.render(secret,node:node,useRules:useProfileRules)}
        if node.isRTC {return try RTCService.configuration(node,key:secret)}
        if node.isNovaLink {return try NovaLink.configuration(node,secret:secret)}
        typealias Map = [String:Any]
        let options = node.options
        var peer:Map = ["address":node.host,"port":node.port]
        let kind = node.kind == "ss" ? "shadowsocks" : (node.kind == "hysteria2" ? "hysteria" : node.kind)
        let settings:Map
        switch kind {
        case "hysteria":
            guard node.kind == "hysteria2",node.transport == "hysteria",node.security == "tls" else {throw ImportError.unsupported}
            peer["version"] = 2
            settings = peer
        case "vless","vmess":
            var user:Map = ["id":secret]
            if kind == "vless" {
                user["encryption"] = try SubscriptionParser.checkedEncryption(options["encryption"] ?? "none",
                    network:node.transport, security:node.security)
                user["flow"] = options["flow"]
            } else {
                guard Int(options["aid"] ?? "0") == 0 else { throw ImportError.unsupported }
                user["security"] = options["scy"] ?? "auto"
            }
            peer["users"] = [user]
            settings = ["vnext":[peer]]
        case "shadowsocks","trojan":
            peer["password"] = secret
            if kind == "shadowsocks" {
                guard let method = options["method"], !["none","plain"].contains(method.lowercased()) else { throw ImportError.unsupported }
                peer["method"] = method
            } else if node.security == "none" { throw ImportError.unsupported }
            settings = ["servers":[peer]]
        default: throw ImportError.unsupported
        }
        var stream:Map = ["network":node.transport,"security":node.security]
        var tls:Map = ["serverName":options["sni"] ?? node.host]
        tls["fingerprint"] = options["fp"]
        switch node.security {
        case "tls":
            tls["alpn"] = options["alpn"]?.components(separatedBy:",")
            stream["tlsSettings"] = tls
        case "reality":
            guard let key = options["pbk"], !key.isEmpty, options["sni"] != nil else { throw ImportError.invalid }
            tls["publicKey"] = key
            tls["shortId"] = options["sid"] ?? ""
            tls["spiderX"] = options["spx"]
            tls["fingerprint"] = options["fp"] ?? "chrome"
            stream["realitySettings"] = tls
        case "none": break
        default: throw ImportError.unsupported
        }
        let path = options["path"] ?? "/"
        let host = options["host"] ?? options["sni"] ?? node.host
        switch node.transport {
        case "hysteria":
            guard kind == "hysteria" else {throw ImportError.unsupported}
            stream["hysteriaSettings"] = ["version":2,"auth":secret] as Map
        case "ws": stream["wsSettings"] = ["path":path,"host":host]
        case "grpc": stream["grpcSettings"] = ["serviceName":options["serviceName"] ?? options["path"] ?? ""]
        case "httpupgrade": stream["httpupgradeSettings"] = ["path":path,"host":host]
        case "xhttp":
            var xhttp:Map = ["path":path,"host":host,"mode":options["mode"] ?? "auto"]
            if let raw = options["extra"] {
                xhttp["extra"] = try SubscriptionParser.checkedXHTTP(raw, mode:options["mode"] ?? "auto",
                    encryption:kind == "vless" ? (options["encryption"] ?? "none") : "none", security:node.security)
            }
            stream["xhttpSettings"] = xhttp
        case "tcp","raw": break
        default: throw ImportError.unsupported
        }
        var outbound:Map = ["tag":node.outboundTag,"protocol":kind,"settings":settings,"streamSettings":stream]
        if node.usesMux { outbound["mux"] = ["enabled":true] }
        return try JSONSerialization.data(withJSONObject:["log":["loglevel":"none"],"outbounds":[outbound]] as Map)
    }
}

extension Endpoint {
    public var outboundTag:String { "nova-" + id.uuidString }
    public var usesMux:Bool { options["mux"] == "1" }
}

public final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

public struct Subscription: Codable, Identifiable {
    public var id = UUID()
    public var title: String
    public var source: URL?
    public var snapshot: Snapshot
    public var etag, modified, usage: String?
    public var revoked = false
    public var renamed: Bool?
    // Remember the negotiated format per subscription, never per provider.
    var xrayCompatibility: Bool?
    /// Missing in existing libraries. Nova's active whitelist always takes priority.
    public var xrayRulesEnabled: Bool?
    public var hasXrayRules: Bool { snapshot.nodes.contains { $0.options["xrayRules"] == "1" } }

    public func tunnelConfiguration(for node: Endpoint) throws -> Data {
        try snapshot.configuration(for:node,useProfileRules:xrayRulesEnabled ?? true)
    }
    public internal(set) var sentHWID: Bool?
    public internal(set) var hwidLimitActive: Bool?
    public private(set) var deviceLimitReached: Bool?

    public mutating func markDeviceLimitReached() {
        revoked = true
        deviceLimitReached = true
    }

    var deletedServers:[Data]?

    @discardableResult
    static func validate(_ response:HTTPURLResponse) throws -> Bool? {
        func enabled(_ field:String) -> Bool {
            let value = response.value(forHTTPHeaderField:field)?.trimmingCharacters(in:.whitespaces).lowercased()
            return value == "true" || value == "1"
        }
        if (300...399).contains(response.statusCode),response.statusCode != 304 { throw ImportError.redirect }
        // Remnawave can set the legacy limit flag together with not-supported on the first request.
        if enabled("x-hwid-max-devices-reached") { throw ImportError.deviceLimit }
        if enabled("x-hwid-not-supported") { throw ImportError.deviceRequired }
        if enabled("x-hwid-limit") { throw ImportError.deviceLimit }
        return response.value(forHTTPHeaderField:"x-hwid-active") == nil ? nil : enabled("x-hwid-active")
    }

    private static func download(_ request:URLRequest) async throws -> (Data,HTTPURLResponse) {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 35
        let session = URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        let (bytes,response) = try await session.bytes(for:request,delegate:NoRedirect())
        guard let http = response as? HTTPURLResponse else {throw ImportError.invalid}
        guard http.statusCode == 200 else {return (Data(),http)}
        try validate(http)
        guard response.expectedContentLength <= SubscriptionParser.limit else {throw ImportError.limit}
        var data = Data()
        for try await byte in bytes {
            guard data.count < SubscriptionParser.limit else {throw ImportError.limit}
            data.append(byte)
        }
        return (data,http)
    }

    public static func load(_ input:String, previous:Subscription? = nil, access:SourceAccess = SourceAccess()) async throws -> Subscription {
        try await load(input,previous:previous,access:access,fetch:download)
    }

    static func load(_ input:String, previous:Subscription?, access:SourceAccess,
                     fetch:(URLRequest) async throws -> (Data,HTTPURLResponse)) async throws -> Subscription {
        let text = input.trimmingCharacters(in:.whitespacesAndNewlines)
        var record = previous ?? Subscription(title:"Подписка",snapshot:Snapshot())
        let parsed: Snapshot
        var titleHeader:String?
        if text.lowercased().hasPrefix("https://") {
            guard let url = URL(string:text), url.host != nil, url.user == nil, url.password == nil, url.fragment == nil else { throw ImportError.invalid }
            var compatible = previous?.source == url && previous?.xrayCompatibility == true
            var alternate = SourceAccess.jsonURL(url)
            while true {
                try Task.checkCancellation()
                let explicit = alternate != nil
                let requestURL = alternate ?? url
                alternate = nil
                let req = try access.request(for:requestURL,previous:explicit ? nil : previous,xrayCompatibility:compatible)
                let body:Data
                let http:HTTPURLResponse
                do { (body,http) = try await fetch(req) }
                catch {
                    if error is CancellationError {throw error}
                    if explicit {continue}
                    throw error
                }
                if explicit {
                    guard http.statusCode == 200,
                          let object = try? JSONSerialization.jsonObject(with:body),
                          object is [String:Any] || object is [Any],
                          let preview = try? SubscriptionParser.parse(body,previous:previous?.snapshot),
                          preview.serviceError == nil,!preview.nodes.isEmpty else {continue}
                }
                try Task.checkCancellation()
                let limitActive = try validate(http)
                switch http.statusCode {
                case 200: break
                case 304 where req.value(forHTTPHeaderField:"If-None-Match") != nil || req.value(forHTTPHeaderField:"If-Modified-Since") != nil:
                    if let limitActive {record.hwidLimitActive = limitActive}
                    if let info = http.value(forHTTPHeaderField:"subscription-userinfo") {record.usage = info}
                    return record
                case 300...399: throw ImportError.redirect
                case 401,403: throw ImportError.denied
                case 410: throw ImportError.expired
                default: throw ImportError.http(http.statusCode)
                }
                let candidate = try SubscriptionParser.parse(body,previous:previous?.snapshot)
                // Retry only the explicit format notice in a successful response.
                // Never retry authorization, device limits or malformed content.
                if !compatible,case .appNotSupported? = candidate.serviceError {
                    compatible = true
                    continue
                }
                parsed = candidate
                record.xrayCompatibility = compatible
                record.hwidLimitActive = limitActive
                record.source = url
                record.sentHWID = req.value(forHTTPHeaderField:"x-hwid") != nil
                record.etag = explicit ? nil : http.value(forHTTPHeaderField:"ETag")
                record.modified = explicit ? nil : http.value(forHTTPHeaderField:"Last-Modified")
                record.usage = http.value(forHTTPHeaderField:"subscription-userinfo")
                titleHeader = SubscriptionParser.title(http.value(forHTTPHeaderField:"profile-title"))
                break
            }
        } else {
            parsed = try SubscriptionParser.parse(Data(text.utf8),previous:previous?.snapshot)
        }
        if let serviceError = parsed.serviceError { throw serviceError }
        if record.renamed != true {
            record.title = titleHeader ?? parsed.profileTitle ?? previous?.title ?? record.source?.host ?? parsed.nodes.first?.name ?? "Подписка"
        }
        record.replaceServers(with:parsed)
        record.revoked = false
        record.deviceLimitReached = nil
        return record
    }
}
