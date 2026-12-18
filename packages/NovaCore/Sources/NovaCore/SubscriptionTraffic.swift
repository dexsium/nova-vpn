import Foundation

/// Remnawave reports byte counts in Subscription-Userinfo and GiB in the cabinet.
public struct SubscriptionTraffic {
    public let usedGB: Double?
    public let limitGB: Double?
    public let expiry: Date?

    public init(header: String?, membership: Cabinet.Membership? = nil) {
        var numbers: [String:UInt64] = [:]
        for field in (header ?? "").split(separator: ";") {
            let pair = field.split(separator: "=", maxSplits: 1)
            guard pair.count == 2, let value = UInt64(pair[1].trimmingCharacters(in: .whitespacesAndNewlines)) else {continue}
            numbers[pair[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] = value
        }
        let gb = 1_073_741_824.0
        if let up = numbers["upload"], let down = numbers["download"], up <= UInt64.max - down {
            usedGB = Double(up + down) / gb
        } else {
            usedGB = (membership?.trafficUsedGb).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        }
        limitGB = numbers["total"].map { Double($0) / gb }
            ?? (membership?.trafficLimitGb).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        if let t = numbers["expire"], t > 0, t < 253402300800 {
            expiry = Date(timeIntervalSince1970:Double(t))
        } else {
            expiry = nil
        }
    }

    public var fraction: Double? {
        guard let usedGB, let limitGB, limitGB > 0 else {return nil}
        return min(1, max(0, usedGB / limitGB))
    }

    private func number(_ gb: Double) -> String {
        if gb > 0 && gb < 0.01 {return "< 0,01"}
        return gb.formatted(.number.locale(Locale(identifier:"ru_RU")).precision(.fractionLength(0...2)))
    }

    public var usedCaption: String? { usedGB.map { number($0) + " ГБ" } }

    public var caption: String? {
        if let limitGB, limitGB == 0 {
            return usedGB.map { number($0) + " ГБ · без лимита" } ?? "Без лимита"
        }
        if let usedGB, let limitGB {return "\(number(usedGB)) из \(number(limitGB)) ГБ"}
        if let usedGB {return number(usedGB) + " ГБ"}
        if let limitGB {return "Лимит " + number(limitGB) + " ГБ"}
        return nil
    }
}
