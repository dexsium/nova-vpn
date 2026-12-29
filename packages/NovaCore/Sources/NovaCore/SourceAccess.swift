import Foundation

/// Stored only inside the encrypted library. Never derived from the phone's hardware or signing identity.
public struct SourceAccess: Codable {
    private struct Grant: Codable {
        let id:UUID
        var enabled:Bool
    }
    private var grants:[String:Grant] = [:]
    public init() {}

    public static func origin(_ url:URL) -> String? {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, url.fragment == nil,
              let host = url.host?.lowercased(), !host.isEmpty, !host.contains("%"),
              (1...65535).contains(url.port ?? 443) else {return nil}
        let domain = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        let port = url.port ?? 443
        return "https://" + domain + (port == 443 ? "" : ":\(port)")
    }

    public var allowedOrigins:[String] {
        grants.filter { $0.value.enabled }.keys.sorted()
    }
    public func allowed(_ url:URL) -> Bool {
        guard let origin = Self.origin(url) else {return false}
        return grants[origin]?.enabled == true
    }
    public func matchesDevice(_ hwid:String, for source:URL?) -> Bool {
        guard let source, let origin = Self.origin(source), let id = UUID(uuidString:hwid) else {return false}
        return grants[origin]?.id == id
    }
    public func disabled(_ url:URL) -> Bool {
        guard let origin = Self.origin(url) else {return false}
        return grants[origin]?.enabled == false
    }

    /// The caller must persist a newly allocated ID before making the first request.
    /// A stored refusal survives both automatic and manual refreshes.
    public mutating func prepareForDownload(_ url:URL) throws -> Bool {
        guard let origin = Self.origin(url) else {throw ImportError.invalid}
        guard grants[origin] == nil else {return false}
        authorize(url)
        return true
    }

    public func needsRegistration(_ url:URL, record:Subscription) -> Bool {
        !allowed(url) || record.source != url || record.sentHWID != true
    }

    public mutating func authorize(_ url:URL) {
        guard let origin = Self.origin(url) else {return}
        grants[origin] = Grant(id:grants[origin]?.id ?? UUID(),enabled:true)
    }
    public mutating func revoke(_ origin:String) {
        // Keep the random value disabled so that re-enabling does not consume another device slot.
        grants[origin]?.enabled = false
    }

    static func jsonURL(_ url:URL) -> URL? {
        guard var parts = URLComponents(url:url,resolvingAgainstBaseURL:false),
              parts.scheme == "https",parts.host != nil,parts.user == nil,parts.password == nil,
              parts.query == nil,parts.fragment == nil,
              parts.path.range(of:"^/(?:sub/)?[A-Za-z0-9_-]{8,128}/?$",options:.regularExpression) != nil else {return nil}
        parts.path = parts.path.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
        parts.path = "/" + parts.path + "/json"
        return parts.url
    }

    func request(for url:URL, previous:Subscription?, xrayCompatibility:Bool = false) throws -> URLRequest {
        guard let origin = Self.origin(url) else {throw ImportError.invalid}
        // Reject anonymous downloads before any HTTP request, including legacy disabled grants.
        guard let grant = grants[origin], grant.enabled else {throw ImportError.deviceRequired}
        var request = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:20)
        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String
        let client = version.map { "NovaVPN/\($0)" } ?? "NovaVPN"
        // The provider selects the representation by User-Agent. Identify Nova
        // on both requests and only advertise the format we can actually load.
        let platform = xrayCompatibility ? "(iOS; compatible with INCY Xray JSON)" : "(iOS)"
        request.setValue("\(client) \(platform)",forHTTPHeaderField:"User-Agent")
        if xrayCompatibility {request.setValue("*/*",forHTTPHeaderField:"Accept")}
        request.setValue(grant.id.uuidString,forHTTPHeaderField:"x-hwid")
        request.setValue("iOS",forHTTPHeaderField:"x-device-os")
        request.setValue("iPhone",forHTTPHeaderField:"x-device-model")
        #if os(iOS)
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let systemVersion = [os.majorVersion, os.minorVersion, os.patchVersion].map { String($0) }.joined(separator:".")
        request.setValue(systemVersion,forHTTPHeaderField:"x-ver-os")
        #endif
        // Legacy JSON previews discarded the original stream and credentials.
        // Never reuse a validator for another representation of the same URL.
        if let previous,previous.source == url,previous.snapshot.serviceError == nil,
           (previous.xrayCompatibility ?? false) == xrayCompatibility,
           !previous.revoked, previous.sentHWID == true,
           !previous.snapshot.nodes.contains(where:{$0.restriction == "Только просмотр конфигурации"}) {
            request.setValue(previous.etag,forHTTPHeaderField:"If-None-Match")
            request.setValue(previous.modified,forHTTPHeaderField:"If-Modified-Since")
        }
        return request
    }
}

extension Snapshot {
    /// Some Remnawave deployments send HTTP 200 and a service message as a single endpoint.
    public var serviceError:ImportError? {
        guard nodes.count == 1,let node = nodes.first else {return nil}
        let label = node.name.lowercased()
            .split(whereSeparator: { $0.isWhitespace || $0 == "+" })
            .joined(separator:" ")
        // This provider notice alone does not establish that a device ID is missing.
        if label.contains("приложение не поддерживается") {return .appNotSupported}
        if label.contains("app not supported") {return .deviceRequired}
        if label.contains("device limit reached") || label.contains("max devices exceeded") ||
           label.contains("device limit exceeded") || label.contains("too many devices") {return .deviceLimit}
        return nil
    }
}
