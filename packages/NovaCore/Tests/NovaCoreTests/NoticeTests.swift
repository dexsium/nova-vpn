import XCTest
@testable import NovaCore

final class NoticeTests:XCTestCase {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    var calendar:Calendar {
        var c = Calendar(identifier:.gregorian)
        c.timeZone = TimeZone(secondsFromGMT:0)!
        return c
    }
    func testRenewalAndRemoval() throws {
        let start = now.addingTimeInterval(10*86400)
        let first = RenewalReminder.scheduled(["plan":start],now:now,calendar:calendar)
        XCTAssertEqual(first.map(\.days),[7,3,1])
        XCTAssertEqual(first.map(\.fire),[3,7,9].map{now.addingTimeInterval(Double($0)*86400)})
        let renewal = RenewalReminder.scheduled(["plan":start.addingTimeInterval(86400)],now:now,calendar:calendar)
        XCTAssertEqual(first.map(\.id),renewal.map(\.id))
        XCTAssertNotEqual(first,renewal)
        XCTAssertTrue(RenewalReminder.scheduled([:],now:now,calendar:calendar).isEmpty)
    }

    func testPastDatesAndSeparateSubscriptions() {
        let dates = ["a":now.addingTimeInterval(2*86400),"b":now.addingTimeInterval(3*86400),"expired":now]
        let result = RenewalReminder.scheduled(dates,now:now,calendar:calendar)
        XCTAssertEqual(result.map(\.days),[1,1])
        XCTAssertEqual(Set(result.map(\.id)).count,2)
        XCTAssertNil(RenewalReminder.parse("not a date"))
        XCTAssertEqual(RenewalReminder.parse("2026-03-04T06:00:00+06:00"),RenewalReminder.parse("2026-03-04T00:00:00.000Z"))
        XCTAssertNotNil(RenewalReminder.parse("2026-03-04T00:00:00.000Z"))
    }

    func testInboxDoesNotRepeatOrMarkNewReplyAsRead() throws {
        let page = try Cabinet.decode(Cabinet.TicketEvents.self,Data(#"""
        {"unread_count":3,"items":[
         {"id":41,"ticket_id":2,"notification_type":"admin_reply","is_read":false,"message":"private"},
         {"id":42,"ticket_id":2,"notification_type":"admin_reply","is_read":false},
         {"id":44,"ticket_id":7,"notification_type":"admin_reply","is_read":true},
         {"id":47,"ticket_id":9,"notification_type":"ticket_closed","is_read":false}
        ]}
        """#.utf8))
        XCTAssertTrue(page.items[0].isReply)
        XCTAssertFalse(page.items[3].isReply)
        var inbox = SupportInbox()
        XCTAssertEqual(inbox.update([page.items[0]]),[2])
        let data = try JSONEncoder().encode(inbox)
        XCTAssertFalse(String(decoding:data,as:UTF8.self).contains("private"))
        inbox = try JSONDecoder().decode(SupportInbox.self,from:data)
        XCTAssertEqual(inbox.update(page.items),[2,9])
        XCTAssertTrue(inbox.update(page.items).isEmpty)
        inbox.acknowledge([41],ticket:2)
        XCTAssertEqual(inbox.unread[2],[42])
        XCTAssertNil(inbox.unread[7])
        XCTAssertTrue(inbox.update([]).isEmpty)
        XCTAssertTrue(inbox.unread.isEmpty)
    }

    func testServerIdentityOnRefreshAndKeyRotation() async throws {
        var record = try await Subscription.load("trojan://a@one.test:443#Name")
        let current = try XCTUnwrap(record.snapshot.nodes.first?.id)
        record = try await Subscription.load("trojan://a@one.test:443#NewName",previous:record)
        XCTAssertEqual(record.snapshot.nodes.first?.id,current)
        XCTAssertEqual(record.snapshot.credentials[current],"a")
        record = try await Subscription.load("trojan://b@one.test:443#NewName",previous:record)
        XCTAssertNotEqual(record.snapshot.nodes.first?.id,current)
        XCTAssertNil(record.snapshot.credentials[current])
    }
}
