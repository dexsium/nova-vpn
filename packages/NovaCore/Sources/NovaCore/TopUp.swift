import Foundation

extension Cabinet.PaymentMethod {
    public var usesStars:Bool {id == "telegram_stars"}

    private static func marksSBP(id:String,name:String) -> Bool {
        let title = name.lowercased()
        let tokens = (id + " " + name).lowercased().split { !$0.isLetter && !$0.isNumber }
        return tokens.contains("сбп") || tokens.contains("sbp") || title.contains("система быстрых платежей")
    }

    public var isSBP:Bool { !usesStars && Self.marksSBP(id:id,name:name) }

    public var defaultOptionID:String {
        guard isSBP else {return ""}
        return paymentOptions.first {
            !$0.id.isEmpty && Self.marksSBP(id:$0.id,name:$0.name)
        }?.id ?? ""
    }

    public var displayTitle:String {
        if usesStars {return "Telegram Stars"}
        if isSBP && ["сбп","sbp","система быстрых платежей"].contains(name.lowercased()) {return "СБП"}
        return name
    }

    public var paymentOptions:[Cabinet.Option] {
        usesStars ? [] : (options ?? [])
    }

    // The existing checkout accepts whole rubles and sends integer kopeks.
    public var minimumRubles:Int {
        let minimum = max(100,minAmountKopeks)
        return minimum / 100 + (minimum % 100 == 0 ? 0 : 1)
    }
    public var maximumRubles:Int {min(20_000_000,maxAmountKopeks / 100)}
    public var canTopUp:Bool {isAvailable && minimumRubles <= maximumRubles}

    public func kopeks(for amount:String) -> Int? {
        let digits = amount.filter {$0 != " " && $0 != "\u{00A0}" && $0 != "\u{202F}"}
        guard canTopUp, !digits.isEmpty, digits.utf8.allSatisfy({ (48...57).contains($0) }),
              let rubles = Int(digits), rubles >= minimumRubles, rubles <= maximumRubles else {return nil}
        return rubles * 100
    }

    public func acceptsReceiptEmail(_ raw:String) -> Bool {
        let address = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if usesStars || address.isEmpty {return true}
        let parts = address.split(separator:"@",omittingEmptySubsequences:false)
        return parts.count == 2 && !parts[0].isEmpty && !parts[1].isEmpty &&
            address.rangeOfCharacter(from:.whitespacesAndNewlines) == nil
    }
}

extension Cabinet {
    /// Capture the exact values shown for confirmation before starting the request.
    public struct TopUpRequest:Identifiable {
        public let id = UUID()
        public let kopeks:Int
        public let path:String
        public let optionName:String?
        private let methodID,optionID,receiptEmail:String?

        public init?(method:PaymentMethod,amount:String,option:String,email:String) {
            guard let sum = method.kopeks(for:amount), method.acceptsReceiptEmail(email) else {return nil}
            let choices = method.paymentOptions
            let selected = choices.first {!$0.id.isEmpty && $0.id == option}
            guard choices.isEmpty || selected != nil else {return nil}
            kopeks = sum
            path = method.usesStars ? "balance/stars-invoice" : "balance/topup"
            methodID = method.usesStars ? nil : method.id
            optionID = selected?.id
            optionName = selected?.name
            let trimmed = email.trimmingCharacters(in:.whitespacesAndNewlines)
            receiptEmail = method.usesStars || trimmed.isEmpty ? nil : trimmed
        }

        public var body:[String:Any] {
            var fields:[String:Any] = ["amount_kopeks":kopeks]
            if let methodID {fields["payment_method"] = methodID}
            if let optionID {fields["payment_option"] = optionID}
            if let receiptEmail {fields["customer_email"] = receiptEmail}
            return fields
        }
    }
}
