import Foundation
import XCTest
import NovaCore

final class CabinetTests:XCTestCase {
    private func parse<T:Decodable>(_ type:T.Type,_ json:String) throws -> T {
        try Cabinet.decode(type,Data(json.utf8))
    }
    func testTelegramLink() throws {
        let c = try parse(Cabinet.Challenge.self,#"{"token":"test_123","bot_username":"example_bot","expires_in":300}"#)
        XCTAssertEqual(c.link?.absoluteString,"https://t.me/example_bot?start=webauth_test_123")
        for (bot,token,seconds) in [("../","abcdef",30),("example_bot","abcdef&bad",30),("example_bot","abcdef",0)] {
            let input = #"{"token":"\#(token)","bot_username":"\#(bot)","expires_in":\#(seconds)}"#
            XCTAssertNil(try parse(Cabinet.Challenge.self,input).link)
        }
    }
    func testSessionAndProfile() throws {
        let pair = try parse(Cabinet.Tokens.self,#"{"access_token":"a","refresh_token":"b","expires_in":900}"#)
        XCTAssertEqual(try JSONDecoder().decode(Cabinet.Tokens.self,from:JSONEncoder().encode(pair)).refreshToken,"b")
        let user = try parse(Cabinet.User.self,#"{"id":7,"first_name":"Тест","telegram_id":9000000000,"balance_kopeks":1250}"#)
        XCTAssertEqual(user.name,"Тест")
        XCTAssertEqual(user.telegramId,9_000_000_000)
        XCTAssertEqual(user.balanceKopeks,1250)
    }
    func testSingleAndMultiple() throws {
        let single = try parse(Cabinet.Memberships.self,#"{"has_subscription":true,"subscription":{"id":4,"is_active":true,"subscription_url":"https://example.org/","traffic_used_gb":1.5}}"#)
        XCTAssertEqual(single.subscriptions.first?.link?.host,"example.org")
        XCTAssertEqual(single.subscriptions.first?.trafficUsedGb,1.5)
        let many = try parse(Cabinet.Memberships.self,#"{"multi_tariff_enabled":true,"subscriptions":[{"id":1,"status":"active"},{"id":2,"status":"trial"}]}"#)
        XCTAssertTrue(many.multi)
        XCTAssertEqual(many.subscriptions.filter(\.active).count,2)
        XCTAssertTrue(try parse(Cabinet.Memberships.self,#"{"has_subscription":false,"subscription":null}"#).subscriptions.isEmpty)
        XCTAssertThrowsError(try parse(Cabinet.Memberships.self,"{}"))
    }
    func testNoHiddenOrExpiredLinks() throws {
        for field in ["is_expired","is_limited","is_daily_paused","hide_subscription_link"] {
            let json = #"{"id":1,"is_active":true,"subscription_url":"https://example.org/","\#(field)":true}"#
            XCTAssertNil(try parse(Cabinet.Membership.self,json).link)
        }
        XCTAssertNil(try parse(Cabinet.Connection.self,#"{"subscription_url":"https://example.org/","hide_link":true}"#).link)
        for link in ["http://example.org","file:///tmp","https://u@example.org","//example.org","javascript:void(0)"] {
            XCTAssertNil(Cabinet.secureURL(link))
        }
        XCTAssertNil(try parse(Cabinet.Device.self,#"{"hwid":"../x"}"#).escapedID)
    }
    func testCheckout() throws {
        let method = try parse(Cabinet.PaymentMethod.self,#"{"id":"test","name":"Test","min_amount_kopeks":100,"max_amount_kopeks":100000,"is_available":true,"options":[{"id":2,"name":"Two"},{"id":"card"}]}"#)
        XCTAssertEqual(method.options?.map(\.id),["2","card"])
        XCTAssertEqual(try parse(Cabinet.Quote.self,#"{"upgrade_cost_kopeks":0,"can_switch":true}"#).price,0)
        XCTAssertEqual(try parse(Cabinet.Quote.self,#"{"total_kopeks":1259,"balance_kopeks":4500}"#).price,1259)
        XCTAssertNil(try parse(Cabinet.Payment.self,#"{"payment_url":"http://example.org"}"#).link)
    }
}
