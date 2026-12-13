import Foundation
import XCTest
import NovaCore

final class TransactionHistoryTests:XCTestCase {
    private func page(_ json:String) throws -> Cabinet.Transactions {
        try Cabinet.decode(Cabinet.Transactions.self,Data(json.utf8))
    }
    private let utc = TimeZone(secondsFromGMT:0)!

    func testLocalMonthBoundariesAndMissingDates() throws {
        let response = try page(#"""
        {"pages":1,"items":[
            {"id":1,"amount_kopeks":500,"created_at":"2025-12-31T23:59:59.125Z"},
            {"id":2,"amount_kopeks":500,"created_at":"2025-12-31T16:30:00+00:00"},
            {"id":3,"amount_kopeks":0},
            {"id":4,"amount_kopeks":50,"created_at":"2025-01-03"},
            {"id":5,"amount_kopeks":0,"created_at":"invalid"}
        ]}
        """#)
        var history = TransactionHistory()
        history.receive(response,page:1,timeZone:try XCTUnwrap(TimeZone(secondsFromGMT:21600)))
        XCTAssertEqual(history.months.map(\.title),["Январь 2026","Декабрь 2025","Январь 2025","Без даты"])
        XCTAssertEqual(history.months.last?.rows.map(\.id),[3,5])
        XCTAssertFalse(history.hasMore)
    }

    func testPagesMergeAndPullToRefreshReplacesOlderRows() throws {
        let first = try page(#"""
        {"pages":2,"items":[
            {"id":7,"amount_kopeks":1,"created_at":"2026-03-02","is_completed":false},
            {"id":8,"amount_kopeks":200,"created_at":"2026-03-03"}
        ]}
        """#)
        let next = try page(#"""
        {"pages":2,"items":[
            {"id":7,"amount_kopeks":1,"created_at":"2026-03-02","is_completed":true},
            {"id":6,"amount_kopeks":500,"created_at":"2026-03-01"},
            {"id":5,"amount_kopeks":0,"created_at":"2026-02-28"}
        ]}
        """#)
        var history = TransactionHistory()
        history.receive(first,page:1,timeZone:utc)
        XCTAssertTrue(history.hasMore)
        XCTAssertEqual(history.months.first?.rows.last?.incomplete,true)
        history.receive(next,page:2,timeZone:utc)
        XCTAssertEqual(history.months.map(\.id),[202603,202602])
        let march = try XCTUnwrap(history.months.first)
        XCTAssertEqual(march.rows.map(\.id),[8,7,6])
        XCTAssertFalse(march.rows.contains(where:{$0.incomplete}))
        XCTAssertFalse(history.hasMore)
        history.receive(try page(#"{"pages":0,"items":[]}"#),page:1,timeZone:utc)
        XCTAssertTrue(history.months.isEmpty)
        XCTAssertFalse(history.hasMore)
    }

    func testMoneyKeepsServerSignAndKopeks() throws {
        var history = TransactionHistory()
        history.receive(try page(#"""
        {"pages":1,"items":[
            {"id":1,"type":"subscription","amount_kopeks":1200},
            {"id":2,"type":"deposit","amount_kopeks":-14450},
            {"id":3,"amount_kopeks":0},
            {"id":4,"amount_kopeks":5},
            {"id":5,"amount_kopeks":-101,"is_completed":false}
        ]}
        """#),page:1,timeZone:utc)
        let rows = try XCTUnwrap(history.months.first?.rows)
        XCTAssertEqual(rows.map(\.amount),["+12","−144,5","0","+0,05","−1,01"].map {$0 + "\u{00a0}₽"})
        XCTAssertEqual(rows.last?.detail,"Не завершена")
    }

    func testDescriptionsAndPaymentMethods() throws {
        var history = TransactionHistory()
        history.receive(try page(#"""
        {"pages":1,"items":[
            {"id":1,"description":"Комиссия 3% за пополнение клиента","amount_kopeks":123},
            {"id":2,"description":"Пополнение через Platega · СБП (QR)","payment_method":"platega","amount_kopeks":100},
            {"id":3,"description":"Бонус за первое пополнение","amount_kopeks":500},
            {"id":4,"description":"Смена тарифа администратором: Пример","amount_kopeks":0},
            {"id":5,"description":"Тариф «Тест» на 30 дней","amount_kopeks":-1200}
        ]}
        """#),page:1,timeZone:utc)
        let rows = try XCTUnwrap(history.months.first?.rows)
        XCTAssertEqual(rows.map(\.kind),[.commission,.topUp,.bonus,.planChange,.plan])
        XCTAssertEqual(rows.map(\.title),["Комиссия 3%","Пополнение","Бонус за первое пополнение","Смена тарифа администратором","Тариф «Тест»"])
        XCTAssertEqual(rows.map(\.detail),["Пополнение клиента","Platega · СБП (QR)","","Пример","30 дней"])
    }
}
