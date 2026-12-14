import Foundation
import XCTest
import NovaCore

final class PaymentStatusTests: XCTestCase {
    private func reference(_ json: String, method: String = "platega") throws -> Cabinet.PaymentReference? {
        let payment = try Cabinet.decode(Cabinet.Payment.self, Data(json.utf8))
        return Cabinet.PaymentReference(payment: payment, owner: 77, method: method, requested: 1000)
    }

    private func record(id: Int = 42, identifier: String = "tx-abc", amount: Int = 1000,
                        user: Int = 77, method: String = "platega", status: String = "confirmed",
                        paid: Bool = true, test: Bool = false) throws -> Cabinet.PaymentRecord {
        let data = try JSONSerialization.data(withJSONObject: [
            "id": id, "identifier": identifier, "amount_kopeks": amount, "user_id": user,
            "method": method, "status": status, "is_paid": paid, "is_test": test
        ] as [String: Any])
        return try Cabinet.decode(Cabinet.PaymentRecord.self, data)
    }

    func testProviderReferenceRequiresExactMatch() throws {
        let ref = try XCTUnwrap(reference(#"{"payment_id":"tx-abc","amount_kopeks":1000}"#))
        XCTAssertNil(ref.directID)
        XCTAssertEqual(ref.path(42), "balance/pending-payments/platega/42")
        XCTAssertEqual(ref.state(try record(), expectedID: 42), .paid)
        XCTAssertNil(ref.state(try record(identifier: "another"), expectedID: 42))
        XCTAssertNil(ref.state(try record(amount: 2000), expectedID: 42))
        XCTAssertNil(ref.state(try record(user: 78), expectedID: 42))
        XCTAssertNil(ref.state(try record(method: "card"), expectedID: 42))
        XCTAssertNil(ref.state(try record(id: 43), expectedID: 42))
    }

    func testProviderFlagsAndTerminalStatuses() throws {
        for json in [#"{"payment_id":42}"#, #"{"payment_id":"42"}"#] {
            let ref = try XCTUnwrap(reference(json))
            XCTAssertEqual(ref.directID, 42)
            XCTAssertNil(ref.state(try record(id: 43), expectedID: 43))
            XCTAssertEqual(ref.state(try record(paid: false), expectedID: 42), .pending)
            XCTAssertEqual(ref.state(try record(test: true), expectedID: 42), .test)
            XCTAssertEqual(ref.state(try record(status: "EXPIRED", paid: false), expectedID: 42), .expired)
            XCTAssertEqual(ref.state(try record(status: "CANCELLED", paid: false), expectedID: 42), .cancelled)
            XCTAssertEqual(ref.state(try record(status: "declined", paid: false), expectedID: 42), .failed)
            XCTAssertEqual(ref.state(try record(status: "refunded"), expectedID: 42), .refunded)
        }
    }

    func testNoGuessByAmountOrInvoiceURL() throws {
        XCTAssertNil(try reference(#"{"payment_id":"pending"}"#))
        XCTAssertNil(try reference(#"{"payment_id":42,"amount_kopeks":900}"#))
        XCTAssertNil(try reference(#"{"payment_id":42}"#, method: "../other"))
        XCTAssertNil(try reference(#"{"invoice_url":"https://example.test/bill","amount_kopeks":1050}"#, method:"telegram_stars"))
    }
}
