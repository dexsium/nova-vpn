import Foundation
import Network
import NetworkExtension

enum TelegramRoutes {
    // Only the built-in ranges exported by the engine. A bad list must never
    // turn this connection into a default route or a global DNS override.
    static func apply(_ ranges: String, ipv4: NEIPv4Settings, ipv6: NEIPv6Settings) throws {
        var v4: [NEIPv4Route] = []
        var v6: [NEIPv6Route] = []
        for cidr in ranges.split(separator: "\n") {
            let parts = cidr.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 2, let bits = Int(parts[1]), bits > 0 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let ip = String(parts[0])
            if IPv4Address(ip) != nil, bits <= 32 {
                let mask = UInt32.max << (32 - bits)
                let dotted = [24, 16, 8, 0].map { String((mask >> $0) & 255) }.joined(separator: ".")
                v4.append(NEIPv4Route(destinationAddress: ip, subnetMask: dotted))
            } else if IPv6Address(ip) != nil, bits <= 128 {
                v6.append(NEIPv6Route(destinationAddress: ip, networkPrefixLength: NSNumber(value: bits)))
            } else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        guard !v4.isEmpty, !v6.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        ipv4.includedRoutes = v4
        ipv6.includedRoutes = v6
    }
}
