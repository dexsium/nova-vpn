import Foundation

// UI identifiers only. No importable profile, account, or credentials.
extension Subscription {
    static func telegram(title: String) -> Subscription {
        let node = Endpoint(name: title, host: "Telegram", kind: "telegram",
                            transport: "XHTTP", security: "tls", port: 443, options: [:],
                            authRef: Endpoint.telegramID, restriction: nil)
        var record = Subscription(title: "Бесплатный доступ", snapshot: Snapshot(nodes: [node]))
        record.id = UUID(uuidString: "1171E065-5424-4B4E-A13B-2C5F688F3338")!
        return record
    }
}

public extension Endpoint {
    fileprivate static let telegramID = UUID(uuidString: "DADDB6AC-BC99-47D2-A25A-F0041DA112A4")!
    var isTelegram: Bool { id == Self.telegramID && kind == "telegram" }
}

public enum TelegramQuota {
    public static let limit: UInt64 = 50_000_000

    public static func remaining(_ used: UInt64) -> String {
        let bytes = limit - min(used, limit)
        if bytes == 0 { return "0 МБ" }
        if bytes < 10_000 { return "< 0,01 МБ" }
        let mb = Double(bytes / 10_000) / 100
        return mb.formatted(.number.locale(Locale(identifier: "ru_RU")).precision(.fractionLength(0...2))) + " МБ"
    }
}
