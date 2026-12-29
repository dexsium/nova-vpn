import XCTest
import CryptoKit
import NovaCore

final class TelegramAccessTests: XCTestCase {
    private let signer = Curve25519.Signing.PrivateKey()
    private var verify: Data { signer.publicKey.rawRepresentation }

    private func document(revision: Int = 1, limit: Int = 50_000_000,
                          endpoint: String = "edge.example|cdn.example") throws -> Data {
        let payload = try JSONSerialization.data(withJSONObject: [
            "service":"nova-telegram-v1", "revision":revision, "limit":limit,
            "timezone":"Asia/Omsk", "title":"Telegram · Яндекс CDN", "endpoint":endpoint
        ] as [String:Any])
        return try JSONSerialization.data(withJSONObject: [
            "signature":try signer.signature(for:payload).base64EncodedString(),
            "payload":payload.base64EncodedString()
        ])
    }

    func testMoscowUpgradeAndSignature() throws {
        let legacy = try document()
        let cached = try TelegramServer.verified(legacy, publicKey:verify)
        XCTAssertEqual(cached.node.name, "Доступ к Telegram")
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with:legacy) as? [String:Any])
        let payload = try JSONSerialization.data(withJSONObject: [
            "service":"nova-telegram-v2", "revision":1, "limit":50_000_000,
            "timezone":"Europe/Moscow", "title":"Доступ к Telegram", "endpoint":cached.endpoint
        ] as [String:Any])
        var v2 = ["signature":try signer.signature(for:payload).base64EncodedString(),
                  "payload":payload.base64EncodedString()]
        root["v2"] = v2
        let updated = try TelegramServer.verified(JSONSerialization.data(withJSONObject:root),
                                                  publicKey:verify, previous:cached)
        XCTAssertEqual(updated.node, cached.node)
        XCTAssertThrowsError(try TelegramServer.verified(legacy, publicKey:verify, previous:updated))
        v2["signature"] = Data(count:64).base64EncodedString()
        root["v2"] = v2
        XCTAssertThrowsError(try TelegramServer.verified(JSONSerialization.data(withJSONObject:root), publicKey:verify))
    }

    func testGuestIsStableAndIndependentOfLibrary() throws {
        let server = try TelegramServer.verified(document(), publicKey:verify)
        let record = server.subscription
        let node = try XCTUnwrap(record.snapshot.nodes.first)
        XCTAssertTrue(node.isTelegram)
        XCTAssertEqual(record.snapshot.nodes.count, 1)
        let newer = try TelegramServer.verified(document(revision:2,endpoint:"new.example|cdn.example"),
                                                publicKey:verify, previous:server)
        XCTAssertEqual(record.snapshot.nodes, newer.subscription.snapshot.nodes)
        XCTAssertNotEqual(server.endpoint, newer.endpoint)
        XCTAssertEqual(node.outboundTag.count, 41)
        XCTAssertNil(record.source)
        XCTAssertTrue(record.snapshot.credentials.isEmpty)
        XCTAssertTrue(node.options.isEmpty)
    }

    func testDirectoryRejectsInvalidUpdates() throws {
        let current = try TelegramServer.verified(document(revision:3), publicKey:verify)
        let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
        XCTAssertThrowsError(try TelegramServer.verified(document(), publicKey:other))
        XCTAssertThrowsError(try TelegramServer.verified(document(), publicKey:verify, previous:current))
        XCTAssertThrowsError(try TelegramServer.verified(document(revision:3,endpoint:"other.example|cdn.example"),
                                                         publicKey:verify, previous:current))
        XCTAssertThrowsError(try TelegramServer.verified(document(limit:0), publicKey:verify))
        XCTAssertThrowsError(try TelegramServer.verified(document(endpoint:"edge.example|https://cdn.example/path"), publicKey:verify))
        XCTAssertThrowsError(try TelegramServer.verified(Data(count:4097), publicKey:verify))
    }

    func testSignedServicePolicy() throws {
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: document()) as? [String:Any])
        let payload = try JSONSerialization.data(withJSONObject: [
            "service":"nova-telegram-v3", "revision":2, "limit":50_000_000,
            "timezone":"Europe/Moscow", "title":"Доступ к Telegram", "endpoint":"edge.example|cdn.example",
            "services":["cabinet.example", "pay.example"]
        ] as [String:Any])
        root["v3"] = ["payload":payload.base64EncodedString(), "signature":try signer.signature(for:payload).base64EncodedString()]
        let current = try TelegramServer.verified(JSONSerialization.data(withJSONObject:root), publicKey:verify)
        XCTAssertEqual(current.services, ["cabinet.example", "pay.example"])
        XCTAssertThrowsError(try TelegramServer.verified(document(revision:3), publicKey:verify, previous:current))
        root["v3"] = ["payload":payload.base64EncodedString(), "signature":Data(count:64).base64EncodedString()]
        XCTAssertThrowsError(try TelegramServer.verified(JSONSerialization.data(withJSONObject:root), publicKey:verify))
    }

    func testDailyAllowance() {
        XCTAssertEqual(TelegramQuota.limit, 50_000_000)
        XCTAssertEqual(TelegramQuota.remaining(0), "50 МБ")
        XCTAssertEqual(TelegramQuota.remaining(48_500_000), "1,5 МБ")
        XCTAssertEqual(TelegramQuota.remaining(49_999_999), "< 0,01 МБ")
        XCTAssertEqual(TelegramQuota.remaining(50_000_000), "0 МБ")
        XCTAssertEqual(TelegramQuota.remaining(.max), "0 МБ")
    }
}
