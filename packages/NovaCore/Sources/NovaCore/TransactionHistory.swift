import Foundation

/// A page can start in a month already displayed, or repeat the last transaction.
public struct TransactionHistory {
    public struct Month:Identifiable {
        public let id:Int
        public let title:String
        public fileprivate(set) var rows:[Row]
    }

    public struct Row:Identifiable {
        public enum Kind:Equatable {case commission,bonus,topUp,planChange,plan,refund,other}
        public let id:Int
        public let title,detail,amount:String
        public let kind:Kind
        public let kopeks:Int
        public let incomplete:Bool
    }

    public private(set) var months:[Month] = []
    public private(set) var page = 0
    public private(set) var hasMore = false
    private var transactions:[Cabinet.Transaction] = []

    public init() {}

    public mutating func receive(_ response:Cabinet.Transactions,page number:Int,timeZone:TimeZone = .current) {
        guard number == 1 || (hasMore && number == page + 1) else {return}
        if number == 1 {transactions.removeAll()}
        var indices = Dictionary(uniqueKeysWithValues:transactions.enumerated().map {($0.element.id,$0.offset)})
        for item in response.items {
            if let index = indices[item.id] {
                transactions[index] = item
            } else {
                indices[item.id] = transactions.count
                transactions.append(item)
            }
        }
        page = number
        hasMore = number < response.pages
        let formats = HistoryDates(timeZone:timeZone)
        let ordered = transactions.enumerated().map { entry in
            (index:entry.offset,item:entry.element,date:formats.parse(entry.element.createdAt))
        }.sorted { a,b in
            if a.date == b.date {return a.index < b.index}
            return (a.date ?? .distantPast) > (b.date ?? .distantPast)
        }
        var groups:[Month] = []
        for entry in ordered {
            let key = entry.date.map {formats.monthID($0)} ?? 0
            if groups.last?.id != key {
                let name = entry.date.map {formats.month.string(from:$0).capitalized} ?? "Без даты"
                groups.append(Month(id:key,title:name,rows:[]))
            }
            let day = entry.date.map {formats.day.string(from:$0)}
            groups[groups.count-1].rows.append(Row(entry.item,day:day))
        }
        months = groups
    }
}

private struct HistoryDates {
    let month,day,dateOnly:DateFormatter
    let calendar:Calendar
    private let iso = ISO8601DateFormatter()
    private let fractional = ISO8601DateFormatter()

    init(timeZone:TimeZone) {
        var local = Calendar(identifier:.gregorian)
        local.timeZone = timeZone
        calendar = local
        func formatter(_ pattern:String,_ locale:String = "ru_RU") -> DateFormatter {
            let value = DateFormatter()
            value.locale = Locale(identifier:locale)
            value.calendar = local
            value.timeZone = timeZone
            value.dateFormat = pattern
            value.isLenient = false
            return value
        }
        month = formatter("LLLL yyyy")
        day = formatter("d MMM")
        dateOnly = formatter("yyyy-MM-dd","en_US_POSIX")
        fractional.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
    }

    func parse(_ raw:String?) -> Date? {
        guard let raw else {return nil}
        if raw.count == 10 {return dateOnly.date(from:raw)}
        if let date = fractional.date(from:raw) ?? iso.date(from:raw) {return date}
        // A timestamp without an offset still supplies a calendar day.
        guard raw.count > 10, ["T"," "].contains(String(raw.dropFirst(10).prefix(1))) else {return nil}
        return dateOnly.date(from:String(raw.prefix(10)))
    }

    func monthID(_ date:Date) -> Int {
        calendar.component(.year,from:date) * 100 + calendar.component(.month,from:date)
    }
}

fileprivate extension TransactionHistory.Row {
    init(_ item:Cabinet.Transaction,day:String?) {
        id = item.id
        kopeks = item.amountKopeks
        incomplete = item.isCompleted == false
        amount = Self.money(item.amountKopeks)
        let text = item.description?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        let type = item.type?.lowercased() ?? ""
        let category = Self.category(type:type,text:text.lowercased())
        kind = category
        let (heading,context) = Self.split(text,category)
        title = heading.isEmpty ? Self.fallback(category) : heading

        var parts:[String] = []
        if !context.isEmpty {parts.append(context)}
        if let source = item.paymentMethod?.trimmingCharacters(in:.whitespacesAndNewlines), !source.isEmpty {
            let method:String
            switch source.lowercased() {
            case "telegram_stars":method = "Telegram Stars"
            case "sbp":method = "СБП"
            case "platega":method = "Platega"
            default:method = source
            }
            if !text.localizedCaseInsensitiveContains(method) && !text.localizedCaseInsensitiveContains(source) {
                parts.insert(method,at:0)
            }
        }
        if let day {parts.append(day)}
        if item.isCompleted == false {parts.append("Не завершена")}
        detail = parts.joined(separator:" · ")
    }

    static func category(type:String,text:String) -> Kind {
        if text.contains("комисси") || type.contains("commission") {return .commission}
        if text.contains("бонус") || type.contains("bonus") {return .bonus}
        if text.contains("возврат") || type.contains("refund") {return .refund}
        if text.contains("смена тарифа") || type == "tariff_change" {return .planChange}
        if text.hasPrefix("пополнение") || ["deposit","topup","top_up","balance_topup"].contains(type) {return .topUp}
        if text.contains("тариф") || type.contains("subscription") || type.contains("tariff") {return .plan}
        return .other
    }

    static func fallback(_ category:Kind) -> String {
        switch category {
        case .commission:return "Комиссия"
        case .bonus:return "Бонус"
        case .topUp:return "Пополнение"
        case .planChange:return "Смена тарифа"
        case .plan:return "Подписка"
        case .refund:return "Возврат"
        case .other:return "Операция"
        }
    }

    static func split(_ text:String,_ category:Kind) -> (String,String) {
        var separators = ["\n"," · "," — ",": "]
        switch category {
        case .topUp:separators.append(" через ")
        case .plan:separators.append(" на ")
        case .commission:separators.append(" за пополнение ")
        default:break
        }
        var best:Range<String.Index>?
        for separator in separators {
            if let range = text.range(of:separator,options:.caseInsensitive),
               range.lowerBound > text.startIndex, range.upperBound < text.endIndex,
               range.lowerBound < (best?.lowerBound ?? text.endIndex) {
                best = range
            }
        }
        guard let best else {return (text,"")}
        let name = text[..<best.lowerBound].trimmingCharacters(in:.whitespacesAndNewlines)
        var details = text[best.upperBound...].trimmingCharacters(in:.whitespacesAndNewlines)
        if text[best].lowercased() == " за пополнение " {details = "Пополнение " + details}
        return (name,details)
    }

    // Use the signed amount supplied by the cabinet, including refunds and zero-cost changes.
    static func money(_ value:Int) -> String {
        let sign = value > 0 ? "+" : (value < 0 ? "−" : "")
        let whole = (value.magnitude / 100).formatted(.number.locale(Locale(identifier:"ru_RU")))
        let cents = value.magnitude % 100
        let fraction:String
        if cents == 0 {fraction = ""}
        else if cents % 10 == 0 {fraction = ",\(cents / 10)"}
        else {fraction = cents < 10 ? ",0\(cents)" : ",\(cents)"}
        return sign + whole + fraction + "\u{00a0}₽"
    }
}
