import XCTest
@testable import NovaCore

final class RTCTests:XCTestCase {
    let key = String(repeating:"ab",count:32)
    func testInternetPingRequiresVerifiedOutboundAndDuration() throws {
        func reading(_ stage:String = "ok",status:Int = 204,tag:String = "current",ms:Int? = 345) throws -> Latency {
            var payload:[String:Any] = ["Stage":stage,"Tag":tag,"Status":status]
            payload["HTTPSMS"] = ms
            let data = try JSONSerialization.data(withJSONObject:payload)
            return try JSONDecoder().decode(XrayResult.self,from:data).internetLatency(expected:"current")
        }
        XCTAssertEqual(try reading(),.milliseconds(345))
        XCTAssertEqual(try reading(tag:"another"),.failed)
        XCTAssertEqual(try reading(status:302),.failed)
        XCTAssertEqual(try reading("site.certificate"),.failed)
        XCTAssertEqual(try reading("timeout"),.timeout)
        XCTAssertEqual(try reading(ms:nil),.failed)
        XCTAssertEqual(try reading(ms:0),.failed)
        XCTAssertEqual(try reading(ms:-1),.failed)
    }

    func testProfiles() async throws {
        for (service,room) in [(RTCService.dion,"https://dion.vc/event/demo-room"),(.mtslink,"https://my.mts-link.ru/j/100/200"),(.ktalk,"https://example.ktalk.ru/demo-room"),(.jitsi,"https://meet.example.org/demo-room")] {
            let input = try service.profile(room:room,key:key)
            let sub = try await Subscription.load(input)
            let node = try XCTUnwrap(sub.snapshot.nodes.first)
            XCTAssertTrue(node.isRTC)
            XCTAssertFalse(node.supportsTCPProbe)
            XCTAssertEqual(node.options["room"],room)
            XCTAssertEqual(node.name,service.name)
            let result = try sub.snapshot.configuration(for:node)
            let profile = try XCTUnwrap((JSONSerialization.jsonObject(with:result) as? [String:Any])?["RTC"] as? [String:Any])
            XCTAssertEqual(profile["Key"] as? String,key)
            XCTAssertEqual(profile["Tag"] as? String,node.outboundTag)
            XCTAssertEqual(profile["Provider"] as? String,service.rawValue)
            let e = Entry(stage:"rtc",result:"ok",milliseconds:1,target:JournalTarget(sub,node))
            for report in [Journal.report([e]),Journal.report([e],json:true)] {
                XCTAssertFalse(report.contains(room))
                XCTAssertFalse(report.contains(key))
                XCTAssertFalse(report.contains(node.host))
            }
        }
    }
    func testMixedSubscription() throws {
        let lines = "olcrtc://dion?vp8channel<vp8-fps=30&vp8-batch=32>@demo-room#\(key)$Test\nvless://11111111-2222-3333-4444-555555555555@example.org:443?security=tls#Second"
        let snapshot = try SubscriptionParser.parse(Data(Data(lines.utf8).base64EncodedString().utf8))
        XCTAssertEqual(snapshot.nodes.count,2)
        XCTAssertEqual(snapshot.nodes.first?.options["vp8-batch"],"32")
        XCTAssertEqual(snapshot.nodes.last?.kind,"vless")
    }
    func testInvalidProfiles() throws {
        for room in ["https://user@example.com/room","https://127.0.0.1/room","https://example.org/room?access=1","https://example.org/room#key","http://example.org/a"] {
            XCTAssertThrowsError(try RTCService.jitsi.profile(room:room,key:key))
        }
        XCTAssertThrowsError(try RTCService.ktalk.profile(room:"https://ktalk.ru.example.org/room",key:key))
        XCTAssertThrowsError(try RTCService.dion.profile(room:"room",key:"invalid"))
        XCTAssertThrowsError(try SubscriptionParser.parse(Data("olcrtc://dion?datachannel@room#\(key)".utf8)))
    }
}
