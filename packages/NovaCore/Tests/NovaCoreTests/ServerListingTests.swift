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

    func testCount() {
        XCTAssertEqual([1,2,5,11,12,21,24,111].map(ServerListing.countLabel),
                       ["1 сервер","2 сервера","5 серверов","11 серверов","12 серверов","21 сервер","24 сервера","111 серверов"])
    }
}
