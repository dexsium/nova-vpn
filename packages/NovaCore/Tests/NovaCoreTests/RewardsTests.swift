import Foundation
import XCTest
import NovaCore

final class RewardsTests:XCTestCase {
    func testPaymentStatusIsNotSubscriptionPresence() throws {
        let response = try Cabinet.decode(Cabinet.ReferralPage.self,Data(#"""
        {"page":1,"pages":1,"total":3,"items":[
        {"id":1,"first_name":"Имя","username":"user","has_subscription":true,"has_paid":false},
        {"id":2,"username":"@second","has_subscription":false,"has_paid":true},
        {"id":3,"has_subscription":true}]}
        """#.utf8))
        XCTAssertEqual(response.items.map(\.paymentStatus),["Ожидает оплаты","Оплачено","Статус неизвестен"])
        XCTAssertEqual(response.items.map(\.displayName),["Имя","@second","Пользователь №3"])
    }

    func testUpdatedPaymentAcrossPages() throws {
        var list = Cabinet.ReferralList()
        let first = try Cabinet.decode(Cabinet.ReferralPage.self,Data(#"{"page":1,"pages":2,"total":2,"items":[{"id":7,"has_paid":false}]}"#.utf8))
        let second = try Cabinet.decode(Cabinet.ReferralPage.self,Data(#"{"page":2,"pages":2,"total":2,"items":[{"id":7,"has_paid":true},{"id":9}]}"#.utf8))
        list.receive(first)
        XCTAssertTrue(list.hasMore)
        list.receive(second)
        XCTAssertFalse(list.hasMore)
        XCTAssertEqual(list.items.map(\.id),[7,9])
        XCTAssertEqual(list.items.first?.hasPaid,true)
        list.receive(first)
        XCTAssertEqual(list.items.count,1)
    }

    func testPersonalCommissionAndTiers() throws {
        let info = try Cabinet.decode(Cabinet.Referral.self,Data(#"{"commission_percent":15,"total_earnings_kopeks":1250,"total_earnings_days":2}"#.utf8))
        let terms = try Cabinet.decode(Cabinet.ReferralTerms.self,Data(#"{"commission_percent":10,"minimum_topup_kopeks":5000,"recurring_commission_tiers":"10:20,0:15,bad"}"#.utf8))
        XCTAssertEqual(info.totalEarningsKopeks,1250)
        XCTAssertEqual(info.totalEarningsDays,2)
        XCTAssertEqual(terms.minimumTopupKopeks,5000)
        XCTAssertEqual(terms.rate(summary:info),15)
        XCTAssertEqual(terms.recurringTiers.map(\.percent),[15,20])
    }

    func testLevelsDoNotShowLegacyRate() throws {
        let info = try Cabinet.decode(Cabinet.Referral.self,Data(#"{"commission_percent":15}"#.utf8))
        let terms = try Cabinet.decode(Cabinet.ReferralTerms.self,Data(#"{"scheme":"levels","commission_percent":10,"level_descriptions":["Бонус днями"]}"#.utf8))
        XCTAssertNil(terms.rate(summary:info))
        XCTAssertEqual(terms.levelDescriptions,["Бонус днями"])
    }

    func testPromoTargetAndSuccess() throws {
        let required = try Cabinet.decode(Cabinet.PromoResponse.self,Data(#"{"success":false,"error":"select_subscription","eligible_subscriptions":[{"id":7,"tariff_name":"Тариф"}]}"#.utf8))
        XCTAssertFalse(required.success)
        XCTAssertEqual(required.eligibleSubscriptions?.first?.id,7)
        let success = try Cabinet.decode(Cabinet.PromoResponse.self,Data(#"{"success":true,"bonus_description":"Бонус"}"#.utf8))
        XCTAssertEqual(success.bonusDescription,"Бонус")
    }
}

final class ProfileAccessTests:XCTestCase {
    func testFaceIDReplyBeforeSceneActivation() throws {
        for authorized in [true,false] {
            var state = ProfileAccess(enabled:true)
            let ticket = try XCTUnwrap(state.begin())
            XCTAssertFalse(state.confirmUnlock(ticket,active:false))
            XCTAssertEqual(state.screen(authorized:authorized),.locked)
            XCTAssertFalse(state.wantsAutomaticUnlock)
            XCTAssertTrue(state.resumeUnlock())
            XCTAssertEqual(state.screen(authorized:authorized),authorized ? .account : .signIn)
            XCTAssertFalse(state.resumeUnlock())
            XCTAssertFalse(state.verifying)
        }
    }

    func testActivationBeforeFaceIDReplyAndColdSessionRestore() throws {
        var state = ProfileAccess(enabled:true)
        let ticket = try XCTUnwrap(state.begin())
        XCTAssertFalse(state.resumeUnlock())
        XCTAssertTrue(state.confirmUnlock(ticket,active:true))
        XCTAssertEqual(state.screen(authorized:false),.signIn)
        XCTAssertEqual(state.screen(authorized:true),.account)
        XCTAssertFalse(state.resumeUnlock())
        state.background()
        XCTAssertEqual(state.screen(authorized:true),.locked)
    }

    func testDeferredFaceIDReplyCannotSurviveLeavingOrBackgrounding() throws {
        for background in [true,false] {
            var state = ProfileAccess(enabled:true)
            let ticket = try XCTUnwrap(state.begin())
            XCTAssertFalse(state.confirmUnlock(ticket,active:false))
            if background {state.background()} else {state.leaveProfile()}
            let next = try XCTUnwrap(state.begin())
            XCTAssertFalse(state.resumeUnlock())
            XCTAssertFalse(state.confirmUnlock(ticket,active:true))
            XCTAssertEqual(state.screen(authorized:true),.locked)
            XCTAssertTrue(state.confirmUnlock(next,active:true))
        }
    }

    func testOneAutomaticAttemptPerProfileVisit() throws {
        var state = ProfileAccess(enabled:true)
        XCTAssertTrue(state.wantsAutomaticUnlock)
        let first = try XCTUnwrap(state.begin())
        XCTAssertFalse(state.wantsAutomaticUnlock)
        state.finish(first,authenticated:false)
        XCTAssertFalse(state.wantsAutomaticUnlock)
        state.leaveProfile()
        XCTAssertTrue(state.wantsAutomaticUnlock)
        let second = try XCTUnwrap(state.begin())
        state.leaveProfile()
        XCTAssertFalse(state.finish(second,authenticated:true))
        XCTAssertTrue(state.locked)
        let next = try XCTUnwrap(state.begin())
        state.finish(next,authenticated:true)
        XCTAssertFalse(state.wantsAutomaticUnlock)
        state.leaveProfile()
        XCTAssertFalse(state.wantsAutomaticUnlock)
        state.background()
        XCTAssertTrue(state.wantsAutomaticUnlock)
        XCTAssertFalse(ProfileAccess(enabled:false).wantsAutomaticUnlock)
    }
    func testCancelRetryAndUnlock() throws {
        var state = ProfileAccess(enabled:true)
        XCTAssertTrue(state.locked)
        let first = try XCTUnwrap(state.begin())
        XCTAssertNil(state.begin())
        XCTAssertFalse(state.finish(first,authenticated:false))
        XCTAssertFalse(state.verifying)
        XCTAssertTrue(state.locked)
        let next = try XCTUnwrap(state.begin())
        XCTAssertTrue(state.finish(next,authenticated:true))
        XCTAssertFalse(state.locked)
        XCTAssertFalse(state.verifying)
        XCTAssertTrue(state.enabled)
    }
    func testBackgroundRejectsLateBiometricResult() throws {
        var state = ProfileAccess(enabled:true)
        let old = try XCTUnwrap(state.begin())
        state.background()
        let fresh = try XCTUnwrap(state.begin())
        XCTAssertFalse(state.finish(old,authenticated:true))
        XCTAssertTrue(state.locked)
        XCTAssertTrue(state.verifying)
        XCTAssertTrue(state.finish(fresh,authenticated:true))
        XCTAssertFalse(state.locked)
        state.background()
        XCTAssertTrue(state.locked)
    }
    func testEnableUnlockAndDisable() throws {
        var state = ProfileAccess(enabled:false)
        let enable = try XCTUnwrap(state.begin())
        XCTAssertTrue(state.finish(enable,authenticated:true))
        XCTAssertTrue(state.enabled)
        XCTAssertFalse(state.locked)
        state.background()
        XCTAssertTrue(state.locked)
        let unlock = try XCTUnwrap(state.begin())
        state.finish(unlock,authenticated:true)
        let disable = try XCTUnwrap(state.begin())
        state.finish(disable,authenticated:true)
        state.background()
        XCTAssertFalse(state.locked)
        XCTAssertFalse(state.enabled)
    }
}
