#if canImport(NetworkExtension)
import NetworkExtension
import XCTest
@testable import NovaCore

final class VPNControlStateTests: XCTestCase {
    private func state(_ status: NEVPNStatus, loaded: Bool = true, selected: Bool = true,
                       starting: Bool = false, switching: Bool = false) -> VPNControlState {
        VPNControlState(status:status, loaded:loaded, selected:selected, starting:starting, switching:switching)
    }

    func testStableButtonStates() {
        XCTAssertEqual(state(.invalid, selected:false).action, "Выбрать сервер")
        XCTAssertEqual(state(.disconnected).title, "VPN выключен")
        XCTAssertEqual(state(.disconnected).action, "Включить VPN")
        XCTAssertEqual(state(.connected, selected:false).title, "VPN включён")
        XCTAssertEqual(state(.connected, starting:true).action, "Отключить VPN")
    }

    func testTransitions() {
        XCTAssertNil(state(.invalid, loaded:false).action)
        XCTAssertNil(state(.disconnected, starting:true).action)
        XCTAssertNil(state(.disconnecting).action)
        XCTAssertEqual(state(.connecting).action, "Отменить")
        XCTAssertEqual(state(.reasserting).action, "Отменить")
        for status: NEVPNStatus in [.connected,.disconnecting,.disconnected,.connecting] {
            XCTAssertEqual(state(status, switching:true), .switching)
            XCTAssertNil(state(status, switching:true).action)
        }
    }
}
#endif
