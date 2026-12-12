import XCTest
import Network
@testable import NovaCore

final class PresentationTests:XCTestCase {
    func testNames() async throws {
        let header = Data("Семейная подписка".utf8).base64EncodedString()
        let input = "#profile-title: base64:\(header)\nvless://\(UUID())@a.test:443#🇫🇮 Финляндия\ntrojan://test@b.test:443#Austria%20%231"
        let s = try await Subscription.load(Data(input.utf8).base64EncodedString())
        XCTAssertEqual(s.title,"Семейная подписка")
        XCTAssertEqual(s.snapshot.nodes.map(\.name),["🇫🇮 Финляндия","Austria #1"])
        XCTAssertEqual(s.snapshot.skipped,0)
        XCTAssertEqual(SubscriptionParser.title("Base64:\(header)"),s.title)
        XCTAssertNil(SubscriptionParser.title("https://example.test/secret"))
    }

    func testTCPHandshake() async throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:.any)
        let listener = try NWListener(using:params)
        let ready = expectation(description:"loopback")
        listener.stateUpdateHandler = { if case .ready = $0 { ready.fulfill() } }
        listener.newConnectionHandler = { c in c.start(queue:.global()); c.cancel() }
        listener.start(queue:.global())
        defer {listener.cancel()}
        await fulfillment(of:[ready],timeout:5)
        let port = try XCTUnwrap(listener.port)
        let result = await Latency.measure(host:"127.0.0.1",port:Int(port.rawValue))
        guard case .milliseconds(let ms) = result else {return XCTFail(result.label)}
        XCTAssertGreaterThan(ms,0)
    }
}
