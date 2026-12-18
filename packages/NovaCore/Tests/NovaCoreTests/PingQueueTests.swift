import XCTest
import NovaCore

final class PingQueueTests: XCTestCase {
    func testIndependentCancellationAndLateReply() throws {
        var queue = PingQueue<String>()
        let a = UUID(), b = UUID()
        queue.enqueue(a, "old")
        queue.enqueue(b, "other")
        queue.enqueue(b, "duplicate")
        let old = try XCTUnwrap(queue.take())
        let other = try XCTUnwrap(queue.take())
        XCTAssertNil(queue.take())
        queue.cancel([a])
        XCTAssertEqual(queue.ids, [b])
        queue.enqueue(a, "new")
        let replacement = try XCTUnwrap(queue.take())
        XCTAssertFalse(queue.finish(old))
        XCTAssertTrue(queue.finish(other))
        XCTAssertEqual(queue.ids, [a])
        XCTAssertTrue(queue.finish(replacement))
        XCTAssertTrue(queue.ids.isEmpty)
    }

    func testManualSlotAndStoppingSubscription() throws {
        var queue = PingQueue<Int>()
        let batch = (0..<6).map { _ in UUID() }
        for id in batch { queue.enqueue(id, 1, deadline: 45) }
        for _ in 0..<5 { XCTAssertNotNil(queue.take()) }
        XCTAssertNil(queue.take())
        let manual = UUID(), another = UUID()
        queue.enqueue(manual, 2)
        queue.enqueue(another, 3)
        let first = try XCTUnwrap(queue.take())
        XCTAssertEqual(first.id, manual)
        XCTAssertNil(queue.take())
        XCTAssertEqual(queue.batchIDs, Set(batch))
        queue.cancel(queue.batchIDs)
        XCTAssertTrue(queue.batchIDs.isEmpty)
        XCTAssertEqual(queue.ids, [manual, another])
        let second = try XCTUnwrap(queue.take())
        XCTAssertEqual(second.id, another)
        XCTAssertTrue(queue.finish(first))
        XCTAssertTrue(queue.finish(second))
        XCTAssertTrue(queue.ids.isEmpty)
        XCTAssertNil(queue.take())
    }

    func testBatchExpiresWithoutCancellingActiveOrManualChecks() throws {
        var queue = PingQueue<Int>()
        let active = UUID(), expired = UUID(), later = UUID(), manual = UUID()
        queue.enqueue(active, 1, deadline: 45)
        let first = try XCTUnwrap(queue.take())
        queue.enqueue(expired, 2, deadline: 45)
        queue.enqueue(later, 3, deadline: 55)
        queue.enqueue(manual, 4)
        XCTAssertFalse(queue.dropExpired(at: 44))
        XCTAssertTrue(queue.dropExpired(at: 45))
        XCTAssertEqual(queue.ids, [active, later, manual])
        XCTAssertEqual(queue.batchIDs, [active, later])
        XCTAssertEqual(queue.take()?.id, manual)
        XCTAssertEqual(queue.take()?.id, later)
        XCTAssertTrue(queue.finish(first))
    }
}
