import XCTest
@testable import NovaCore

final class SourceAccessTests:XCTestCase {
    let source = URL(string:"https://first.example.test/sub/a")!
    func testDefaultDownloadPersistsBeforeRetryAndRespectsRevocation() throws {
        var access = SourceAccess()
        let old = Subscription(title:"Subscription",source:source,snapshot:Snapshot())
        XCTAssertTrue(access.needsRegistration(source,record:old))
        XCTAssertTrue(try access.prepareForDownload(source))
        let saved = try JSONEncoder().encode(access)
        let request = try access.request(for:source,previous:nil)
        let id = try XCTUnwrap(request.value(forHTTPHeaderField:"X-HWID"))
        XCTAssertNotNil(id.range(of:"^[a-zA-Z0-9=-]{10,64}$",options:.regularExpression))
        XCTAssertEqual(request.value(forHTTPHeaderField:"X-Device-OS"),"iOS")
        XCTAssertEqual(request.value(forHTTPHeaderField:"X-Device-Model"),"iPhone")
        #if os(iOS)
        XCTAssertNotNil(request.value(forHTTPHeaderField:"X-Ver-OS"))
        #endif

        var restored = try JSONDecoder().decode(SourceAccess.self,from:saved)
        XCTAssertFalse(try restored.prepareForDownload(source))
        XCTAssertTrue(restored.needsRegistration(source,record:old))
        var migrated = old
        migrated.sentHWID = true
        XCTAssertFalse(restored.needsRegistration(source,record:migrated))
        let refresh = try restored.request(for:source,previous:migrated)
        XCTAssertEqual(refresh.value(forHTTPHeaderField:"x-hwid"),id)
        XCTAssertTrue(restored.matchesDevice(id.lowercased(),for:source))
        XCTAssertFalse(restored.matchesDevice(id,for:nil))
        XCTAssertFalse(restored.matchesDevice(id,for:URL(string:"https://other.example.test/")))
        XCTAssertFalse(restored.matchesDevice(UUID().uuidString,for:source))
        let rotated = URL(string:"https://first.example.test/sub/rotated")!
        XCTAssertTrue(restored.needsRegistration(rotated,record:migrated))
        XCTAssertFalse(try restored.prepareForDownload(rotated))
        XCTAssertEqual(try restored.request(for:rotated,previous:migrated).value(forHTTPHeaderField:"x-hwid"),id)

        restored.revoke(try XCTUnwrap(SourceAccess.origin(source)))
        XCTAssertFalse(try restored.prepareForDownload(source))
        XCTAssertTrue(restored.disabled(source))
        restored = try JSONDecoder().decode(SourceAccess.self,from:JSONEncoder().encode(restored))
        XCTAssertTrue(restored.needsRegistration(source,record:migrated))
        XCTAssertThrowsError(try restored.request(for:source,previous:migrated)) { error in
            guard case ImportError.deviceRequired = error else {return XCTFail("Expected registration requirement")}
        }
        XCTAssertTrue(restored.disabled(source))
        restored.authorize(source)
        XCTAssertEqual(try restored.request(for:source,previous:old).value(forHTTPHeaderField:"x-hwid"),id)
    }

    func testDefaultIdentityScopeAndDeviceLimit() throws {
        var first = SourceAccess()
        var second = SourceAccess()
        XCTAssertThrowsError(try first.prepareForDownload(URL(string:"http://first.example.test/")!))
        XCTAssertTrue(first.allowedOrigins.isEmpty)
        XCTAssertTrue(try first.prepareForDownload(source))
        XCTAssertTrue(try second.prepareForDownload(source))
        let a = try first.request(for:source,previous:nil)
        let b = try second.request(for:source,previous:nil)
        XCTAssertNotEqual(a.value(forHTTPHeaderField:"x-hwid"),b.value(forHTTPHeaderField:"x-hwid"))
        var record = Subscription(title:"Subscription",source:source,snapshot:Snapshot())
        record.sentHWID = true
        record.etag = "old-tag"
        record.markDeviceLimitReached()
        XCTAssertTrue(record.revoked)
        XCTAssertEqual(record.deviceLimitReached,true)
        let retry = try first.request(for:source,previous:record)
        XCTAssertNil(retry.value(forHTTPHeaderField:"If-None-Match"))
        XCTAssertEqual(retry.value(forHTTPHeaderField:"X-HWID"),a.value(forHTTPHeaderField:"X-HWID"))
    }

    func testIdentityBoundaryAndReopen() throws {
        var policy = SourceAccess()
        let other = URL(string:"https://second.example.test/sub/a")!
        XCTAssertThrowsError(try policy.request(for:source,previous:nil))
        policy.authorize(source)
        let request = try policy.request(for:source,previous:nil)
        let value = try XCTUnwrap(request.value(forHTTPHeaderField:"x-hwid"))
        XCTAssertNotNil(UUID(uuidString:value))
        let client = try XCTUnwrap(request.value(forHTTPHeaderField:"User-Agent"))
        XCTAssertTrue(client.hasPrefix("NovaVPN") && client.hasSuffix(" (iOS)"))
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
        XCTAssertThrowsError(try policy.request(for:source,previous:nil))
        policy.authorize(source)
        XCTAssertEqual(try policy.request(for:source,previous:nil).value(forHTTPHeaderField:"x-hwid"),value)
    }

