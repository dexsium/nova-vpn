import XCTest
@testable import NovaCore

final class JournalTests:XCTestCase {
    func testMaskedCopyAndCompatibility() async throws {
        let user = UUID().uuidString
        let sub = try await Subscription.load("#profile-title: privateProfile\nvless://\(user)@sensitive.example.test:443#privateName")
        let t = JournalTarget(sub,sub.snapshot.nodes[0])
        let event = Entry(stage:"tcp",result:"Таймаут",milliseconds:5001,target:t,network:"Wi-Fi",state:"timeout")
        XCTAssertTrue(event.matches("privatename"))
        XCTAssertTrue(event.matches("sensitive"))
        XCTAssertTrue(event.matches("Wi-Fi"))
        XCTAssertFalse(event.matches("other"))
        let data = try JSONEncoder().encode(event)
        XCTAssertEqual(try JSONDecoder().decode(Entry.self,from:data).target,t)
        for json in [true,false] {
            let text = Journal.report([event],json:json)
            XCTAssertTrue(text.contains(t.alias))
            for sensitive in [user,sub.title,t.name,t.address,"sensitive.example.test"] {
                XCTAssertFalse(text.contains(sensitive))
            }
            if json {XCTAssertNoThrow(try JSONSerialization.jsonObject(with:Data(text.utf8)))}
        }
        let old = Data("{\"id\":\"\(UUID())\",\"time\":0,\"stage\":\"tcp\",\"result\":\"Лимит 8 с\",\"milliseconds\":8849}".utf8)
        XCTAssertNil(try JSONDecoder().decode(Entry.self,from:old).target)
    }

    func testRepeatedDisconnects() {
        var window = ReconnectWindow()
        XCTAssertFalse(window.record(0))
        XCTAssertFalse(window.record(260))
        XCTAssertFalse(window.record(320))
        XCTAssertTrue(window.record(360))
        XCTAssertFalse(window.record(370))
    }

    func testXHTTPSettings() async throws {
        let extra = #"{"path":"/","xmux":{"maxConcurrency":"4-8","maxConnections":0,"cMaxLifetimeMs":120000,"cMaxReuseTimes":0},"sessionKey":"id","seqKey":"seq","xPaddingHeader":"X-Padding","xPaddingMethod":"repeat-x","xPaddingPlacement":"queryInHeader","uplinkHTTPMethod":"POST","xPaddingObfsMode":true,"sessionPlacement":"path","seqPlacement":"path"}"#
        let query = try XCTUnwrap(extra.addingPercentEncoding(withAllowedCharacters:.alphanumerics))
        let sub = try await Subscription.load("vless://\(UUID())@test.invalid:443?security=tls&type=xhttp&path=%2F&mode=auto&extra=\(query)#FI")
        let node = try XCTUnwrap(sub.snapshot.nodes.first)
        XCTAssertNil(node.restriction)
        let data = try sub.snapshot.configuration(for:node)
        let text = String(decoding:data,as:UTF8.self)
        XCTAssertTrue(text.contains("\"hMaxReusableSecs\":120"))
        XCTAssertTrue(text.contains("\"xPaddingObfsMode\":true"))
        XCTAssertThrowsError(try SubscriptionParser.xhttpExtra(#"{"headers":{"Authorization":"secret"}}"#))
        XCTAssertThrowsError(try SubscriptionParser.xhttpExtra(#"{"xmux":{"maxConnections":"-1"}}"#))
    }
}
