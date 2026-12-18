import XCTest
@testable import NovaCore

final class PingSettingsTests: XCTestCase {
    func testDefaultsAndPersistence() throws {
        var p = PingSettings()
        XCTAssertEqual(p.method, .get)
        XCTAssertEqual(p.mode, .standard)
        XCTAssertTrue(p.disableMux)
        XCTAssertEqual(p.timeout, 5)
        p.timeout = 7
        let saved = try JSONEncoder().encode(p)
        XCTAssertEqual(try JSONDecoder().decode(PingSettings.self, from: saved).timeout, 7)
        XCTAssertEqual(p.url, "https://www.gstatic.com/generate_204")
        XCTAssertEqual(p.display, .time)

        p.method = .head
        p.mode = .keepalive
        p.disableMux = false
        p.timeout = 15
        p.url = "https://example.org/check"
        p.display = .icon
        let restored = try JSONDecoder().decode(PingSettings.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(restored, p)
        p.display = .time
        XCTAssertTrue(restored.sameMeasurement(as: p))
        p.mode = .double
        XCTAssertFalse(restored.sameMeasurement(as: p))
        p.method = .icmp
        XCTAssertFalse(restored.sameMeasurement(as: p))
    }

    func testURL() {
        for url in ["", "ftp://example.org", "https://", "https://user:pass@example.org",
                    "https://example.org:0", "https://example.org:65536", "https://example.org/#section",
                    "https://bad host/", "https://example.org/" + String(repeating: "a", count: 2048)] {
            XCTAssertNil(PingSettings.validatedURL(url))
        }
        XCTAssertEqual(PingSettings.validatedURL(" https://example.org/check?test=1\n"), "https://example.org/check?test=1")
        XCTAssertEqual(PingSettings.validatedURL("http://[::1]:8080/check"), "http://[::1]:8080/check")
    }

    func testMuxIsOptInAndSurvivesImport() throws {
        let base = "vless://00000000-0000-4000-8000-000000000001@example.org:443?security=tls&type=tcp"
        for suffix in ["", "&mux=false", "&mux=1"] {
            let snapshot = try SubscriptionParser.parse(Data((base + suffix).utf8))
            let node = try XCTUnwrap(snapshot.nodes.first)
            let profile = try snapshot.configuration(for: node)
            let config = try XCTUnwrap(JSONSerialization.jsonObject(with: profile) as? [String: Any])
            let outbounds = try XCTUnwrap(config["outbounds"] as? [[String: Any]])
            let mux = outbounds.first?["mux"] as? [String: Bool]
            XCTAssertEqual(node.usesMux, suffix == "&mux=1")
            XCTAssertEqual(mux?["enabled"], node.usesMux ? true : nil)
        }
    }
}
