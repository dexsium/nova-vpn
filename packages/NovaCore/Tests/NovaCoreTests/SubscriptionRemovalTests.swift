import XCTest
@testable import NovaCore

final class SubscriptionRemovalTests: XCTestCase {
    let a = UUID(), b = UUID(), first = UUID(), second = UUID()
    func testOtherRunningSubscriptionIsUntouched() {
        let plan = SubscriptionRemovalPlan(subscription:a,nodes:[first],selected:first,installed:second,
                                           runningSubscription:b,active:true)
        XCTAssertFalse(plan.stopTunnel)
        XCTAssertFalse(plan.removeConfiguration)
        XCTAssertTrue(plan.clearSelection)
    }
    func testCurrentSubscriptionMustStopBeforeRemoval() {
        let plan = SubscriptionRemovalPlan(subscription:a,nodes:[first],selected:first,installed:first,
                                           runningSubscription:a,active:true)
        XCTAssertTrue(plan.stopTunnel)
        XCTAssertTrue(plan.removeConfiguration)
        XCTAssertTrue(plan.clearSelection)
    }
    func testRunningSnapshotSurvivesASelectionChange() {
        let plan = SubscriptionRemovalPlan(subscription:a,nodes:[first],selected:second,installed:first,
                                           runningSubscription:a,active:true)
        XCTAssertTrue(plan.stopTunnel)
        XCTAssertFalse(plan.clearSelection)
    }
    func testInactiveUninstalledSubscriptionPreservesAnotherConfiguration() {
        let plan = SubscriptionRemovalPlan(subscription:a,nodes:[first],selected:second,installed:second,
                                           runningSubscription:nil,active:false)
        XCTAssertFalse(plan.stopTunnel)
        XCTAssertFalse(plan.removeConfiguration)
        XCTAssertFalse(plan.clearSelection)
    }
    func testDisconnectedInstalledSubscriptionRemovesItsConfiguration() {
        let plan = SubscriptionRemovalPlan(subscription:a,nodes:[first],selected:second,installed:first,
                                           runningSubscription:nil,active:false)
        XCTAssertFalse(plan.stopTunnel)
        XCTAssertTrue(plan.removeConfiguration)
    }
    func testMissingSnapshotFallsBackToInstalledServer() {
        let plan = SubscriptionRemovalPlan(subscription:a,nodes:[first],selected:second,installed:first,
                                           runningSubscription:nil,active:true)
        XCTAssertTrue(plan.stopTunnel)
    }
    func testAuthoritativeOtherSnapshotPreservesRunningConfiguration() {
        let plan = SubscriptionRemovalPlan(subscription:a,nodes:[first],selected:first,installed:first,
                                           runningSubscription:b,active:true)
        XCTAssertFalse(plan.stopTunnel)
        XCTAssertFalse(plan.removeConfiguration)
    }
}
