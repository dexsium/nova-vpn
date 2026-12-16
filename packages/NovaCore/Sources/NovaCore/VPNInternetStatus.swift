import Foundation

/// Wire states returned by the extension for a tagged dashboard poll.
/// A legacy passive reply bit can never represent a successful check.
public enum VPNInternetStatus: UInt64, Sendable {
    case checking = 0, unconfirmed = 1, partial = 2, verified = 3

    public static let maxSampleAge: TimeInterval = 4

    public init(stats: [UInt64], age: TimeInterval) {
        guard stats.count == 3, (0...Self.maxSampleAge).contains(age),
              let value = Self(rawValue: stats[2]) else {
            self = .unconfirmed
            return
        }
        self = value
    }

    public var title: String {
        switch self {
        case .checking: return "проверяем интернет…"
        case .unconfirmed: return "интернет не подтверждён"
        case .partial: return "ответил 1 из 2 сайтов"
        case .verified: return "связь подтверждена (2 из 2)"
        }
    }
}
