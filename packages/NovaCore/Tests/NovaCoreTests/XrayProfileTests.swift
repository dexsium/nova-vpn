import XCTest
@testable import NovaCore

final class XrayProfileTests:XCTestCase {
    typealias Map = [String:Any]
    private let testID = "00000000-0000-4000-8000-000000000001"

    private func vless(_ security:String = "tls") -> Map {
        let account:Map = ["id":testID,"encryption":"none","flow":security == "tls" ? "" : "xtls-rprx-vision"]
        let settings:Map = ["vnext":[["address":"edge.test","port":443,"users":[account]] as Map]]
        var stream:Map = ["security":security]
        if security == "reality" {
            stream["network"] = "tcp"
            stream["realitySettings"] = ["serverName":"target.test","shortId":"0123","publicKey":"AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE","fingerprint":"chrome"]
            stream["tcpSettings"] = ["header":["type":"none"]]
        } else {
            stream["network"] = "ws"
            stream["tlsSettings"] = ["serverName":"target.test","alpn":["http/1.1"],"allowInsecure":false] as Map
            stream["wsSettings"] = ["path":"/sample","headers":["Host":"target.test"]] as Map
            stream["finalmask"] = ["tcp":[]] as Map
        }
        return ["protocol":"vless","tag":"proxy","settings":settings,"streamSettings":stream,"mux":["enabled":false]]
    }

    private func hysteria() -> Map {
        let settings:Map = ["version":2,"address":"hy.test","port":443]
        let stream:Map = ["security":"tls","network":"hysteria","tlsSettings":["serverName":"hy.test"],
                          "hysteriaSettings":["version":2,"auth":"fixture-auth"] as Map]
        return ["protocol":"hysteria","tag":"proxy","streamSettings":stream,"settings":settings]
    }

    private func profile(_ out:Map,_ name:String = "Sample") -> Map {
        let rules:[Map] = [["type":"field","outboundTag":"direct","domain":["full:direct.test"],"inboundTag":["local","dns-client"]],
                           ["type":"field","outboundTag":"deny","port":"25"],
                           ["type":"field","outboundTag":"proxy","network":"tcp,udp"]]
        return ["remarks":name,
                "log":["access":"unwanted.log"],"api":["tag":"unwanted"],
                "inbounds":[["protocol":"socks","port":1080,"tag":"local"] as Map],
                "dns":["servers":["192.0.2.53"],"queryStrategy":"UseIPv4"] as Map,
                "routing":["domainStrategy":"AsIs","rules":rules] as Map,
                "outbounds":[out,["protocol":"freedom","tag":"direct"],["protocol":"blackhole","tag":"deny"]]]
    }

    private func encoded(_ value:Any) throws -> String {
        String(decoding:try JSONSerialization.data(withJSONObject:value),as:UTF8.self)
    }

