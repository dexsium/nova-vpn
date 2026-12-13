import CryptoKit
import Foundation

extension Subscription {
    public var deletedServerCount:Int { deletedServers?.count ?? 0 }

    /// Imports assign fresh UUIDs. Keep only salted fingerprints of removed rows,
    /// scoped to this subscription, never a copy of their credentials.
    private func fingerprint(_ node:Endpoint, in source:Snapshot) -> Data {
        var fields = [id.uuidString,node.name,node.host.lowercased(),String(node.port),
                      node.kind,node.transport,node.security,source.credentials[node.id] ?? ""]
        for key in node.options.keys.sorted() {
            fields.append(key)
            fields.append(node.options[key] ?? "")
        }
        var digest = SHA256()
        for value in fields {
            digest.update(data:Data("\(value.utf8.count):".utf8))
            digest.update(data:Data(value.utf8))
        }
        return Data(digest.finalize())
    }

    @discardableResult public mutating func removeServer(id nodeID:UUID) -> Bool {
        guard let index = snapshot.nodes.firstIndex(where:{$0.id == nodeID}) else {return false}
        let node = snapshot.nodes[index]
        if source != nil {
            let hash = fingerprint(node,in:snapshot)
            if deletedServers == nil {deletedServers = []}
            deletedServers?.append(hash)
        }
        snapshot.nodes.remove(at:index)
        snapshot.credentials.removeValue(forKey:nodeID)
        return true
    }

    mutating func replaceServers(with incoming:Snapshot) {
        guard let deletedServers,!deletedServers.isEmpty else {snapshot = incoming;return}
        var counts:[Data:Int] = [:]
        for hash in deletedServers {counts[hash,default:0] += 1}
        var filtered = incoming
        filtered.nodes = incoming.nodes.filter { node in
            let key = fingerprint(node,in:incoming)
            guard let count = counts[key],count > 0 else {return true}
            counts[key] = count - 1
            filtered.credentials.removeValue(forKey:node.id)
            return false
        }
        snapshot = filtered
    }

    /// Used as a request value only. A failed refresh must leave the saved copy intact.
    public func restoringDeletedServers() -> Subscription {
        var copy = self
        copy.deletedServers = nil
        copy.etag = nil
        copy.modified = nil
        return copy
    }
}
