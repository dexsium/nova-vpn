import Foundation

extension Cabinet {
    public struct PendingLogin: Codable {
        public let token: String
        public let deadline: Date

        public init(_ ticket: Challenge, now: Date = Date()) throws {
            guard ticket.link != nil else { throw LoginError.invalid }
            token = ticket.token
            // The bot retains a linked ticket for another 120 seconds.
            deadline = now.addingTimeInterval(Double(min(ticket.expiresIn, 300) + 120))
        }

        public func isValid(at date: Date = Date()) -> Bool {
            !token.isEmpty && date < deadline
        }
    }

    /// HTTP 202 can also mean the bot has asked the user to register.
    /// Keep polling the current ticket, but let the user replace it explicitly.
    public enum LoginStage {
        case idle
        case opening
        case pending(PendingLogin)

        public var canStart: Bool {
            if case .opening = self { return false }
            return true
        }
        public var inProgress: Bool {
            if case .idle = self { return false }
            return true
        }
        public var ticket: PendingLogin? {
            guard case .pending(let ticket) = self else { return nil }
            return ticket
        }
    }

    public enum LoginError: Error { case invalid }

    public struct LoginSuccess: Decodable {
        public let tokens: Tokens
        public let profile: User?
        private enum CodingKeys: String, CodingKey { case user }

        public init(from decoder: Decoder) throws {
            tokens = try Tokens(from: decoder)
            guard !tokens.accessToken.isEmpty, !tokens.refreshToken.isEmpty, tokens.expiresIn > 0 else {
                throw LoginError.invalid
            }
            // An optional profile field changing format must not discard a consumed login.
            let container = try decoder.container(keyedBy: CodingKeys.self)
            profile = try? container.decode(User.self, forKey: .user)
        }
    }

    public enum LoginReply {
        case pending, expired, throttled, retry, rejected(Int), success(LoginSuccess)

        public static func parse(status: Int, data: Data) throws -> Self {
            switch status {
            case 202: return .pending
            case 200: return .success(try Cabinet.decode(LoginSuccess.self, data))
            case 410: return .expired
            case 429: return .throttled
            case 408, 500...599: return .retry
            default: return .rejected(status)
            }
        }
    }
}
