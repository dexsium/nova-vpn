import Foundation

extension Cabinet {
    public struct PromoResponse:Decodable {
        public let success:Bool
        public let error,message,bonusDescription:String?
        public let eligibleSubscriptions:[Membership]?
    }

    public struct Invitee:Decodable,Identifiable {
        public let id:Int
        public let firstName,username,createdAt:String?
        public let hasPaid:Bool?

        public var handle:String? {
            guard let raw = username else {return nil}
            let name = raw.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"@")))
            return name.isEmpty ? nil : "@" + name
        }
        public var displayName:String {
            if let name = firstName?.trimmingCharacters(in:.whitespacesAndNewlines), !name.isEmpty {return name}
            return handle ?? "Пользователь №\(id)"
        }
        public var paymentStatus:String {
            guard let hasPaid else {return "Статус неизвестен"}
            return hasPaid ? "Оплачено" : "Ожидает оплаты"
        }
    }

    public struct ReferralPage:Decodable {
        public let items:[Invitee]
        public let total,page,pages:Int
    }

    public struct ReferralList {
        public private(set) var items:[Invitee] = []
        public private(set) var total:Int?
        public private(set) var page = 0
        public private(set) var hasMore = false
        public init() {}

        public mutating func receive(_ result:ReferralPage) {
            guard result.page == 1 || (hasMore && result.page == page + 1) else {return}
            if result.page == 1 {items.removeAll()}
            var positions = Dictionary(uniqueKeysWithValues:items.enumerated().map {($0.element.id,$0.offset)})
            for person in result.items {
                if let index = positions[person.id] {
                    items[index] = person
                } else {
                    positions[person.id] = items.count
                    items.append(person)
                }
            }
            total = result.total
            page = result.page
            hasMore = result.page < result.pages
        }
    }

    public struct ReferralTerms:Decodable {
        public let isEnabled:Bool?
        public let scheme,levelsMode,recurringCommissionTiers,refereeBonusDescription:String?
        public let levelDescriptions:[String]?
        public let personalPercent,commissionPercent,firstPaymentCommissionPercent:Int?
        public let minimumTopupKopeks,firstTopupBonusKopeks,inviterBonusKopeks,maxCommissionPayments:Int?
        public let tierCurrentLevel,tierNextLevel,tierNextRemaining:Int?

        public var usesLevels:Bool {scheme == "levels"}
        public func rate(summary:Referral?) -> Int? {
            guard isEnabled != false else {return nil}
            // Level rewards can be fixed amounts or days. Legacy rates do not apply.
            if usesLevels {return personalPercent}
            return summary?.commissionPercent ?? commissionPercent
        }
        public struct Tier:Equatable {
            public let minimum:Int
            public let percent:Int
        }
        public var recurringTiers:[Tier] {
            guard !usesLevels, let recurringCommissionTiers else {return []}
            return recurringCommissionTiers.split(separator:",").compactMap { part -> Tier? in
                let fields = part.split(separator:":",omittingEmptySubsequences:false)
                guard fields.count == 2,
                      let minimum = Int(fields[0].trimmingCharacters(in:.whitespaces)),minimum >= 0,
                      let rate = Int(fields[1].trimmingCharacters(in:.whitespaces)),rate >= 0 else {return nil}
                return Tier(minimum:minimum,percent:rate)
            }.sorted {$0.minimum < $1.minimum}
        }
    }
}
