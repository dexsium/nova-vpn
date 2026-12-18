import Foundation

public struct PingSettings: Codable, Equatable, Sendable {
    public enum Method: String, Codable, CaseIterable, Sendable {
        case get = "GET", head = "HEAD", tcp = "TCP", icmp = "ICMP"

        public var isProxy: Bool { self == .get || self == .head }
        public var title: String { isProxy ? "Через прокси (\(rawValue))" : rawValue }
    }
    public enum Mode: String, Codable, CaseIterable, Sendable {
        case standard = "Default", double = "Double", keepalive = "Keepalive"
    }
    public enum Display: String, Codable, Sendable { case time, icon }

    public static let defaultURL = "https://www.gstatic.com/generate_204"
    public var method = Method.get
    public var mode = Mode.standard
    public var disableMux = true
    public var timeout = 5
    public var url = PingSettings.defaultURL
    public var display = Display.time

    public init() {}

    public static func validatedURL(_ input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= 2048, text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              !text.contains("\\"), let parts = URLComponents(string: text),
              ["https", "http"].contains(parts.scheme?.lowercased() ?? ""),
              parts.host?.isEmpty == false, parts.user == nil, parts.password == nil, parts.fragment == nil,
              (1...65535).contains(parts.port ?? 443),
              let address = parts.url?.absoluteString, address.utf8.count <= 2048 else { return nil }
        return address
    }

    public func sameMeasurement(as other: Self) -> Bool {
        method == other.method && (!method.isProxy ||
            (mode == other.mode && disableMux == other.disableMux && timeout == other.timeout && url == other.url))
    }
}
