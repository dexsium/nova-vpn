import Foundation
import XCTest
@testable import NovaCore

final class ProfileServerTests:XCTestCase {
    private let endpoint = "trojan://a@one.test:443#First"
    private let second = "trojan://b@one.test:443#First"
    private let other = "trojan://c@two.test:443#Other"

    func testDirectAndSeparateLinks() throws {
        let direct = try Cabinet.decode(Cabinet.Membership.self,
            Data(#"{"id":21,"is_active":true,"subscription_url":"https://example.test/one"}"#.utf8))
        let missing = try Cabinet.decode(Cabinet.Membership.self,
            Data(#"{"id":22,"is_active":true}"#.utf8))
        let connection = try Cabinet.decode(Cabinet.Connection.self,
            Data(#"{"subscription_url":"https://example.test/two"}"#.utf8))
        XCTAssertEqual(direct.link?.path,"/one")
        XCTAssertNil(missing.link)
        XCTAssertEqual(missing.resolvedLink(connection)?.path,"/two")
        XCTAssertNotEqual(direct.libraryKey(userID:1),missing.libraryKey(userID:1))
        XCTAssertNotEqual(direct.libraryKey(userID:1),direct.libraryKey(userID:2))
    }

    func testFallbackRespectsVisibilityAndImportRules() throws {
        let connection = try Cabinet.decode(Cabinet.Connection.self,
            Data(#"{"subscription_url":"https://example.test/two"}"#.utf8))
        for flag in ["is_expired","hide_subscription_link","is_limited","is_daily_paused"] {
            let item = try Cabinet.decode(Cabinet.Membership.self,
                Data(#"{"id":1,"is_active":true,"\#(flag)":true}"#.utf8))
            XCTAssertNil(item.resolvedLink(connection))
        }
        let visible = try Cabinet.decode(Cabinet.Membership.self,Data(#"{"id":11,"is_active":true}"#.utf8))
        for json in [#"{"hide_link":true,"subscription_url":"https://example.test/a"}"#,
                     #"{"subscription_url":"https://example.test/a#fragment"}"#,
                     #"{"subscription_url":"http://example.test/a"}"#] {
            XCTAssertNil(visible.resolvedLink(try Cabinet.decode(Cabinet.Connection.self,Data(json.utf8))))
        }
    }

    func testOnlySwipedRowIsDeletedAcrossReloadAndReorder() async throws {
        let raw = [endpoint,second,other].joined(separator:"\n")
        var sub = try await Subscription.load(raw)
        sub.source = URL(string:"https://example.test/plan")
        let original = sub
        let first = try XCTUnwrap(sub.snapshot.nodes.first)
        XCTAssertFalse(sub.removeServer(id:UUID()))
        XCTAssertTrue(sub.removeServer(id:first.id))
        XCTAssertFalse(sub.removeServer(id:first.id))
        XCTAssertNil(sub.snapshot.credentials[first.id])
        XCTAssertEqual(sub.snapshot.nodes.count,2)
        XCTAssertEqual(original.snapshot.nodes.count,3)
        let saved = try JSONEncoder().encode(sub)
        var reopened = try JSONDecoder().decode(Subscription.self,from:saved)
        let next = try SubscriptionParser.parse(Data([other,second,endpoint].joined(separator:"\n").utf8))
        reopened.replaceServers(with:next)
        XCTAssertEqual(reopened.snapshot.nodes.map(\.id),[original.snapshot.nodes[2].id,original.snapshot.nodes[1].id])
        XCTAssertEqual(reopened.snapshot.credentials.count,2)
        XCTAssertEqual(reopened.deletedServerCount,1)
    }

    func testIdenticalDuplicatesAndRestoringLastRow() async throws {
        let raw = endpoint + "\n" + endpoint
        var sub = try await Subscription.load(raw)
        sub.source = URL(string:"https://example.test/plan")
        sub.etag = "old"
        sub.modified = "yesterday"
        let first = try XCTUnwrap(sub.snapshot.nodes.first)
        XCTAssertTrue(sub.removeServer(id:first.id))
        let next = try SubscriptionParser.parse(Data(raw.utf8))
        sub.replaceServers(with:next)
        XCTAssertEqual(sub.snapshot.nodes.count,1)
        let last = try XCTUnwrap(sub.snapshot.nodes.first)
        XCTAssertTrue(sub.removeServer(id:last.id))
        sub.replaceServers(with:next)
        XCTAssertTrue(sub.snapshot.nodes.isEmpty)
        XCTAssertTrue(sub.snapshot.credentials.isEmpty)
        var copy = sub.restoringDeletedServers()
        XCTAssertNil(copy.etag)
        XCTAssertNil(copy.modified)
        copy.replaceServers(with:next)
        XCTAssertEqual(copy.snapshot.nodes.count,2)
        XCTAssertEqual(copy.deletedServerCount,0)
        XCTAssertEqual(sub.deletedServerCount,2)
    }

    func testLocalFileRemovalAndLegacyRecords() async throws {
        let sub = try await Subscription.load(endpoint)
        let saved = try JSONEncoder().encode(sub)
        XCTAssertFalse(String(decoding:saved,as:UTF8.self).contains("deletedServers"))
        var loaded = try JSONDecoder().decode(Subscription.self,from:saved)
        let node = try XCTUnwrap(loaded.snapshot.nodes.first)
        XCTAssertTrue(loaded.removeServer(id:node.id))
        XCTAssertTrue(loaded.snapshot.nodes.isEmpty)
        XCTAssertTrue(loaded.snapshot.credentials.isEmpty)
        XCTAssertEqual(loaded.deletedServerCount,0)
    }
}
