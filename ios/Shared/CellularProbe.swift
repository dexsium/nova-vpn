import Foundation
import Network

/// Owned by the app when disconnected, or by the packet provider while connected.
/// All access, including Network.framework callbacks, runs on the owner's serial queue.
final class CellularProbe {
    static let pollMessage = Data([9])
    static let stopMessage = Data([9, 0])

    private static let sites = ["yandex.ru", "vk.com", "google.com", "github.com"]
    private let queue: DispatchQueue
    private var path: NWPath?
    private var sockets: [String: NWConnection] = [:]
    private var results: [String: Bool] = [:]
    private var nextCheck: TimeInterval = 0
    private var deadline: DispatchWorkItem?

    init(queue: DispatchQueue) { self.queue = queue }

    private static func cellularOnly(_ path: NWPath) -> Bool {
        path.status == .satisfied && path.usesInterfaceType(.cellular)
            && !path.usesInterfaceType(.wifi) && !path.usesInterfaceType(.wiredEthernet)
            && !path.usesInterfaceType(.other)
    }

    func updatePath(_ newPath: NWPath?) {
        guard path != newPath else { return }
        stop()
        path = newPath
    }

    func stop() {
        discardSample()
        nextCheck = 0
    }

    private func discardSample() {
        deadline?.cancel()
        deadline = nil
        for connection in sockets.values { connection.cancel() }
        sockets.removeAll()
        results.removeAll()
    }

    // Only foreground dashboard polls can start a check. No recurring timer in the tunnel.
    // nil means no confirmed cellular path. An empty map means the check is in progress.
    func poll() -> [String: Bool]? {
        guard let path, Self.cellularOnly(path) else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        if now >= nextCheck && sockets.isEmpty {
            nextCheck = now + 60
            results.removeAll()
            for site in Self.sites {
                let parameters = NWParameters.tls
                parameters.requiredInterfaceType = .cellular
                let connection = NWConnection(host: NWEndpoint.Host(site), port: .https, using: parameters)
                sockets[site] = connection
                connection.stateUpdateHandler = { [weak self, weak connection] state in
                    guard let self, let connection, self.sockets[site] === connection else { return }
                    switch state {
                    case .ready:
                        // Default TLS trust checks are intact. No HTTP, cookies or application data.
                        guard let actual = connection.currentPath, Self.cellularOnly(actual) else {
                            // No reliable sample. Keep the deadline for the next round so a
                            // virtual or indeterminate route cannot cause a retry every second.
                            self.discardSample()
                            return
                        }
                        self.finish(site, reached: true)
                    case .failed:
                        self.finish(site, reached: false)
                    default: break
                    }
                }
                connection.start(queue: queue)
            }
            let timeout = DispatchWorkItem { [weak self] in
                guard let self else { return }
                for site in Array(self.sockets.keys) { self.finish(site, reached: false) }
            }
            deadline = timeout
            queue.asyncAfter(deadline: .now() + 4, execute: timeout)
        }
        if !sockets.isEmpty { return [:] }
        return results.count == Self.sites.count ? results : nil
    }

    private func finish(_ site: String, reached: Bool) {
        sockets.removeValue(forKey: site)?.cancel()
        results[site] = reached
        if sockets.isEmpty {
            deadline?.cancel()
            deadline = nil
        }
    }
}
