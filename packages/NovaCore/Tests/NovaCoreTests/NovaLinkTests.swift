import XCTest
@testable import NovaCore

final class NovaLinkTests:XCTestCase {
    private func savedLink(relay:String = "relay.example.test:5349", password:String = "secret-placeholder") throws -> String {
        let payload = ["Gateway":"192.0.2.1:18443","Username":"test-user","Password":password,"Relay":relay,
                       "Key":Data(repeating:1,count:32).base64EncodedString(),
                       "Certificate":Data(repeating:48,count:258).base64EncodedString()]
        let data = try JSONSerialization.data(withJSONObject:payload)
        return "novalink://"+data.base64EncodedString().replacingOccurrences(of:"+",with:"-")
            .replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
    }
    private func savedSubscription(_ link:String) -> Subscription {
        let node = Endpoint(name:"Nova Link · relay.example.test",host:"relay.example.test",kind:"novalink",
                            transport:"TURN / QUIC",security:"TLS 1.3",port:5349,options:[:],authRef:UUID(),restriction:nil)
        return Subscription(title:"Saved",snapshot:Snapshot(nodes:[node],credentials:[node.id:link]))
    }

    func testNewLinksAreSkippedAcrossImportFormats() throws {
        let link = try savedLink()
        for text in [link, Data(link.utf8).base64EncodedString(),
                     "novalink://user@relay.example.test:5349",
                     #"{"type":"novalink","server":"relay.example.test","port":5349}"#,
                     "proxies:\n  - {type: NovaLink, server: relay.example.test, port: 5349}"] {
            XCTAssertThrowsError(try SubscriptionParser.parse(Data(text.utf8))) { error in
                guard case ImportError.unsupported = error else { return XCTFail("Expected unsupported format") }
            }
        }
        let mixed = Data((link + "\nhy2://test@other.example.test:443").utf8)
        for data in [mixed, mixed.base64EncodedData()] {
            let parsed = try SubscriptionParser.parse(data)
            XCTAssertEqual(parsed.nodes.map(\.kind), ["hysteria2"])
            XCTAssertEqual(parsed.skipped, 1)
            XCTAssertEqual(parsed.credentials.count, 1)
            XCTAssertFalse(parsed.credentials.values.contains(link))
        }
    }

    func testRefreshKeepsOnlyExistingCopies() async throws {
        let link = try savedLink()
        let saved = savedSubscription(link)
        let changed = try savedLink(password:"changed")
        let text = [link,link,changed,"trojan://test@other.example.test:443"].joined(separator:"\n")
        let refreshed = try await Subscription.load(text,previous:saved)
        XCTAssertEqual(refreshed.snapshot.nodes.map(\.kind), ["novalink","trojan"])
        XCTAssertEqual(refreshed.snapshot.nodes.first, saved.snapshot.nodes.first)
        XCTAssertEqual(refreshed.snapshot.skipped, 2)
        XCTAssertFalse(refreshed.snapshot.credentials.values.contains(changed))
    }

    func testSavedNovaLinkConfigurationAndRedaction() throws {
        let link = try savedLink()
        let saved = try JSONEncoder().encode(savedSubscription(link))
        let sub = try JSONDecoder().decode(Subscription.self,from:saved)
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
        let saved = savedSubscription(try savedLink())
        let node = try XCTUnwrap(saved.snapshot.nodes.first)
        for bad in ["relay:0","https://relay.example:443","relay.example:65536","user@relay:443","host:443/x",""] {
            XCTAssertThrowsError(try NovaLink.configuration(node,secret:savedLink(relay:bad)))
        }
        XCTAssertThrowsError(try NovaLink.configuration(node,secret:savedLink(password:"")))
    }
}
