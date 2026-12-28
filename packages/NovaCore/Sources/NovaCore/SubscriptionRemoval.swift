import Foundation

/// Remove only the tunnel owned by the subscription being deleted.
/// The running snapshot is authoritative when stored selection has changed.
public struct SubscriptionRemovalPlan: Equatable, Sendable {
    public let stopTunnel: Bool
    public let removeConfiguration: Bool
    public let clearSelection: Bool
    public init(subscription: UUID, nodes: Set<UUID>, selected: UUID?, installed: UUID?,
                runningSubscription: UUID?, active: Bool) {
        let selectionBelongs = selected.map(nodes.contains) ?? false
        let ownsInstalled = installed.map(nodes.contains) ?? false
        let stopping = active && (runningSubscription.map { $0 == subscription } ?? ownsInstalled)
        clearSelection = selectionBelongs
        stopTunnel = stopping
        removeConfiguration = stopping || (!active && (ownsInstalled || (installed == nil && selectionBelongs)))
    }
}