    private func object(_ data:Data) throws -> Map {
        try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? Map)
    }

    func testSeventeenProfilesRoundTrip() async throws {
        let profiles = (0..<17).map { i in
            profile(i < 7 ? vless("reality") : (i < 13 ? vless() : hysteria()),"Node \(i)")
        }
        let record = try await Subscription.load(try encoded(profiles))
        let saved = try JSONEncoder().encode(record)
        let copy = try JSONDecoder().decode(Subscription.self,from:saved)
        XCTAssertTrue(copy.hasXrayRules)
        XCTAssertEqual(copy.snapshot.nodes.count,17)
        XCTAssertEqual(copy.snapshot.skipped,0)
        for (i,node) in copy.snapshot.nodes.enumerated() {
            XCTAssertNil(node.restriction)
            XCTAssertEqual(node.name,"Node \(i)")
            XCTAssertEqual(node.kind,i < 13 ? "vless" : "hysteria2")
            XCTAssertEqual(node.transport,i < 7 ? "tcp" : (i < 13 ? "ws" : "hysteria"))
            XCTAssertFalse(node.options.values.contains("fixture-auth"))
            let config = try object(copy.tunnelConfiguration(for:node))
            XCTAssertNil(config["inbounds"])
            XCTAssertNil(config["api"])
            XCTAssertEqual(config["log"] as? [String:String],["loglevel":"none"])
            XCTAssertNotNil(config["dns"])
            let routing = try XCTUnwrap(config["routing"] as? Map)
            let rules = try XCTUnwrap(routing["rules"] as? [Map])
            XCTAssertEqual(rules.first?["inboundTag"] as? [String],["dns-client","nova-packets"])
            XCTAssertEqual(rules.compactMap{$0["outboundTag"] as? String},["direct","deny",node.outboundTag])
            let outs = try XCTUnwrap(config["outbounds"] as? [Map])
            XCTAssertEqual(outs.compactMap{$0["tag"] as? String},[node.outboundTag,"direct","deny","nova-profile-dns"])
            let source = try XCTUnwrap((profiles[i]["outbounds"] as? [Map])?.first)
            for key in ["streamSettings","settings"] {
                XCTAssertEqual(outs[0][key] as? NSDictionary,source[key] as? NSDictionary)
            }
            let ping = try object(copy.snapshot.configuration(for:node,useProfileRules:false))
            XCTAssertNil(ping["routing"])
            XCTAssertNil(ping["dns"])
            let single = try XCTUnwrap(ping["outbounds"] as? [Map])
            XCTAssertEqual(single.count,1)
            XCTAssertEqual(single.first?["tag"] as? String,node.outboundTag)
        }
    }

    func testRefreshAndOptOut() async throws {
        let json = try encoded(profile(vless()))
        var first = try await Subscription.load(Data(json.utf8).base64EncodedString())
        let id = try XCTUnwrap(first.snapshot.nodes.first?.id)
        first.xrayRulesEnabled = false
        var fresh = try await Subscription.load(try encoded(profile(vless(),"Renamed")),previous:first)
        let node = try XCTUnwrap(fresh.snapshot.nodes.first)
        XCTAssertEqual(node.id,id)
        XCTAssertEqual(fresh.xrayRulesEnabled,false)
        XCTAssertNil(try object(fresh.tunnelConfiguration(for:node))["routing"])
        fresh.xrayRulesEnabled = true
        let full = try object(fresh.tunnelConfiguration(for:node))
        XCTAssertNotNil(full["routing"])
        fresh.source = URL(string:"https://source.test/list")
        XCTAssertTrue(fresh.removeServer(id:id))
        let after = try await Subscription.load(try encoded(profile(vless(),"Renamed")),previous:fresh)
        XCTAssertTrue(after.snapshot.nodes.isEmpty)
        XCTAssertTrue(after.snapshot.credentials.isEmpty)
    }

    func testRuleRefreshKeepsSelectionAndRemovalsButNotRotatedKeys() async throws {
        let out = vless()
        var plain = profile(out)
        plain["dns"] = nil
        plain["routing"] = nil
        var old = try await Subscription.load(try encoded(plain))
        old.source = URL(string:"https://source.test/refresh")
        let id = try XCTUnwrap(old.snapshot.nodes.first?.id)
        XCTAssertFalse(old.hasXrayRules)
        let updated = try await Subscription.load(try encoded(profile(out)),previous:old)
        let node = try XCTUnwrap(updated.snapshot.nodes.first)
        XCTAssertEqual(node.id,id)
        XCTAssertTrue(updated.hasXrayRules)
        let full = try object(updated.tunnelConfiguration(for:node))
        XCTAssertNotNil(full["dns"])
        let routing = try XCTUnwrap(full["routing"] as? Map)
        XCTAssertEqual((routing["rules"] as? [Map])?.last?["outboundTag"] as? String,node.outboundTag)

        var rotated = out
        let user:Map = ["id":"00000000-0000-4000-8000-000000000002","encryption":"none","flow":""]
        rotated["settings"] = ["vnext":[["address":"edge.test","port":443,"users":[user]] as Map]]
        let refreshed = try await Subscription.load(try encoded(profile(rotated)),previous:updated)
        XCTAssertNotEqual(try XCTUnwrap(refreshed.snapshot.nodes.first?.id),id)
        XCTAssertTrue(old.removeServer(id:id))
        let filtered = try await Subscription.load(try encoded([profile(out),profile(rotated)]),previous:old)
        XCTAssertEqual(filtered.snapshot.nodes.count,1)
        XCTAssertEqual(filtered.snapshot.credentials.values.first,refreshed.snapshot.credentials.values.first)
    }

    func testUnsafeOrIncompleteProfileDoesNotBecomeDirect() async throws {
        var insecure = vless()
        insecure["streamSettings"] = ["network":"ws","security":"tls","tlsSettings":["allowInsecure":true]] as Map
        var file = vless()
        file["streamSettings"] = ["network":"tcp","security":"tls","tlsSettings":["MasterKeyLog":"unwanted"]] as Map
        var invalid = profile(vless())
        invalid["routing"] = ["rules":[["outboundTag":"absent","port":"80"]]]
        let bad:[Map] = [profile(insecure),profile(file),invalid,profile(["protocol":"freedom"]),
                         profile(["protocol":"hysteria","settings":["version":1]])]
        for entry in bad {
            XCTAssertThrowsError(try SubscriptionParser.parse(Data(try encoded(entry).utf8)))
        }
        let mixed = try await Subscription.load(try encoded(bad + [profile(hysteria())]))
        XCTAssertEqual(mixed.snapshot.nodes.count,1)
        XCTAssertEqual(mixed.snapshot.skipped,bad.count)
    }

    func testLegacyPreviewRefreshBypassesValidators() throws {
        let url = try XCTUnwrap(URL(string:"https://source.test/update"))
        var access = SourceAccess()
        access.authorize(url)
        let legacy = Endpoint(name:"Old",host:"edge.test",kind:"vless",transport:"ws",security:"tls",
                              port:443,options:[:],authRef:UUID(),restriction:"Только просмотр конфигурации")
        var previous = Subscription(title:"Old",source:url,snapshot:Snapshot(nodes:[legacy]))
        previous.sentHWID = true
        previous.etag = "preview"
        previous.modified = "before"
        let request = try access.request(for:url,previous:previous)
        XCTAssertNil(request.value(forHTTPHeaderField:"If-None-Match"))
        XCTAssertNil(request.value(forHTTPHeaderField:"If-Modified-Since"))
    }
}
