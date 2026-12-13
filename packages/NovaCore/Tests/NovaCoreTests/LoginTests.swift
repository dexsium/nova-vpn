import Foundation
import XCTest
import NovaCore

final class LoginTests: XCTestCase {
    func testRegistrationPromptKeepsAnotherLoginAvailable() throws {
        let challenge = try Cabinet.decode(Cabinet.Challenge.self,
            Data(#"{"token":"new_account_ticket","bot_username":"example_bot","expires_in":300}"#.utf8))
        let ticket = try Cabinet.PendingLogin(challenge)
        let saved = try JSONEncoder().encode(ticket)
        let stage = Cabinet.LoginStage.pending(try JSONDecoder().decode(Cabinet.PendingLogin.self,from:saved))
        // Registration and a late confirmation both leave the same pending response.
        for _ in 0..<3 {
            guard case .pending = try Cabinet.LoginReply.parse(status:202,data:Data()) else {return XCTFail()}
            XCTAssertTrue(stage.canStart)
            XCTAssertTrue(stage.inProgress)
            XCTAssertEqual(stage.ticket?.token, ticket.token)
        }
    }

    func testOnlyOpeningPreventsAnotherTap() {
        let idle = Cabinet.LoginStage.idle
        XCTAssertTrue(idle.canStart)
        XCTAssertFalse(idle.inProgress)
        XCTAssertNil(idle.ticket)
        let opening = Cabinet.LoginStage.opening
        XCTAssertFalse(opening.canStart)
        XCTAssertTrue(opening.inProgress)
        XCTAssertNil(opening.ticket)
    }

    func testResumeAfterTelegramAndRelaunch() throws {
        let start = Date(timeIntervalSince1970: 10000)
        let ticket = try Cabinet.decode(Cabinet.Challenge.self,
             Data(#"{"token":"temporary_login_sample","expires_in":300,"bot_username":"example_bot"}"#.utf8))
        let first = try Cabinet.PendingLogin(ticket, now:start)
        let saved = try JSONEncoder().encode(first)
        let resumed = try JSONDecoder().decode(Cabinet.PendingLogin.self, from:saved)
        XCTAssertEqual(resumed.token, ticket.token)
        XCTAssertTrue(resumed.isValid(at:start.addingTimeInterval(301)))
        XCTAssertFalse(resumed.isValid(at:start.addingTimeInterval(420)))
    }

    func testPendingThenNetworkErrorThenConfirmation() throws {
        let data = Data(#"{"detail":"Waiting for confirmation"}"#.utf8)
        guard case .pending = try Cabinet.LoginReply.parse(status:202,data:data),
              case .retry = try Cabinet.LoginReply.parse(status:503,data:Data()),
              case .throttled = try Cabinet.LoginReply.parse(status:429,data:Data()),
              case .expired = try Cabinet.LoginReply.parse(status:410,data:data)
        else { return XCTFail("Incorrect status") }
        let ok = Data(#"{"access_token":"a","refresh_token":"b","expires_in":900,"user":{"id":21,"telegram_id":9000000000,"first_name":"Тест","balance_kopeks":1200}}"#.utf8)
        guard case .success(let result) = try Cabinet.LoginReply.parse(status:200,data:ok) else {return XCTFail()}
        XCTAssertEqual(result.profile?.name, "Тест")
        XCTAssertEqual(result.tokens.expiresIn, 900)
        let stored = try JSONEncoder().encode(result.tokens)
        XCTAssertEqual(try JSONDecoder().decode(Cabinet.Tokens.self,from:stored).refreshToken,"b")
    }

    func testRequireSessionEvenIfServerProvidesUser() throws {
        for json in [#"{"user":{"id":1}}"#,
                     #"{"access_token":"","refresh_token":"b","expires_in":900}"#,
                     #"{"access_token":"a","refresh_token":"b","expires_in":0}"#] {
            XCTAssertThrowsError(try Cabinet.LoginReply.parse(status:200,data:Data(json.utf8)))
        }
        let ok = Data(#"{"access_token":"a","refresh_token":"b","expires_in":900,"user":{}}"#.utf8)
        guard case .success(let result) = try Cabinet.LoginReply.parse(status:200,data:ok) else {return XCTFail()}
        XCTAssertNil(result.profile)
        XCTAssertEqual(result.tokens.accessToken, "a")
    }
}
