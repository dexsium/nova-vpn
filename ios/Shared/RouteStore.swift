import Foundation
import Darwin

struct VPNRules: Codable, Equatable, Sendable {
    var version: Int64
    var enabled: Bool
    var domains: [String]
    var ips: [String]
    // Committed with the list so a later manual deletion survives relaunch.
    var cabinetSeeded: Bool?

    mutating func seedCabinetOnce(_ host: String) -> Bool {
        guard cabinetSeeded != true, !host.isEmpty else { return false }
        let name = host.lowercased()
        if !domains.contains(where: { name == $0 || name.hasSuffix("." + $0) }) {
            domains.insert(name, at: 0)
        }
        cabinetSeeded = true
        return true
    }
}

struct RouteStatus: Decodable, Sendable {
    struct Event: Decodable, Sendable {
        let route, reason, transport: String
        let id: UInt64
        let flow: UInt64?
        let time, ms, version: Int64?
        let port: Int?
        let enabled: Bool?
        let host, link, stage, request, address, service: String?
        let failed: Bool
        let detail: String?
        let family: String?
        let bound: Bool?
        let replySeen: Bool?
    }
    let version: Int64
    let enabled: Bool
    let events: [Event]
}

// Separate lock files survive replacement of the JSON file. The provider
// owns the lease from before its first read until it stops forwarding.
final class RouteLease {
    private let fd: Int32
    init(_ url: URL, wait: Bool) throws {
        fd = Darwin.open(url.path, O_RDWR | O_CREAT | O_EXLOCK | (wait ? 0 : O_NONBLOCK), mode_t(0o600))
        if fd < 0 { throw CocoaError(.fileWriteUnknown) }
    }
    deinit { Darwin.close(fd) }
}

struct RouteStore {
    let root: URL
    private var file: URL { root.appendingPathComponent("routes.json") }
    private func staged(_ id: UUID) -> URL { root.appendingPathComponent("route-\(id.uuidString).tmp") }
    func lease() throws -> RouteLease {
        try RouteLease(root.appendingPathComponent("routes.active"), wait: false)
    }
    private func locked<T>(_ work: () throws -> T) throws -> T {
        let lock = try RouteLease(root.appendingPathComponent("routes.lock"), wait: true)
        return try withExtendedLifetime(lock, work)
    }
    private func put(_ data: Data, at url: URL) throws {
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
    private func read() throws -> Data? {
        do { return try Data(contentsOf: file) }
        catch CocoaError.fileReadNoSuchFile { return nil }
    }
    func current() throws -> Data? { try locked { try read() } }
    func bootstrap(_ seed: () throws -> Data) throws -> Data {
        try locked {
            if let data = try read() { return data }
            let data = try seed()
            try put(data, at: file)
            return data
        }
    }
    func stage(_ data: Data, id: UUID) throws {
        try locked { try put(data, at: staged(id)) }
    }
    // A late provider message can no longer apply a cancelled request.
    func cancelAndRead(_ id: UUID) throws -> Data? {
        try locked {
            let url = staged(id)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            return try read()
        }
    }
    func saveOffline(_ data: Data) throws {
        let token = try lease()
        try withExtendedLifetime(token) {
            try locked { try replace(data, prepare: { _ in true }, commit: { _ in true }) }
        }
    }
    func activate(_ id: UUID, prepare: (Data) -> Bool, commit: (Int64) -> Bool) throws {
        try locked {
            let url = staged(id)
            let data = try Data(contentsOf: url)
            try FileManager.default.removeItem(at: url)
            try replace(data, prepare: prepare, commit: commit)
        }
    }
    private func replace(_ data: Data, prepare: (Data) -> Bool, commit: (Int64) -> Bool) throws {
        guard let old = try read() else { throw CocoaError(.fileReadNoSuchFile) }
        let previous = try JSONDecoder().decode(VPNRules.self, from: old)
        let next = try JSONDecoder().decode(VPNRules.self, from: data)
        guard previous.version < Int64.max, next.version == previous.version + 1,
              prepare(data) else { throw CocoaError(.fileReadCorruptFile) }
        try put(data, at: file)
        guard commit(next.version) else {
            try put(old, at: file)
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
