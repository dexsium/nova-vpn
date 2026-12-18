import Foundation
import CryptoKit

/// Public connection data only. A record cannot introduce arbitrary VPN
/// rules, credentials, DNS servers, links, or other types of subscription.
public struct TelegramServer: Equatable, Sendable {
    public let revision: Int64
    public let title: String
    public let endpoint: String
    public let limit: UInt64

    public var subscription: Subscription { .telegram(title: title) }
    public var node: Endpoint { subscription.snapshot.nodes[0] }

    private struct Envelope: Decodable {
        let payload, signature: Data
    }
    private struct Record: Decodable {
        let service, title, endpoint, timezone: String
        let revision: Int64
        let limit: UInt64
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
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: publicKey)
        guard key.isValidSignature(envelope.signature, for: envelope.payload) else { throw ImportError.invalid }
        let record = try JSONDecoder().decode(Record.self, from: envelope.payload)
        let names = record.endpoint.split(separator: "|", omittingEmptySubsequences: false)
        guard record.service == "nova-telegram-v1", record.revision > 0,
              record.timezone == "Asia/Omsk", record.limit == TelegramQuota.limit,
              (1...60).contains(record.title.count), record.title.hasPrefix("Telegram"),
              record.title.rangeOfCharacter(from: .controlCharacters) == nil,
              names.count == 2, names.allSatisfy(validHostname) else { throw ImportError.invalid }
        let result = Self(revision: record.revision, title: record.title, endpoint: record.endpoint, limit: record.limit)
        if let previous, result != previous && result.revision <= previous.revision {
            throw ImportError.invalid
        }
        return result
    }
}
