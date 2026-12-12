import Foundation

extension Snapshot {
    public func configuration(for node: Endpoint) throws -> Data {
        guard node.restriction == nil, let secret = credentials[node.id], !secret.isEmpty else { throw ImportError.unsupported }
        typealias Map = [String:Any]
        let options = node.options
        var peer:Map = ["address":node.host,"port":node.port]
        let kind = node.kind == "ss" ? "shadowsocks" : node.kind
        let settings:Map
        switch kind {
        case "vless","vmess":
            var user:Map = ["id":secret]
            if kind == "vless" {
                guard options["encryption"] ?? "none" == "none" else { throw ImportError.unsupported }
                user["encryption"] = "none"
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
        case "ws": stream["wsSettings"] = ["path":path,"host":host]
        case "grpc": stream["grpcSettings"] = ["serviceName":options["serviceName"] ?? options["path"] ?? ""]
        case "httpupgrade": stream["httpupgradeSettings"] = ["path":path,"host":host]
        case "xhttp": stream["xhttpSettings"] = ["path":path,"host":host,"mode":options["mode"] ?? "auto"]
        case "tcp","raw": break
        default: throw ImportError.unsupported
        }
        let outbound:Map = ["protocol":kind,"settings":settings,"streamSettings":stream]
        return try JSONSerialization.data(withJSONObject:["log":["loglevel":"none"],"outbounds":[outbound]] as Map)
    }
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

    public static func load(_ input:String, previous:Subscription? = nil) async throws -> Subscription {
        let text = input.trimmingCharacters(in:.whitespacesAndNewlines)
        var record = previous ?? Subscription(title:"Подписка",snapshot:Snapshot())
        let body: Data
        var titleHeader:String?
        if text.lowercased().hasPrefix("https://") {
            guard let url = URL(string:text), url.host != nil, url.user == nil, url.password == nil, url.fragment == nil else { throw ImportError.invalid }
            var req = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:20)
            req.setValue("NovaVPN/1.0.0 (iOS)",forHTTPHeaderField:"User-Agent")
            req.setValue(record.etag,forHTTPHeaderField:"If-None-Match")
            req.setValue(record.modified,forHTTPHeaderField:"If-Modified-Since")
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForResource = 35
            let session = URLSession(configuration:config)
            defer { session.invalidateAndCancel() }
            let (bytes,response) = try await session.bytes(for:req,delegate:NoRedirect())
            guard let http = response as? HTTPURLResponse else { throw ImportError.invalid }
            func enabled(_ field:String) -> Bool { http.value(forHTTPHeaderField:field)?.lowercased() == "true" }
            if enabled("x-hwid-max-devices-reached") || enabled("x-hwid-limit") { throw ImportError.deviceLimit }
            if enabled("x-hwid-not-supported") { throw ImportError.deviceRequired }
            switch http.statusCode {
            case 200: break
            case 304 where previous != nil: return record
            case 300...399: throw ImportError.redirect
            case 401,403: throw ImportError.denied
            case 410: throw ImportError.expired
            default: throw ImportError.http(http.statusCode)
            }
            guard response.expectedContentLength <= SubscriptionParser.limit else { throw ImportError.limit }
            var data = Data()
            for try await byte in bytes {
                guard data.count < SubscriptionParser.limit else { throw ImportError.limit }
                data.append(byte)
            }
            body = data
            record.source = url
            record.etag = http.value(forHTTPHeaderField:"ETag")
            record.modified = http.value(forHTTPHeaderField:"Last-Modified")
            record.usage = http.value(forHTTPHeaderField:"subscription-userinfo")
            titleHeader = SubscriptionParser.title(http.value(forHTTPHeaderField:"profile-title"))
        } else { body = Data(text.utf8) }
        let parsed = try SubscriptionParser.parse(body)
        if record.renamed != true {
            record.title = titleHeader ?? parsed.profileTitle ?? previous?.title ?? record.source?.host ?? parsed.nodes.first?.name ?? "Подписка"
        }
        record.snapshot = parsed
        record.revoked = false
        return record
    }
}
