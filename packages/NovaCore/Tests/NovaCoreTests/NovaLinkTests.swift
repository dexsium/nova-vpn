import XCTest
@testable import NovaCore

final class NovaLinkTests:XCTestCase {
    private func enrollment()throws -> String {
        let payload = ["Gateway":"192.0.2.1:18443","Username":"","Password":"","Relay":"",
                       "Key":Data(repeating:1,count:32).base64EncodedString(),
                       "Certificate":Data(repeating:48,count:258).base64EncodedString()]
        let data = try JSONSerialization.data(withJSONObject:payload)
        return "novalink://"+data.base64EncodedString().replacingOccurrences(of:"+",with:"-")
            .replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
    }
    func testNovaLinkImportAndRedaction() async throws {
        let link = try NovaLink.enroll(enrollment(),relay:"relay.example.test:5349",user:"test-user",password:"secret-placeholder")
        let sub = try await Subscription.load(link)
        let node = try XCTUnwrap(sub.snapshot.nodes.first)
        XCTAssertTrue(node.isNovaLink)
        XCTAssertFalse(node.isRTC)
        XCTAssertEqual(node.port,5349)
        let data = try sub.snapshot.configuration(for:node)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        XCTAssertEqual(Set(body.keys),Set(["NovaLink"]))
        let p = try XCTUnwrap(body["NovaLink"] as? [String:Any])
        XCTAssertEqual(p["Tag"] as? String,node.outboundTag)
        XCTAssertEqual(p["Gateway"] as? String,"192.0.2.1:18443")
        XCTAssertEqual(p["Username"] as? String,"test-user")
        let entry = Entry(stage:"nova.link",result:"ok",milliseconds:0,target:JournalTarget(sub,node))
        for json in [true,false] {
            let text = Journal.report([entry],json:json)
            for value in [link,"192.0.2.1","relay.example.test","test-user","secret-placeholder"] {
                XCTAssertFalse(text.contains(value))
            }
        }
    }

    func testRejectInvalidRelayAndPartialProfile() throws {
        let code = try enrollment()
        XCTAssertThrowsError(try SubscriptionParser.parse(Data(code.utf8)))
        for bad in ["relay:0","https://relay.example:443","relay.example:65536","user@relay:443","host:443/x",""] {
            XCTAssertThrowsError(try NovaLink.enroll(code,relay:bad,user:"test",password:"pass"))
        }
        XCTAssertThrowsError(try NovaLink.enroll(code,relay:"relay:443",user:"test",password:""))
    }
}
