import Foundation

public struct RenewalReminder:Equatable, Sendable {
    public let key:String
    public let days:Int
    public let fire:Date
    public var id:String {"expiry.\(key).\(days)"}
    public var text:String {
        switch days {
        case 1:return "Подписка закончится через 1 день."
        case 3:return "Подписка закончится через 3 дня."
        default:return "Подписка закончится через 7 дней."
        }
    }

    public static func parse(_ raw:String?) -> Date? {
        guard let raw else {return nil}
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        return parser.date(from:raw) ?? ISO8601DateFormatter().date(from:raw)
    }

    public static func scheduled(_ dates:[String:Date],now:Date,calendar:Calendar) -> [Self] {
        dates.flatMap { key,end in
            [7,3,1].compactMap { days -> Self? in
                guard let fire = calendar.date(byAdding:.day,value:-days,to:end),fire > now else {return nil}
                return Self(key:key,days:days,fire:fire)
            }
        }.sorted { $0.fire == $1.fire ? $0.id < $1.id : $0.fire < $1.fire }
    }
}

extension Cabinet {
    public struct TicketEvents:Decodable {
        public let items:[TicketEvent]
        public let unreadCount:Int
    }
    public struct TicketEvent:Decodable,Identifiable {
        public let id,ticketId:Int
        public let notificationType:String
        public let isRead:Bool
        public var isReply:Bool {
            let kind = notificationType.lowercased()
            return kind.contains("reply") || kind.contains("answer") || kind.contains("message")
        }
    }
    public struct PushReceipt:Decodable {public let success:Bool}
    public struct TicketRead:Decodable {public let success:Bool}
}

/// Keep only numeric event identifiers, never the support correspondence.
public struct SupportInbox:Codable,Equatable {
    public private(set) var unread:[Int:[Int]] = [:]
    private var seen:Set<Int> = []
    public init() {}

    public mutating func update(_ events:[Cabinet.TicketEvent]) -> Set<Int> {
        let pending = events.filter{!$0.isRead}
        let newTickets = Set(pending.filter{!seen.contains($0.id)}.map(\.ticketId))
        unread = Dictionary(grouping:pending,by:\.ticketId).mapValues{$0.map(\.id).sorted()}
        seen = Set(pending.map(\.id))
        return newTickets
    }
    public mutating func acknowledge(_ ids:Set<Int>,ticket:Int) {
        unread[ticket]?.removeAll{ids.contains($0)}
        if unread[ticket]?.isEmpty == true {unread[ticket] = nil}
    }
}
