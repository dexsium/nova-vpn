import Foundation
import XCTest
import NovaCore

final class TopUpTests:XCTestCase {
    private func parse(_ raw:String) throws -> Cabinet.PaymentMethod {
        try Cabinet.decode(Cabinet.PaymentMethod.self,Data(raw.utf8))
    }

    func testSBPIsSelectedByNameEvenWhenCardIsFirst() throws {
        let method = try parse(#"{"id":"gateway","name":"СБП","min_amount_kopeks":100,"max_amount_kopeks":100000000,"is_available":true,"options":[{"id":"card","name":"Карта"},{"id":7,"name":"СБП (QR)"}]}"#)
        XCTAssertEqual(method.defaultOptionID,"7")
        let request = try XCTUnwrap(Cabinet.TopUpRequest(method:method,amount:"150",option:method.defaultOptionID,email:" test@example.test "))
        XCTAssertEqual(request.path,"balance/topup")
        XCTAssertEqual(request.body["amount_kopeks"] as? Int,15000)
        XCTAssertEqual(request.body["payment_method"] as? String,"gateway")
        XCTAssertEqual(request.body["payment_option"] as? String,"7")
        XCTAssertEqual(request.body["customer_email"] as? String,"test@example.test")
        XCTAssertNil(Cabinet.TopUpRequest(method:method,amount:"150",option:"unknown",email:""))
        XCTAssertNil(Cabinet.TopUpRequest(method:method,amount:"150",option:"7",email:"bad address"))
        let changed = try XCTUnwrap(Cabinet.TopUpRequest(method:method,amount:"150",option:"card",email:" "))
        XCTAssertEqual(changed.body["payment_option"] as? String,"card")
        XCTAssertNil(changed.body["customer_email"])
    }

    func testSBPOptionIDAndDirectPayment() throws {
        let method = try parse(#"{"id":"gateway_sbp","name":"Система быстрых платежей","min_amount_kopeks":100,"max_amount_kopeks":100000,"is_available":true,"options":[{"id":"sbp","name":"Оплата по QR"}]}"#)
        XCTAssertEqual(method.defaultOptionID,"sbp")
        let direct = try parse(#"{"id":"sbp","name":"СБП","min_amount_kopeks":100,"max_amount_kopeks":100000,"is_available":true}"#)
        let request = try XCTUnwrap(Cabinet.TopUpRequest(method:direct,amount:"1",option:direct.defaultOptionID,email:""))
        XCTAssertEqual(request.body["payment_method"] as? String,"sbp")
        XCTAssertNil(request.body["payment_option"])
    }

    func testNeverGuessesAnUnrelatedPaymentOption() throws {
        let method = try parse(#"{"id":"gateway","name":"СБП","min_amount_kopeks":100,"max_amount_kopeks":10000,"is_available":true,"options":[{"id":"card","name":"Карта"}]}"#)
        XCTAssertEqual(method.defaultOptionID,"")
        XCTAssertNil(Cabinet.TopUpRequest(method:method,amount:"10",option:method.defaultOptionID,email:""))
    }

    func testStarsOnlySendsAmount() throws {
        let method = try parse(#"{"id":"telegram_stars","name":"Stars","min_amount_kopeks":100,"max_amount_kopeks":1000000,"is_available":true,"options":[{"id":"sbp"}]}"#)
        XCTAssertEqual(method.defaultOptionID,"")
        XCTAssertTrue(method.paymentOptions.isEmpty)
        let request = try XCTUnwrap(Cabinet.TopUpRequest(method:method,amount:"10 000",option:"sbp",email:"user@example.test"))
        XCTAssertEqual(request.path,"balance/stars-invoice")
        XCTAssertEqual(request.body.count,1)
        XCTAssertEqual(request.body["amount_kopeks"] as? Int,1_000_000)
        XCTAssertNil(method.kopeks(for:"10 001"))
    }

    func testWholeRubleBoundsAndAvailability() throws {
        let method = try parse(#"{"id":"sbp","name":"СБП","min_amount_kopeks":101,"max_amount_kopeks":1099,"is_available":true}"#)
        XCTAssertEqual(method.kopeks(for:"2"),200)
        XCTAssertEqual(method.kopeks(for:"10"),1000)
        for amount in ["","0","1","-2","11","2,50","1.5","9e1",String(repeating:"9",count:50)] {
            XCTAssertNil(method.kopeks(for:amount))
        }
        let off = try parse(#"{"id":"sbp","name":"СБП","min_amount_kopeks":100,"max_amount_kopeks":10000,"is_available":false}"#)
        XCTAssertNil(off.kopeks(for:"10"))
    }
}
