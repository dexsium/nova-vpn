import XCTest
@testable import NovaCore

final class JournalTests:XCTestCase {
    func testSessionBuildBelongsToOriginalRecord() throws {
        let version = "1.10.0 · b013"
        let event = Entry(stage:"vpn.session",result:"Подключение",milliseconds:0,appVersion:version)
        let saved = try JSONDecoder().decode(Entry.self,from:JSONEncoder().encode(event))
        XCTAssertTrue(saved.matches("b013"))
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(saved)) as? [String:Any])
        old.removeValue(forKey:"appVersion")
        let legacy = try JSONDecoder().decode(Entry.self,from:JSONSerialization.data(withJSONObject:old))
        XCTAssertNil(legacy.appVersion)
        for json in [true,false] {
            XCTAssertTrue(Journal.report([saved],json:json).contains(version))
            XCTAssertFalse(Journal.report([legacy],json:json).contains(version))
        }
    }
    func testXrayStageSeparation() throws {
        let json = #"{"Stage":"node.reality","Tag":"","Status":0,"Code":"EOF","Steps":[{"Attempt":5,"Stage":"tcp","Code":"ok","DurationMS":54,"OffsetMS":2021},{"Attempt":5,"Stage":"reality","Code":"EOF","DurationMS":180,"OffsetMS":2075}]}"#
        let result = try JSONDecoder().decode(XrayResult.self,from:Data(json.utf8))
        let steps = try XCTUnwrap(result.Steps)
        XCTAssertEqual(steps.map(\.state),["ok","failed"])
        XCTAssertTrue(steps[1].label.contains("Попытка 5"))
        XCTAssertTrue(result.summary(expected:"configured").0.contains("REALITY"))
        for stage in ["node.tcp","node.tls","node.transport","site.certificate","tls","ok"] {
            let payload = "{\"Stage\":\"\(stage)\",\"Tag\":\"configured\",\"Status\":204}"
            let r = try JSONDecoder().decode(XrayResult.self,from:Data(payload.utf8))
            XCTAssertNotEqual(r.summary(expected:"other").1,"ok")
            XCTAssertEqual(r.summary(expected:"configured").1 == "ok",stage == "ok")
            if stage == "site.certificate" {XCTAssertTrue(r.summary(expected:"configured").0.contains("сертификата"))}
        }
    }

    func testAgentSnapshotAndRouteLabels() throws {
        let url = try XCTUnwrap(URL(string:"https://private.example.test:17892"))
        let a = JournalAgent(origin:url,certificate:Data([1,2]),name:"PrivateName")
        let b = JournalAgent(origin:url,certificate:Data([3,4]),name:"PrivateName")
        XCTAssertNotEqual(a.id,b.id)
        let event = Entry(stage:"agent.session",result:"TLS",milliseconds:12,attempt:UUID(),agent:a)
        let saved = try JSONDecoder().decode(Entry.self,from:JSONEncoder().encode(event))
        XCTAssertEqual(saved.agent,a)
        XCTAssertTrue(saved.matches(a.id))
        for json in [true,false] {
            let text = Journal.report([saved],json:json)
            XCTAssertTrue(text.contains(a.id))
            XCTAssertTrue(text.contains("17892"))
            XCTAssertFalse(text.contains("PrivateName"))
            XCTAssertFalse(text.contains("private.example.test"))
        }
        XCTAssertTrue(Latency.milliseconds(2).detail(active:true,port:443).contains("не подтверждена"))
        XCTAssertTrue(Latency.timeout.detail(active:false,port:8443).contains("8443"))
    }

    func testPhysicalNetwork() {
        XCTAssertEqual(JournalNetwork(online:true,wifi:true,cellular:false,wired:false),.wifi)
        XCTAssertEqual(JournalNetwork(online:true,wifi:false,cellular:true,wired:false),.cellular)
        XCTAssertEqual(JournalNetwork(online:true,wifi:false,cellular:false,wired:true),.ethernet)
        XCTAssertEqual(JournalNetwork(online:false,wifi:true,cellular:false,wired:false),.offline)
        XCTAssertEqual(JournalNetwork(online:true,wifi:true,cellular:true,wired:false),.unknown)
        XCTAssertEqual(JournalNetwork(online:true,wifi:false,cellular:false,wired:false),.unknown)
    }

    func testNetworkSnapshotFilterAndExport() throws {
        let entries = [
            Entry(stage:"vpn.session",result:"Подключение",milliseconds:0,network:"Wi-Fi · IPv4 · Тарифицируемая сеть"),
            Entry(stage:"network.change",result:"Wi-Fi → Сотовая сеть",milliseconds:0,network:"Сотовая сеть · IPv6"),
            Entry(stage:"ping",result:"Таймаут",milliseconds:5000,network:"Сотовая сеть · IPv4 · VPN включён · маршрут неизвестен"),
            Entry(stage:"ping",result:"Таймаут",milliseconds:5000,network:"Nova VPN отключён"),
            Entry(stage:"vpn.session",result:"Подключение",milliseconds:0)
        ]
        let saved = try JSONDecoder().decode([Entry].self,from:JSONEncoder().encode(entries))
        XCTAssertEqual(saved.map(\.connection),[.wifi,.cellular,.cellular,.unknown,.unknown])
        XCTAssertEqual(saved.filter{$0.matches("",connection:.wifi)}.count,1)
        let mobile = saved.filter{$0.matches("Таймаут",connection:.cellular)}
        XCTAssertEqual(mobile.count,1)
        XCTAssertTrue(Journal.report(mobile).contains("Сотовая сеть"))
        XCTAssertTrue(Journal.report([entries[4]]).contains("Сеть не определена"))
        let json = Data(Journal.report(mobile,json:true).utf8)
        let object = try JSONSerialization.jsonObject(with:json) as? [String:Any]
        XCTAssertEqual(object?["network_type"] as? String,"cellular")
    }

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
        let legacy = try JSONDecoder().decode(Entry.self,from:old)
        XCTAssertNil(legacy.target)
        XCTAssertNil(legacy.agent)
    }

    func testRepeatedDisconnects() {
        var window = ReconnectWindow()
        XCTAssertFalse(window.record(0))
        XCTAssertFalse(window.record(260))
        XCTAssertFalse(window.record(320))
        XCTAssertTrue(window.record(360))
        XCTAssertFalse(window.record(370))
    }

    func testEncryptedXHTTPProfile() async throws {
        let key = String(Data(repeating:7,count:32).base64EncodedString().dropLast())
        let enc = "mlkem768x25519plus.native.0rtt." + key
        let extra = #"{"uplinkDataPlacement":"header","uplinkHTTPMethod":"GET","scMaxEachPostBytes":3000}"#
        let query = try XCTUnwrap(extra.addingPercentEncoding(withAllowedCharacters:.alphanumerics))
        let uri = "vless://\(UUID())@test.invalid:443?security=tls&type=xhttp&path=%2Fedge%2F&mode=packet-up&alpn=h2&encryption=\(enc)&extra=\(query)#VPN"
        let snapshot = try await Subscription.load(uri).snapshot
        let node = try XCTUnwrap(snapshot.nodes.first)
        XCTAssertNil(node.restriction)
        let data = try snapshot.configuration(for:node)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        let out = try XCTUnwrap((obj["outbounds"] as? [[String:Any]])?.first)
        let settings = try XCTUnwrap(out["settings"] as? [String:Any])
        let peer = try XCTUnwrap((settings["vnext"] as? [[String:Any]])?.first)
        let user = try XCTUnwrap((peer["users"] as? [[String:Any]])?.first)
        XCTAssertEqual(user["encryption"] as? String,enc)
        let stream = try XCTUnwrap(out["streamSettings"] as? [String:Any])
        let transport = try XCTUnwrap(stream["xhttpSettings"] as? [String:Any])
        let sent = try XCTUnwrap(transport["extra"] as? [String:Any])
        XCTAssertEqual(sent["uplinkDataPlacement"] as? String,"header")
        XCTAssertEqual(sent["uplinkHTTPMethod"] as? String,"GET")
        XCTAssertEqual(sent["scMaxEachPostBytes"] as? Int,3000)
        for (field, replacement) in [(enc,"none"),(key,"invalid"),("security=tls","security=none"),("packet-up","auto")] {
            let invalid = try await Subscription.load(uri.replacingOccurrences(of:field,with:replacement))
            XCTAssertNotNil(invalid.snapshot.nodes.first?.restriction)
        }
        for bad in ["true","1","8192","-10","2.5"] {
            XCTAssertThrowsError(try SubscriptionParser.xhttpExtra(extra.replacingOccurrences(of:"3000",with:bad)))
        }
    }

    func testXHTTPSettings() async throws {
        let extra = #"{"path":"/","xmux":{"maxConcurrency":"4-8","maxConnections":0,"cMaxLifetimeMs":120000,"cMaxReuseTimes":0},"sessionKey":"id","seqKey":"seq","xPaddingHeader":"X-Padding","xPaddingMethod":"repeat-x","xPaddingPlacement":"queryInHeader","uplinkHTTPMethod":"POST","xPaddingObfsMode":true,"sessionPlacement":"path","seqPlacement":"path"}"#
        let query = try XCTUnwrap(extra.addingPercentEncoding(withAllowedCharacters:.alphanumerics))
        let sub = try await Subscription.load("vless://\(UUID())@test.invalid:443?security=tls&type=xhttp&path=%2F&mode=auto&extra=\(query)#FI")
        let node = try XCTUnwrap(sub.snapshot.nodes.first)
        XCTAssertNil(node.restriction)
        let data = try sub.snapshot.configuration(for:node)
        let config = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        let outbounds = try XCTUnwrap(config["outbounds"] as? [[String:Any]])
        XCTAssertEqual(outbounds.count,1)
        XCTAssertEqual(outbounds.first?["tag"] as? String,node.outboundTag)
        XCTAssertEqual(node.outboundTag.utf8.count,41)
        let text = String(decoding:data,as:UTF8.self)
        XCTAssertTrue(text.contains("\"hMaxReusableSecs\":120"))
        XCTAssertTrue(text.contains("\"xPaddingObfsMode\":true"))
        XCTAssertThrowsError(try SubscriptionParser.xhttpExtra(#"{"headers":{"Authorization":"secret"}}"#))
        XCTAssertThrowsError(try SubscriptionParser.xhttpExtra(#"{"xmux":{"maxConnections":"-1"}}"#))
    }
}
