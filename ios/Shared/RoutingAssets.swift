import Foundation
import CryptoKit

// Every file is bundled and digest-checked; subscription JSON cannot choose paths.
enum RoutingAssets {
    private static let lock = NSLock()
    private static var checked:String?
    static func path() throws -> String {
        lock.lock();defer {lock.unlock()}
        if let checked {return checked}
        guard let folder = Bundle.main.url(forResource:"RoutingData",withExtension:nil),
              let manifest = try JSONSerialization.jsonObject(with:Data(contentsOf:folder.appendingPathComponent("geodata.json"))) as? [String:Any],
              let files = manifest["files"] as? [[String:Any]] else {throw CocoaError(.fileReadCorruptFile)}
        var names = Set<String>()
        for file in files {
            guard let name = file["name"] as? String,["geoip.dat","geosite.dat"].contains(name) else {continue}
            guard names.insert(name).inserted,let size = file["size"] as? Int,(1...33554432).contains(size),let expected = file["sha256"] as? String else {throw CocoaError(.fileReadCorruptFile)}
            let data = try Data(contentsOf:folder.appendingPathComponent(name),options:.mappedIfSafe)
            guard data.count == size,SHA256.hash(data:data).map({String(format:"%02x",$0)}).joined() == expected else {throw CocoaError(.fileReadCorruptFile)}
        }
        guard names.count == 2 else {throw CocoaError(.fileReadCorruptFile)}
        checked = folder.path
        return folder.path
    }
}
