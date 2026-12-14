import Foundation

@main enum Check {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let store = RouteStore(root: root)
        let seed = try Data(contentsOf: URL(fileURLWithPath: "ios/App/Jeton.json"))
        var model = try JSONDecoder().decode(VPNRules.self, from: store.bootstrap { seed })
        precondition(model.domains.count == 1082 && model.ips.count == 3891 && !model.enabled)
        func reopen(_ expected: VPNRules) throws {
            let data = try RouteStore(root: root).bootstrap { fatalError("unexpected reseed") }
            let saved = try JSONDecoder().decode(VPNRules.self, from: data)
            precondition(saved == expected)
        }
        for list in [["example.com"], ["other.test"], []] {
            model.version += 1
            model.domains = list
            model.ips = []
            try store.saveOffline(JSONEncoder().encode(model))
            try reopen(model)
        }
        let lease = try store.lease()
        defer { withExtendedLifetime(lease) {} }
        var update = model
        update.version += 1
        update.enabled = true
        let bytes = try JSONEncoder().encode(update)
        do { try store.saveOffline(bytes); fatalError("overwrote active provider") } catch {}
        for step in 0...3 {
            let id = UUID()
            try store.stage(bytes, id: id)
            if step == 0 { _ = try store.cancelAndRead(id) }
            do {
                try store.activate(id, prepare: { _ in step > 1 }, commit: { _ in step == 3 })
                precondition(step == 3)
            } catch { precondition(step < 3) }
            try reopen(step == 3 ? update : model)
        }
        print("Offline Jeton, edits, empty lists, lease, cancellation, rollback and activation OK")
    }
}
