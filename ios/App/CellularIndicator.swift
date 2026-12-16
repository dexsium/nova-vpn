import Foundation
import Combine
import Network
import NetworkExtension
import NovaCore

/// Keep the carrier estimate separate from the active VPN's reachability and traffic counters.
@MainActor final class CellularIndicator: ObservableObject {
    @Published private(set) var report: CellularListReport?
    @Published var showsDetails = false

    private let local = CellularProbe(queue: .main)
    private var path: Network.NWPath?
    private var provider: NETunnelProviderSession?
    private var connectedAt: Date?
    private var pendingAt: TimeInterval?

    func updatePath(_ newPath: Network.NWPath) {
        guard path != newPath else { return }
        stop()
        path = newPath
        local.updatePath(newPath)
    }

    func stop() {
        if let provider, provider.status == .connected {
            try? provider.sendProviderMessage(CellularProbe.stopMessage, responseHandler: nil)
        }
        local.stop()
        provider = nil
        connectedAt = nil
        pendingAt = nil
        apply(nil)
    }

    func poll(phase: VPNControlState, session: NETunnelProviderSession?) {
        guard let path, path.status == .satisfied,
              !path.usesInterfaceType(.wifi), !path.usesInterfaceType(.wiredEthernet) else {
            stop()
            return
        }
        switch phase {
        case .off, .choose:
            if provider != nil { stop() }
            apply(local.poll())
        case .on:
            // The app may see only the virtual interface. The provider verifies the
            // physical path and owns the sockets. Never fall back to probing via VPN.
            guard let session, session.status == .connected else { stop(); return }
            if provider !== session || connectedAt != session.connectedDate {
                stop()
                provider = session
                connectedAt = session.connectedDate
            }
            pollProvider(session)
        default:
            stop()
        }
    }

    private func pollProvider(_ session: NETunnelProviderSession) {
        let now = ProcessInfo.processInfo.systemUptime
        if let pendingAt {
            if now - pendingAt < 3 { return }
            apply(nil)
        }
        pendingAt = now
        do {
            try session.sendProviderMessage(CellularProbe.pollMessage) { [weak self, weak session] data in
                Task { @MainActor in
                    guard let self, let session, self.provider === session, self.pendingAt == now,
                          session.status == .connected, session.connectedDate == self.connectedAt else { return }
                    self.pendingAt = nil
                    guard ProcessInfo.processInfo.systemUptime - now < 3, let data,
                          let results = try? JSONDecoder().decode([String: Bool].self, from: data)
                    else { self.apply(nil); return }
                    self.apply(results)
                }
            }
        } catch {
            pendingAt = nil
            apply(nil)
        }
    }

    private func apply(_ results: [String: Bool]?) {
        let value = results.map { CellularListReport(results: $0) }
        if value == nil && showsDetails { showsDetails = false }
        if report != value { report = value }
    }
}
