import XCTest
@testable import NovaCore

final class ServerListingTests: XCTestCase {
    private func node(_ name: String) -> Endpoint {
        Endpoint(name:name,host:"edge.example",kind:"vless",transport:"tcp",security:"tls",
                 port:443,options:[:],authRef:UUID(),restriction:nil)
    }

    func testNamesAndSelectionSurviveGrouping() {
        let nodes = ["🇦🇹 Wi-Fi Австрия", "Wi‑Fi | 🇫🇮 Финляндия · YouTube",
                     "LTE · Казахстан", "🇩🇪 Германия | LTE", "Alter", "VPN"].map(node)
        let rows = ServerListing.rows(nodes)
        XCTAssertEqual(rows.map(\.node),nodes)
        XCTAssertEqual(rows.map(\.id),nodes.map(\.id))
        XCTAssertEqual(rows.map(\.title),["Австрия","Финляндия · YouTube","Казахстан","Германия","Alter","VPN"])
        XCTAssertEqual(rows.map(\.group),[.wifi,.wifi,.lte,.lte,.other,.other])
        XCTAssertEqual(rows[1].flag,"🇫🇮")
        XCTAssertEqual(rows[2].flag,"🇰🇿")
    }

    func testSectionLabelsAreNotPingTargets() {
        let nodes = ["⭐️ Стандартные локации", "Австрия", "🔒 Локации LTE", "Финляндия"].map(node)
        let rows = ServerListing.rows(nodes)
        XCTAssertEqual(rows.map(\.node), [nodes[1],nodes[3]])
        XCTAssertEqual(rows.map(\.group), [.wifi,.lte])
        XCTAssertEqual(ServerListing.rows([node("🔒 Локации LTE")]).count,1)
    }

    func testFavoritesAcrossSubscriptionsKeepOwnersAndDoNotDuplicateNodes() {
        let a = ["⭐️ Стандартные локации","Первый","Второй","🔒 Локации LTE","Третий"].map(node)
        let b = ["Четвёртый","Пятый"].map(node)
        let subs = [Subscription(title:"A",snapshot:Snapshot(nodes:a)),
                    Subscription(title:"B",snapshot:Snapshot(nodes:b))]
        let ids: Set<UUID> = [a[4].id, b[0].id, a[1].id]
        let listings = subs.map { SubscriptionListing($0, favorites:ids) }
        XCTAssertEqual(listings.flatMap(\.favorites).map(\.node),[a[1],a[4],b[0]])
        XCTAssertEqual(listings[0].favorites.map(\.group),[.wifi,.lte])
        XCTAssertEqual(listings[1].subscription.id,subs[1].id)
        XCTAssertEqual(listings[0].all.map(\.node),[a[1],a[2],a[4]])
        XCTAssertEqual(listings[0].groups[.wifi]?.map(\.node),[a[2]])
        XCTAssertNil(listings[0].groups[.lte])
        XCTAssertEqual(listings[1].groups[.other]?.map(\.node),[b[1]])

        let removed = SubscriptionListing(subs[0],favorites:[a[4].id])
        XCTAssertEqual(removed.groups[.wifi]?.map(\.node),[a[1],a[2]])
        let filtered = SubscriptionListing(subs[0],favorites:ids,search:"трет")
        XCTAssertEqual(filtered.favorites.map(\.id),[a[4].id])
        XCTAssertTrue(filtered.groups.isEmpty)
        XCTAssertEqual(filtered.all.count,3)
    }

    func testFavoriteSectionNeedsAtLeastOneVisibleServer() {
        let item = node("LTE | Один")
        let sub = Subscription(title:"A",snapshot:Snapshot(nodes:[item]))
        XCTAssertTrue(SubscriptionListing(sub,favorites:[]).favorites.isEmpty)
        XCTAssertTrue(SubscriptionListing(sub,favorites:[UUID()]).favorites.isEmpty)
        let pinned = SubscriptionListing(sub,favorites:[item.id])
        XCTAssertEqual(pinned.favorites.map(\.id),[item.id])
        XCTAssertTrue(pinned.groups.isEmpty)
        XCTAssertTrue(SubscriptionListing(sub,favorites:[item.id],search:"Другой").favorites.isEmpty)
        let unpinned = SubscriptionListing(sub,favorites:[])
        XCTAssertTrue(unpinned.favorites.isEmpty)
        XCTAssertEqual(unpinned.groups[.lte]?.map(\.id),[item.id])
    }

    func testAddressesStayInConnectionDataOnly() {
        func endpoint(_ name:String,_ host:String) -> Endpoint {
            Endpoint(name:name,host:host,kind:"vless",transport:"tcp",security:"tls",
                     port:443,options:[:],authRef:UUID(),restriction:nil)
        }
        let nodes = [node("edge.example"),node("Wi-Fi | EDGE.example:443"),
                     endpoint("192.0.2.1:443","192.0.2.1"),
                     endpoint("🇫🇮 LTE · Финляндия · [2001:db8::5]:443","2001:db8::5"),
                     endpoint("","2001:db8::4")]
        let sub = Subscription(title:nodes[0].name,snapshot:Snapshot(nodes:nodes))
        let listing = SubscriptionListing(sub,favorites:[nodes[2].id])
        XCTAssertEqual(listing.all.map(\.title),["Сервер 1","Сервер 2","Сервер 3","Финляндия","Сервер 5"])
        XCTAssertEqual(listing.all.map(\.node),nodes)
        XCTAssertEqual(nodes[0].displayName,"Сервер")
        XCTAssertEqual(sub.displayTitle,"Подписка")
        XCTAssertEqual(listing.favorites.first?.title,"Сервер 3")
        XCTAssertEqual(listing.all[3].group,.lte)
        XCTAssertEqual(listing.all[3].flag,"🇫🇮")
        XCTAssertEqual(listing.all[3].node.address,"[2001:db8::5]:443")
    }

    func testCount() {
        XCTAssertEqual([1,2,5,11,12,21,24,111].map(ServerListing.countLabel),
                       ["1 сервер","2 сервера","5 серверов","11 серверов","12 серверов","21 сервер","24 сервера","111 серверов"])
    }
}
