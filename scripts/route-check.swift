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
        let shop = "shop.example.net"
        var covered = model
        covered.domains = ["example.net"]
        precondition(covered.seedCabinetOnce(shop) && covered.domains == ["example.net"])
        model.domains = ["otherexample.net"]
        precondition(model.seedCabinetOnce(shop))
        precondition(model.domains == [shop, "otherexample.net"] && !model.enabled && model.ips.isEmpty)
        model.version += 1
        try store.saveOffline(JSONEncoder().encode(model))
        try reopen(model)
        model.domains.removeFirst()
        model.version += 1
        try store.saveOffline(JSONEncoder().encode(model))
        var reopened = try JSONDecoder().decode(VPNRules.self, from: store.bootstrap { seed })
        precondition(!reopened.seedCabinetOnce(shop) && reopened.domains == ["otherexample.net"])
        print("One-time cabinet rule, suffix matching and manual deletion OK")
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
        let demo = #"""
        {"version":2,"enabled":true,"events":[
          {"id":2,"address":"192.0.2.53","flow":9,"time":1800000000900,"ms":100,"version":2,"enabled":true,"port":53,"link":"cellular","host":"shop.example.net","route":"direct","reason":"network-dns","transport":"DNS/TCP","stage":"dns","request":"A","failed":false},
          {"id":1,"flow":9,"time":1800000000800,"ms":800,"version":2,"enabled":true,"port":53,"link":"cellular","host":"shop.example.net","route":"direct","reason":"network-dns","transport":"DNS/UDP","stage":"read","request":"A","detail":"timeout","failed":true}
        ]}
        """#
        let log = try JSONDecoder().decode(RouteStatus.self, from: Data(demo.utf8))
        let report = RouteReportText.make(log.events, version: "test")
        precondition(report.contains("DNS-сервер 192.0.2.53") && report.contains("shop.example.net") && report.contains("Сотовая сеть") && report.contains("800 мс"))
        precondition(report.range(of: "DNS/UDP")!.lowerBound < report.range(of: "DNS/TCP")!.lowerBound)
        let errors = RouteReportText.make(log.events.filter(\.failed), version: "test")
        precondition(errors.contains("shop.example.net") && !errors.contains("DNS/TCP") && errors.contains("Истекло время ожидания"))
        precondition(RouteReportText.make([], version: "test").isEmpty)
        let push = try JSONDecoder().decode(RouteStatus.Event.self, from: Data(#"{"id":7,"address":"2001:db8::1","service":"courier","host":"courier.push.apple.com","port":443,"link":"wifi","stage":"reply","transport":"TCP","route":"vpn","reason":"ip","failed":false}"#.utf8))
        let copy = RouteReportText.make([push], version: "test")
        precondition(copy.contains("IP назначения 2001:db8::1") && copy.contains("APNs · courier") && copy.contains("доставка уведомления не подтверждена"))
        let received = try JSONDecoder().decode(RouteStatus.Event.self, from: Data(#"{"id":8,"transport":"TCP","route":"vpn","reason":"domain","stage":"download","detail":"pipe","failed":true,"replySeen":true}"#.utf8))
        let transfer = RouteReportText.make([received], version: "test")
        precondition(transfer.contains("От ядра VPN к приложению") && transfer.contains("Получены данные до ошибки") && transfer.contains("Канал передачи закрыт"))
        print("Route journal order, names, IP, APNs and filtering OK")
        print("Offline Jeton, edits, empty lists, lease, cancellation, rollback and activation OK")
    }
}
