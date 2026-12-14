import Foundation

/// User-facing Cabinet endpoints only. No panel or bot credentials belong in the app.
public enum Cabinet {
    public static let home = URL(string: "https://app.velorasub.ru")!
    public static func decode<T:Decodable>(_ type:T.Type, _ data:Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from:data)
    }
    public static func secureURL(_ value:String?) -> URL? {
        guard let value, let url = URL(string:value), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        return url
    }
    public struct Challenge:Decodable {
        public let token,botUsername:String
        public let expiresIn:Int
        public var link:URL? {
            guard botUsername.range(of:"^[A-Za-z0-9_]{3,48}$",options:.regularExpression) != nil,
                  token.range(of:"^[A-Za-z0-9_-]{6,56}$",options:.regularExpression) != nil,
                  expiresIn > 0 else {return nil}
            return URL(string:"https://t.me/\(botUsername)?start=webauth_\(token)")
        }
    }
    public struct Tokens:Codable {
        public let accessToken,refreshToken:String
        public let expiresIn:Int
    }
    public struct User:Decodable,Identifiable {
        public let id:Int
        public let telegramId:Int64?
        public let username,firstName,lastName:String?
        public let balanceKopeks:Int
        public var name:String {
            let full = [firstName,lastName].compactMap{$0}.joined(separator:" ").trimmingCharacters(in:.whitespaces)
            return full.isEmpty ? (username ?? "Пользователь Telegram") : full
        }
    }
    public struct Membership:Decodable,Identifiable {
        public let id:Int
        public let tariffId,deviceLimit,daysLeft:Int?
        public let tariffName,status,endDate,subscriptionUrl:String?
        public let isActive,isExpired,isLimited,isDailyPaused,hideSubscriptionLink,isTrial:Bool?
        public let trafficLimitGb,trafficUsedGb:Double?
        public var active:Bool {
            guard isExpired != true, isLimited != true, isDailyPaused != true else {return false}
            return isActive ?? (status?.lowercased() == "active" || status?.lowercased() == "trial")
        }
        public var allowsLink:Bool { active && hideSubscriptionLink != true }
        public var link:URL? { resolvedLink(nil) }
        public func resolvedLink(_ connection:Connection?) -> URL? {
            guard allowsLink, connection?.hideLink != true else {return nil}
            let url = connection == nil ? Cabinet.secureURL(subscriptionUrl) : connection?.link
            guard let url, SourceAccess.origin(url) != nil else {return nil}
            return url
        }
        public func libraryKey(userID:Int) -> String { "\(userID)/\(id)" }
        public var title:String { tariffName ?? (isTrial == true ? "Пробный период" : "Подписка №\(id)") }
    }
    public struct Memberships:Decodable {
        public let subscriptions:[Membership]
        public let multi:Bool
        enum CodingKeys:String,CodingKey {case subscriptions,subscription,hasSubscription,multiTariffEnabled}
        public init(from decoder:Decoder) throws {
            let c = try decoder.container(keyedBy:CodingKeys.self)
            multi = try c.decodeIfPresent(Bool.self,forKey:.multiTariffEnabled) ?? false
            if let items = try c.decodeIfPresent([Membership].self,forKey:.subscriptions) {
                subscriptions = items
            } else if let item = try c.decodeIfPresent(Membership.self,forKey:.subscription) {
                subscriptions = [item]
            } else if try c.decodeIfPresent(Bool.self,forKey:.hasSubscription) == false {
                subscriptions = []
            } else {
                throw DecodingError.dataCorruptedError(forKey:.subscription,in:c,debugDescription:"Unexpected membership response")
            }
        }
    }
    public struct Connection:Decodable {
        public let subscriptionUrl:String?
        public let hideLink:Bool?
        public var link:URL? {hideLink == true ? nil : Cabinet.secureURL(subscriptionUrl)}
    }
    public struct Devices:Decodable {
        public let devices:[Device]
        public let total,deviceLimit:Int?

        public var count:Int {max(devices.count,total ?? 0)}

        /// Keep the confirmed change visible even if the following refresh fails.
        public func afterRemoval(of id:String) -> Devices {
            guard let index = devices.firstIndex(where:{$0.id == id}) else {return self}
            var remaining = devices
            remaining.remove(at:index)
            return Devices(devices:remaining,total:count - 1,deviceLimit:deviceLimit)
        }
    }
    public struct Device:Decodable,Identifiable {
        public let hwid:String
        public let platform,deviceModel,localName,createdAt:String?
        public var id:String {hwid}
        public var displayName:String {
            for field in [localName,deviceModel] {
                if let value = field?.trimmingCharacters(in:.whitespacesAndNewlines), !value.isEmpty {
                    return value
                }
            }
            return "Устройство"
        }
        public var platformName:String? {
            guard let name = platform?.trimmingCharacters(in:.whitespacesAndNewlines), !name.isEmpty else {return nil}
            switch name.lowercased() {
            case "android":return "Android"
            case "windows","win32","win64":return "Windows"
            case "ios":return "iOS"
            case "ipados":return "iPadOS"
            case "macos","mac os","osx":return "macOS"
            case "linux":return "Linux"
            default:return name
            }
        }
        public var escapedID:String? {
            guard !hwid.isEmpty, hwid != ".", hwid != "..", !hwid.contains("/"), !hwid.contains("\\") else {return nil}
            return hwid.addingPercentEncoding(withAllowedCharacters:.alphanumerics)
        }
    }
    public struct Transaction:Decodable,Identifiable {
        public let id:Int
        public let type,description,paymentMethod,createdAt:String?
        public let amountKopeks:Int
        public let isCompleted:Bool?
    }
    public struct Transactions:Decodable {
        public let items:[Transaction]
        public let pages:Int
    }
    public struct Option:Decodable,Identifiable,Hashable {
        public let id,name:String
        enum CodingKeys:String,CodingKey {case id,name}
        public init(from decoder:Decoder) throws {
            let c = try decoder.container(keyedBy:CodingKeys.self)
            if let text = try? c.decode(String.self,forKey:.id) { id = text }
            else { id = String(try c.decode(Int.self,forKey:.id)) }
            name = try c.decodeIfPresent(String.self,forKey:.name) ?? id
        }
    }
    public struct PaymentMethod:Decodable,Identifiable,Hashable {
        public let id,name:String
        public let minAmountKopeks,maxAmountKopeks:Int
        public let isAvailable:Bool
        public let options:[Option]?
    }
    public struct Payment:Decodable {
        public let paymentUrl,invoiceUrl,qrPayload,paymentId:String?
        public let amountKopeks:Int?
        private enum CodingKeys:String,CodingKey {case paymentUrl,invoiceUrl,qrPayload,paymentId,amountKopeks}
        public init(from decoder:Decoder) throws {
            let c = try decoder.container(keyedBy:CodingKeys.self)
            paymentUrl = try c.decodeIfPresent(String.self,forKey:.paymentUrl)
            invoiceUrl = try c.decodeIfPresent(String.self,forKey:.invoiceUrl)
            qrPayload = try c.decodeIfPresent(String.self,forKey:.qrPayload)
            amountKopeks = try c.decodeIfPresent(Int.self,forKey:.amountKopeks)
            if let value = try? c.decode(Int.self,forKey:.paymentId) {paymentId = String(value)}
            else {paymentId = try c.decodeIfPresent(String.self,forKey:.paymentId)}
        }
        public var link:URL? { Cabinet.secureURL(invoiceUrl) ?? Cabinet.secureURL(paymentUrl) ?? Cabinet.secureURL(qrPayload) }
    }
    public struct Offers:Decodable {
        public let tariffs:[Plan]?
        public let salesMode:String?
    }
    public struct Plan:Decodable,Identifiable {
        public let id:Int
        public let name:String
        public let trafficLimitLabel:String?
        public let isAvailable,isDaily,isPurchased:Bool?
        public let deviceLimit,dailyPriceKopeks:Int?
        public let periods:[Period]
    }
    public struct Period:Decodable,Identifiable {
        public let days,priceKopeks:Int
        public var id:Int {days}
    }
    public struct Renewal:Decodable,Identifiable {
        public let periodDays,priceKopeks:Int
        public var id:Int {periodDays}
    }
    public struct Quote:Decodable {
        public let nextDailyChargeKopeks:Int?
        public let totalKopeks,upgradeCostKopeks,balanceKopeks,remainingDays:Int?
        public let canSwitch,recurrentCheckoutPending:Bool?
        public let quoteId:String?
        public var price:Int? {totalKopeks ?? upgradeCostKopeks}
    }
    public struct Result:Decodable {
        public let amountPaidKopeks:Int?
        public let success:Bool?
        public let message,bonusDescription:String?
    }
    public struct Referral:Decodable {
        public let referralLink,botReferralLink,referralCode:String?
        public let totalReferrals,activeReferrals,totalEarningsKopeks,totalEarningsDays,commissionPercent:Int?
    }
    public struct Tickets:Decodable {
        public let items:[Ticket]
        public let pages:Int
    }
    public struct Ticket:Decodable,Identifiable {
        public let id:Int
        public let title,status:String
        public let createdAt,updatedAt,closedAt:String?
        public let isReplyBlocked:Bool?
        public let messages:[Reply]?
    }
    public struct Reply:Decodable,Identifiable {
        public let id:Int
        public let messageText,createdAt:String?
        public let isFromAdmin:Bool
        public let hasMedia:Bool?
        public let mediaType,mediaFileId,mediaCaption,mediaToken:String?
        public let mediaItems:[TicketMedia]?
    }
}
