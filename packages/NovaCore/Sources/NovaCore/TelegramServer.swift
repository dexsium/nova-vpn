import Foundation
import CryptoKit

/// Public connection data only. A record cannot introduce arbitrary VPN
/// rules, credentials, DNS servers, links, or other types of subscription.
public struct TelegramServer: Equatable, Sendable {
    public let revision: Int64
    public let title = "Доступ к Telegram"
    private let schema: Int
    public let services: [String]
    public let endpoint: String
    public let limit: UInt64

    public var subscription: Subscription { .telegram(title: title) }
    public var node: Endpoint { subscription.snapshot.nodes[0] }

    private struct Document: Decodable {
        let v2: Envelope?
        let v3: Envelope?
        private enum CodingKeys: String, CodingKey { case v2, v3 }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            v3 = fields.contains(.v3) ? try fields.decode(Envelope.self, forKey: .v3) : nil
            v2 = fields.contains(.v2) ? try fields.decode(Envelope.self, forKey: .v2) : nil
        }
    }
    private struct Envelope: Decodable {
        let payload, signature: Data
    }
    private struct Record: Decodable {
        let service, title, endpoint, timezone: String
        let revision: Int64
        let limit: UInt64
        let services: [String]?
    }

    private static func validHostname(_ host: Substring) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        return host.utf8.count <= 253 && labels.count >= 2 && labels.allSatisfy { part in
            (1...63).contains(part.utf8.count) && part.first != "-" && part.last != "-" &&
            part.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 }
        }
    }

    public static func verified(_ data: Data, publicKey: Data, previous: Self? = nil) throws -> Self {
        guard (1...4096).contains(data.count) else { throw ImportError.invalid }
        // The root envelope keeps installed v1 clients working. Never fall
        // back to that envelope if the new signature fails verification.
        let document = try JSONDecoder().decode(Document.self, from: data)
        let schema = document.v3 != nil ? 3 : document.v2 != nil ? 2 : 1
        let envelope = try document.v3 ?? document.v2 ?? JSONDecoder().decode(Envelope.self, from: data)
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: publicKey)
        guard key.isValidSignature(envelope.signature, for: envelope.payload) else { throw ImportError.invalid }
        let record = try JSONDecoder().decode(Record.self, from: envelope.payload)
        let names = record.endpoint.split(separator: "|", omittingEmptySubsequences: false)
        let services = record.services ?? []
        guard services.count <= 12, Set(services).count == services.count,
              services.allSatisfy({ $0 == $0.lowercased() && $0.utf8.count <= 200 && Self.validHostname(Substring($0)) && $0.last?.isNumber == false }) else { throw ImportError.invalid }
        if schema != 3 && !services.isEmpty { throw ImportError.invalid }
        if let previous, schema < previous.schema { throw ImportError.invalid }
        let result = Self(revision: record.revision, schema: schema, services: services, endpoint: record.endpoint, limit: record.limit)
        if schema >= 2 {
            guard record.service == "nova-telegram-v\(schema)", record.timezone == "Europe/Moscow",
                  record.title == result.title else { throw ImportError.invalid }
        } else {
            // Accept the signed v1 cache on upgrade, including offline launches.
            guard (previous?.schema ?? 1) == 1, record.service == "nova-telegram-v1",
                  record.timezone == "Asia/Omsk", (1...60).contains(record.title.count),
                  record.title.hasPrefix("Telegram"), record.title.rangeOfCharacter(from: .controlCharacters) == nil
            else { throw ImportError.invalid }
        }
        guard record.revision > 0, record.limit == TelegramQuota.limit,
              names.count == 2, names.allSatisfy(validHostname) else { throw ImportError.invalid }
        if let previous {
            guard result.revision > previous.revision ||
                  (result.revision == previous.revision && result.endpoint == previous.endpoint && result.services == previous.services)
            else { throw ImportError.invalid }
        }
        return result
    }
}
