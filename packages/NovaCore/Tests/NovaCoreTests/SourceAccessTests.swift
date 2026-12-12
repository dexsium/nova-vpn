import XCTest
@testable import NovaCore

final class SourceAccessTests:XCTestCase {
    let source = URL(string:"https://first.example.test/sub/a")!
    func testIdentityBoundaryAndReopen() throws {
        var policy = SourceAccess()
        let other = URL(string:"https://second.example.test/sub/a")!
        XCTAssertNil(try policy.request(for:source,previous:nil).value(forHTTPHeaderField:"x-hwid"))
        policy.authorize(source)
        let request = try policy.request(for:source,previous:nil)
        let value = try XCTUnwrap(request.value(forHTTPHeaderField:"x-hwid"))
        XCTAssertNotNil(UUID(uuidString:value))
        XCTAssertEqual(request.value(forHTTPHeaderField:"User-Agent"),"NovaVPN/1.0.0 (iOS)")
        XCTAssertFalse(request.url!.absoluteString.contains(value))
        XCTAssertFalse(policy.allowed(other))
        XCTAssertFalse(policy.allowed(URL(string:"https://first.example.test:8443/sub/a")!))
        XCTAssertThrowsError(try policy.request(for:URL(string:"http://first.example.test/sub/a")!,previous:nil))
        XCTAssertThrowsError(try policy.request(for:URL(string:"https://first.example.test@second.example.test/")!,previous:nil))
        let same = URL(string:"https://FIRST.example.test:443/sub/b")!
        let restored = try JSONDecoder().decode(SourceAccess.self,from:JSONEncoder().encode(policy))
        XCTAssertEqual(try restored.request(for:same,previous:nil).value(forHTTPHeaderField:"x-hwid"),value)
        XCTAssertEqual(restored.allowedOrigins,["https://first.example.test"])
        policy.authorize(other)
        XCTAssertNotEqual(try policy.request(for:other,previous:nil).value(forHTTPHeaderField:"x-hwid"),value)
        policy.revoke("https://first.example.test")
        XCTAssertNil(try policy.request(for:source,previous:nil).value(forHTTPHeaderField:"x-hwid"))
        policy.authorize(source)
        XCTAssertEqual(try policy.request(for:source,previous:nil).value(forHTTPHeaderField:"x-hwid"),value)
    }

    func testLegacySubscriptionAndValidators() async throws {
        let marker = "vless://\(UUID())@127.0.0.1:1?security=none#App%20not%20supported"
        let snapshot = try SubscriptionParser.parse(Data(marker.utf8))
        guard case .deviceRequired? = snapshot.serviceError else {return XCTFail("Expected HWID requirement")}
        XCTAssertThrowsError(try snapshot.configuration(for:snapshot.nodes[0]))
        do {
            _ = try await Subscription.load(Data(marker.utf8).base64EncodedString())
            XCTFail("Service message must not replace the subscription")
        } catch ImportError.deviceRequired {}
        var old = Subscription(title:"Subscription",source:source,snapshot:snapshot)
        old.etag = "old-tag"
        var settings = SourceAccess()
        XCTAssertNil(try settings.request(for:source,previous:old).value(forHTTPHeaderField:"If-None-Match"))
        old.snapshot = try SubscriptionParser.parse(Data("vless://\(UUID())@node.test:443#One".utf8))
        XCTAssertEqual(try settings.request(for:source,previous:old).value(forHTTPHeaderField:"If-None-Match"),"old-tag")
        settings.authorize(source)
        XCTAssertNil(try settings.request(for:source,previous:old).value(forHTTPHeaderField:"If-None-Match"))
        old.sentHWID = true
        XCTAssertEqual(try settings.request(for:source,previous:old).value(forHTTPHeaderField:"If-None-Match"),"old-tag")
        let archived = try JSONEncoder().encode(old)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with:archived) as? [String:Any])
        legacy["sentHWID"] = nil
        let recovered = try JSONDecoder().decode(Subscription.self,from:JSONSerialization.data(withJSONObject:legacy))
        XCTAssertNil(recovered.sentHWID)
    }

    func testDeviceResponseHeaders() throws {
        func response(_ code:Int,_ header:String) -> HTTPURLResponse {
            HTTPURLResponse(url:source,statusCode:code,httpVersion:nil,headerFields:[header:"true"])!
        }
        for field in ["x-hwid-limit","x-hwid-max-devices-reached"] {
            do {
                try Subscription.validate(response(200,field))
                XCTFail("Limit not detected")
            } catch ImportError.deviceLimit {}
        }
        do {
            try Subscription.validate(response(404,"X-HWID-Not-Supported"))
            XCTFail("Missing header not detected")
        } catch ImportError.deviceRequired {}
        do {
            try Subscription.validate(response(302,"x-hwid-not-supported"))
            XCTFail("Redirect must not trigger consent")
        } catch ImportError.redirect {}
        try Subscription.validate(response(200,"x-hwid-active"))
    }
}
