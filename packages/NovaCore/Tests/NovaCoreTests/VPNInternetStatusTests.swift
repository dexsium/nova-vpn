import XCTest
@testable import NovaCore

final class VPNInternetStatusTests: XCTestCase {
    func testBytesAndLegacyReplyNeverConfirmInternet() {
        let samples: [[UInt64]] = [[], [1234, 4096], [1234, 4096, 1], [.max, .max, 99]]
        for stats in samples {
            XCTAssertEqual(VPNInternetStatus(stats: stats, age: 0), .unconfirmed)
        }
    }

    func testOnlyFreshDualSuccessConfirmsInternet() {
        XCTAssertEqual(VPNInternetStatus(stats: [0, 0, 0], age: 0), .checking)
        XCTAssertEqual(VPNInternetStatus(stats: [0, 0, 2], age: 0), .partial)
        XCTAssertEqual(VPNInternetStatus(stats: [0, 0, 3], age: 0.1), .verified)
        XCTAssertEqual(VPNInternetStatus(stats: [0, 0, 3], age: 5), .unconfirmed)
    }
}