    func testProviderAppNoticeDoesNotBecomeAServer() async throws {
        let name = try XCTUnwrap("⚠️ Ваше ПРИЛОЖЕНИЕ не поддерживается".addingPercentEncoding(withAllowedCharacters:.alphanumerics))
        let link = "vless://\(UUID())@127.0.0.1:1?security=none#" + name
        let snapshot = try SubscriptionParser.parse(Data(link.utf8))
        let node = try XCTUnwrap(snapshot.nodes.first)
        guard case .appNotSupported? = snapshot.serviceError else {return XCTFail("Expected provider notice")}
        let cached = Subscription(title:"Subscription",source:source,snapshot:snapshot)
        let listing = SubscriptionListing(cached,favorites:[node.id])
        XCTAssertTrue(listing.all.isEmpty)
        XCTAssertTrue(listing.favorites.isEmpty)
        XCTAssertThrowsError(try snapshot.configuration(for:node))

        let good = try await Subscription.load("vless://\(UUID())@node.test:443#One")
        let encoded = Data(link.replacingOccurrences(of:"%20",with:"+").utf8).base64EncodedString()
        for body in [link,encoded] {
            do {
                _ = try await Subscription.load(body,previous:good)
                XCTFail("A provider notice must not replace a working subscription")
            } catch ImportError.appNotSupported {
                let issue = SubscriptionAddFailure(error:ImportError.appNotSupported)
                XCTAssertEqual(issue.reason,"Поставщик подписки не предоставил список серверов.")
                XCTAssertEqual(issue.suggestion,"Запросите у него универсальную ссылку на список серверов VLESS.")
            }
        }
    }

    func testAddingShowsSpecificFailuresWithoutExposingTheSource() {
        let network = URLError(.timedOut,userInfo:[NSURLErrorFailingURLStringErrorKey:source.absoluteString])
        let timeout = SubscriptionAddFailure(error:network)
        XCTAssertTrue(timeout.reason.contains("вовремя"))
        for error in [network as Error, ImportError.deviceLimit, ImportError.invalid,
                      ImportError.unsupported, ImportError.http(503), ImportError.deviceRequired] {
            let issue = SubscriptionAddFailure(error:error)
            XCTAssertNotEqual(issue,.providerNotice)
            XCTAssertFalse(issue.reason.contains(source.absoluteString))
            XCTAssertFalse(issue.suggestion?.contains(source.absoluteString) ?? false)
        }
        XCTAssertEqual(SubscriptionAddFailure(error:ImportError.deviceLimit).reason,ImportError.deviceLimit.errorDescription)
        XCTAssertEqual(SubscriptionAddFailure(error:ImportError.http(503)).reason,"Ошибка HTTP 503")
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
        XCTAssertThrowsError(try settings.request(for:source,previous:old))
        old.snapshot = try SubscriptionParser.parse(Data("vless://\(UUID())@node.test:443#One".utf8))
        XCTAssertThrowsError(try settings.request(for:source,previous:old))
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

    func testLegacyRefusalBlocksHTTPSImportBeforeNetwork() async throws {
        var access = SourceAccess()
        access.authorize(source)
        access.revoke(try XCTUnwrap(SourceAccess.origin(source)))
        do {
            _ = try await Subscription.load(source.absoluteString,access:access)
            XCTFail("An HTTPS subscription must not load without an installation ID")
        } catch ImportError.deviceRequired {}
    }

    func testMixedSubscription() throws {
        let base = "vless://\(UUID())@node.test:443?encryption=none&"
        let extra = "&extra=%7B%22xmux%22%3A%7B%7D%2C%22path%22%3A%22%2F%22%7D"
        let tcp = base + "type=tcp&security=reality&sni=node.test&pbk=example"
        let xhttp = base + "type=xhttp&security=tls&mode=auto"
        let rows = (1...8).map { index -> String in
            let link = index > 6 ? (index == 7 ? xhttp + extra : xhttp) : (index == 1 ? tcp + extra : tcp)
            return link + "#Node%20\(index)"
        }
        let snapshot = try SubscriptionParser.parse(Data(rows.joined(separator:"\n").utf8).base64EncodedData())
        XCTAssertEqual(snapshot.nodes.count,8)
        XCTAssertEqual(snapshot.nodes.last?.name,"Node 8")
        for node in snapshot.nodes {XCTAssertNoThrow(try snapshot.configuration(for:node))}
        for link in [xhttp + "&extra=%7B%22downloadSettings%22%3A%7B%7D%7D", tcp + "&extra=%7B%22unexpected%22%3A1%7D"] {
            let parsed = try SubscriptionParser.parse(Data(link.utf8))
            XCTAssertNotNil(parsed.nodes.first?.restriction)
        }
    }

    func testOverlappingRemnawaveFlags() throws {
        let response = HTTPURLResponse(url:source,statusCode:200,httpVersion:nil,headerFields:[
            "x-hwid-active":"true","x-hwid-limit":"true","x-hwid-not-supported":"true"
        ])!
        do {
            try Subscription.validate(response)
            XCTFail("Permission is required before interpreting the legacy limit flag")
        } catch ImportError.deviceRequired {}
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
        XCTAssertEqual(try Subscription.validate(response(200,"x-hwid-active")),true)
        XCTAssertNil(try Subscription.validate(response(200,"other-header")))
    }
}
