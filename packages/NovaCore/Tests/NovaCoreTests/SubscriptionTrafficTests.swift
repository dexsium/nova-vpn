import XCTest
import Foundation
import NovaCore

final class SubscriptionTrafficTests: XCTestCase {
    func testMeterTracksBothCounters() throws {
        let header = "Download= 57541824348; UPLOAD = 1073741824 ; total=107374182400; expire=1800000000"
        let usage = SubscriptionTraffic(header:header)
        XCTAssertEqual(usage.caption, "54,59 из 100 ГБ")
        XCTAssertEqual(usage.usedCaption, "54,59 ГБ")
        XCTAssertEqual(try XCTUnwrap(usage.fraction),0.5459,accuracy:0.0001)
        XCTAssertEqual(usage.expiry?.timeIntervalSince1970,1800000000)
    }

    func testUnknownAndUnlimitedAreDistinct() {
        let unlimited = SubscriptionTraffic(header:"upload=0; download=0; total=0")
        XCTAssertNil(unlimited.fraction)
        XCTAssertEqual(unlimited.caption,"0 ГБ · без лимита")
        XCTAssertNil(SubscriptionTraffic(header:nil).caption)
        XCTAssertNil(SubscriptionTraffic(header:"total=1073741824; upload=unknown").fraction)
        XCTAssertNil(SubscriptionTraffic(header:"upload=1; download=18446744073709551615").usedGB)
        XCTAssertNil(SubscriptionTraffic(header:"expire=0; total=-3; download=bad").expiry)
    }

    func testOverageAndZero() {
        let full = SubscriptionTraffic(header:"upload=0; download=3221225472; total=2147483648")
        XCTAssertEqual(full.fraction,1)
        XCTAssertEqual(full.caption,"3 из 2 ГБ")
        XCTAssertEqual(SubscriptionTraffic(header:"upload=0; download=0; total=20").fraction,0)
    }

    func testMembershipFallback() throws {
        let plan = try Cabinet.decode(Cabinet.Membership.self,
            Data(#"{"id":7,"traffic_used_gb":4.5,"traffic_limit_gb":10}"#.utf8))
        XCTAssertEqual(SubscriptionTraffic(header:nil,membership:plan).caption,"4,5 из 10 ГБ")
        XCTAssertEqual(SubscriptionTraffic(header:"upload=0; download=0; total=0",membership:plan).caption,"0 ГБ · без лимита")
    }
}
