extension Cabinet {
    public struct PaymentRecord: Decodable {
        public let id: Int
        public let method, status: String
        public let identifier: String?
        public let amountKopeks: Int
        public let userId: Int?
        public let isPaid, isTest: Bool?
    }

    public struct PendingPayments: Decodable {
        public let items: [PaymentRecord]
    }

    public struct PaymentReference {
        public enum State: Equatable { case pending, paid, expired, cancelled, failed, refunded, test }
        public let owner: Int
        public let method: String
        public let kopeks: Int
        private let identifier: String
        private let numericID: Int?

        public init?(payment: Payment, owner: Int, method: String, requested: Int) {
            guard owner > 0, requested > 0, !method.isEmpty,
                  method.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 95 || $0 == 45 }),
                  let value = payment.paymentId, !value.isEmpty, value.count <= 256,
                  !["pending", "none", "null", "0"].contains(value.lowercased()) else { return nil }
            let amount = payment.amountKopeks ?? requested
            guard amount > 0, amount == requested || method == "telegram_stars" else { return nil }
            self.owner = owner
            self.method = method
            kopeks = amount
            identifier = value
            numericID = Int(value).flatMap { $0 > 0 && String($0) == value ? $0 : nil }
        }

        public var directID: Int? { numericID }
        public var latestPath: String { "balance/pending-payments/\(method)/latest" }
        public func path(_ id: Int) -> String { "balance/pending-payments/\(method)/\(id)" }

        // Some providers return a transaction reference instead of the local
        // row ID. Neither a balance change nor the newest row proves payment.
        public func matches(_ row: PaymentRecord) -> Bool {
            guard row.id > 0, row.method == method, row.amountKopeks == kopeks,
                  row.userId == nil || row.userId == owner else { return false }
            if let numericID { return row.id == numericID }
            return row.identifier == identifier
        }

        public func state(_ row: PaymentRecord, expectedID: Int) -> State? {
            guard matches(row), row.id == expectedID else { return nil }
            let status = row.status.lowercased()
            if row.isTest == true || status == "test_paid" { return .test }
            switch status {
            case "expired": return .expired
            case "cancel", "canceled", "cancelled": return .cancelled
            case "refund_paid", "refunded", "chargeback": return .refunded
            case "fail", "failed", "error", "declined", "decline", "system_fail": return .failed
            default: break
            }
            if row.isPaid == true { return .paid }
            if row.isPaid == nil && ["succeeded","success","paid","paid_over","overpaid","completed","confirmed"].contains(status) {
                return .paid
            }
            return .pending
        }
    }
}
