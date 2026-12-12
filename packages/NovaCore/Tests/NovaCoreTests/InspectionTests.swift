import XCTest
@testable import NovaCore

final class InspectionTests:XCTestCase {
    func testInput() throws {
        let q = try TestDestination(mode:.tls,address:"",port:"443",sni:" Example.ORG. ")
        XCTAssertEqual(q.host,"example.org")
        XCTAssertEqual(q.host,q.sni)
        let v6 = try TestDestination(mode:.https,address:"[2001:db8::1]",port:"8443",sni:q.sni)
        XCTAssertEqual(v6.address,"[2001:db8::1]:8443")
        XCTAssertEqual(v6.sni,q.sni)
        for name in ["","127.0.0.1","::1","https://example.org","user@a.test","test/a","a:443","*.test","a..b","first\r\nsecond"] {
            XCTAssertThrowsError(try TestDestination(mode:.tls,address:"127.0.0.1",port:"443",sni:name))
        }
        XCTAssertThrowsError(try TestDestination(mode:.http,address:"user@a.test",port:"80",sni:""))
        XCTAssertThrowsError(try TestDestination(mode:.tcp,address:"test.example",port:"65536",sni:""))
        XCTAssertThrowsError(try TestDestination(mode:.dns,address:"::1",port:"",sni:""))
        let dns = try TestDestination(mode:.dns,address:"example.org",port:"",sni:"unrelated.example")
        XCTAssertTrue(dns.sni.isEmpty)
    }

    func testJournalPrivacyAndComparison() throws {
        let json = #"{"Stage":"sample","Code":"ok","Version":"TLS 1.3","Total":101,"Before":1,"After":1000,"Status":200,"Bytes":100000,"Addresses":["192.0.2.3"],"TCP":3,"DNS":2,"TLS":4,"Matches":true,"HTTP":5,"Transfer":92}"#
        let m = try JSONDecoder().decode(NovaCore.Measurement.self,from:Data(json.utf8))
        XCTAssertNotNil(m.rate)
        let q = try TestDestination(mode:.sample,address:"node.example",port:"443",sni:"private.example")
        let record = InspectionRecord(destination:q,measurement:m,vpn:false,via:nil)
        let e = Entry(stage:"inspection",result:record.summary,milliseconds:m.Total,network:"Wi-Fi · IPv4",inspection:record)
        let loaded = try JSONDecoder().decode(Entry.self,from:JSONEncoder().encode(e))
        XCTAssertEqual(loaded.connection,.wifi)
        XCTAssertTrue(loaded.matches("private.example"))
        XCTAssertTrue(record.comparable(to:try XCTUnwrap(loaded.inspection)))
        XCTAssertFalse(record.comparable(to:InspectionRecord(destination:q,measurement:m,vpn:true,via:"A")))
        let other = try TestDestination(mode:.sample,address:q.host,port:"443",sni:"another.example")
        XCTAssertFalse(record.comparable(to:InspectionRecord(destination:other,measurement:m,vpn:false,via:nil)))
        for report in [Journal.report([loaded]),Journal.report([loaded],json:true)] {
            XCTAssertFalse(report.contains("example"))
            XCTAssertFalse(report.contains("192.0.2.3"))
            XCTAssertTrue(report.contains("HTTP 200"))
        }
        let old = Entry(stage:"ping",result:"ok",milliseconds:1)
        XCTAssertNil(try JSONDecoder().decode(Entry.self,from:JSONEncoder().encode(old)).inspection)
    }

    func testHysteria2() throws {
        for scheme in ["hy2","hysteria2"] {
            let profile = try SubscriptionParser.parse(Data("\(scheme)://fixture@127.0.0.1:443/?sni=example.org#Test".utf8))
            let node = try XCTUnwrap(profile.nodes.first)
            XCTAssertNil(node.restriction)
            let data = try profile.configuration(for:node)
            let obj = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
            let outbound = try XCTUnwrap((obj["outbounds"] as? [[String:Any]])?.first)
            XCTAssertEqual(outbound["protocol"] as? String,"hysteria")
            let stream = try XCTUnwrap(outbound["streamSettings"] as? [String:Any])
            XCTAssertEqual(stream["network"] as? String,"hysteria")
            XCTAssertEqual(stream["security"] as? String,"tls")
            XCTAssertEqual((stream["hysteriaSettings"] as? [String:Any])?["auth"] as? String,"fixture")
        }
        for variant in ["insecure=1","obfs=unknown"] {
            let bad = try SubscriptionParser.parse(Data("hy2://fixture@example.org:443?\(variant)".utf8))
            XCTAssertNotNil(bad.nodes.first?.restriction)
        }
    }
}
