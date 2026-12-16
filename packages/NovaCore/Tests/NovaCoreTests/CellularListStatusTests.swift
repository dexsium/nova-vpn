import XCTest
@testable import NovaCore

final class CellularListStatusTests: XCTestCase {
    func testAllCombinationsOfTheFourControls() {
        let sites = ["yandex.ru", "vk.com", "google.com", "github.com"]
        for mask in 0..<16 {
            var results = [String: Bool]()
            for (index, host) in sites.enumerated() {
                results[host] = mask & (1 << index) != 0
            }
            let expected: CellularListStatus
            switch mask {
            case 0: expected = .unavailable
            case 1...3: expected = .restricted
            default: expected = .unrestricted
            }
            XCTAssertEqual(CellularListStatus(results: results), expected, "mask \(mask)")
        }
    }

    func testIncompleteSamplesCannotProduceOnOrOff() {
        XCTAssertEqual(CellularListStatus(results: [:]), .checking)
        XCTAssertEqual(CellularListStatus(results: ["yandex.ru": true, "vk.com": true, "google.com": false]), .checking)
        XCTAssertEqual(CellularListStatus(results: ["github.com": true]), .checking)
        XCTAssertEqual(CellularListStatus.unavailable.label, "БС —")
        XCTAssertEqual(CellularListStatus.restricted.label, "БС ON")
        XCTAssertEqual(CellularListStatus.unrestricted.label, "БС OFF")
    }
}
