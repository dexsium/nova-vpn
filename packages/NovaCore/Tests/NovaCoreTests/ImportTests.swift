import XCTest
@testable import NovaCore

final class ImportTests: XCTestCase {
    func testList() throws {
        let id = UUID().uuidString
        let vm = Data(#"{"add":"b.test","id":"\#(id)","port":"443","net":"ws"}"#.utf8).base64EncodedString()
        let ss = Data("aes-256-gcm:test".utf8).base64EncodedString()
        let text = "\u{feff}vless://\(id)@[::1]:443?type=grpc&security=reality#A\r\nvmess://\(vm)\ntrojan://test@c.test:443\nss://\(ss)@d.test:444"
        for input in [text,Data(text.utf8).base64EncodedString().replacingOccurrences(of:"=",with:"")] {
            let r = try SubscriptionParser.parse(Data(input.utf8))
            XCTAssertEqual(r.nodes.map(\.address), ["[::1]:443","b.test:443","c.test:443","d.test:444"])
            XCTAssertEqual(r.nodes.first?.transport,"grpc")
        }
    }
    func testFormats() throws {
        for s in [#"{"outbounds":[{"type":"trojan","server":"a.test","server_port":443,"password":"test"}]}"#,
                  #"[{"outbounds":[{"protocol":"trojan","settings":{"servers":[{"address":"a.test","port":443,"password":"test"}]}}]}]"#,
                  "proxies:\n  - {name: A, type: trojan, server: a.test, port: 443, password: test}"] {
            XCTAssertEqual(try SubscriptionParser.parse(Data(s.utf8)).nodes.first?.address,"a.test:443")
        }
        for bad in ["","<html>","proxies: &a [*a]","???","[]",String(repeating:"[",count:33)] {
            XCTAssertThrowsError(try SubscriptionParser.parse(Data(bad.utf8)))
        }
    }
}
