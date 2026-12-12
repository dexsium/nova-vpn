import Foundation
import XCTest
@testable import NovaCore

final class LibraryLocationTests: XCTestCase {
    func testMissingGroupAndRestoredAccess() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? files.removeItem(at:root) }
        let local = root.appendingPathComponent("local")
        let shared = root.appendingPathComponent("shared")
        XCTAssertEqual(try LibraryLocation.choose(shared:nil,local:local),.local)
        XCTAssertEqual(try LibraryLocation.choose(shared:shared,local:local),.shared)
        try Data([1]).write(to:local)
        XCTAssertEqual(try LibraryLocation.choose(shared:shared,local:local),.local)
        try Data([2]).write(to:shared)
        XCTAssertEqual(try LibraryLocation.choose(shared:shared,local:local),.shared)
        XCTAssertEqual(try Data(contentsOf:local),Data([1]))
        XCTAssertEqual(try Data(contentsOf:shared),Data([2]))
    }
}
