import CryptoKit
import Foundation

extension Subscription {
    public var deletedServerCount:Int { deletedServers?.count ?? 0 }

    /// Imports assign fresh UUIDs. Keep only salted fingerprints of removed rows,
    /// scoped to this subscription, never a copy of their credentials.
    private func fingerprint(_ node:Endpoint, in source:Snapshot,includeName:Bool = true) -> Data {
        let secret = source.credentials[node.id] ?? ""
        var fields = [id.uuidString,includeName ? node.name : "",node.host.lowercased(),String(node.port),
                      node.kind,node.transport,node.security,node.isXrayJSON ? XrayProfile.outboundIdentity(secret) : secret]
        for key in node.options.keys.sorted() {
            if node.isXrayJSON && key == "xrayRules" {continue}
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

    // Preserve row identity across refreshes without equating servers that merely share an address.
    // Prefer exact names, then a unique configuration if the provider renamed the server.
    mutating func replaceServers(with incoming:Snapshot) {
        let previous = snapshot
        filterRemoved(incoming)
        guard !previous.nodes.isEmpty else {return}
        var exact = [Data:[UUID]](), unique = [Data:[UUID]]()
        for node in previous.nodes.reversed() {
            exact[fingerprint(node,in:previous),default:[]].append(node.id)
            unique[fingerprint(node,in:previous,includeName:false),default:[]].append(node.id)
        }
        var assigned = [Int:UUID]()
        var remaining = [Data:[Int]]()
        for (index,node) in snapshot.nodes.enumerated() {
            let key = fingerprint(node,in:snapshot)
            if let id = exact[key]?.popLast() {assigned[index] = id}
            else {remaining[fingerprint(node,in:snapshot,includeName:false),default:[]].append(index)}
        }
        let used = Set(assigned.values)
        for (key,indices) in remaining where indices.count == 1 {
            let matches = unique[key]?.filter{!used.contains($0)} ?? []
            if matches.count == 1 {assigned[indices[0]] = matches[0]}
        }
        let original = snapshot
        var credentials = [UUID:String]()
        for (index,node) in original.nodes.enumerated() {
            let id = assigned[index] ?? node.id
            credentials[id] = original.credentials[node.id]
            if id != node.id {
                snapshot.nodes[index] = Endpoint(name:node.name,host:node.host,kind:node.kind,
                    transport:node.transport,security:node.security,port:node.port,options:node.options,
                    authRef:id,restriction:node.restriction)
            }
        }
        snapshot.credentials = credentials
    }

    private mutating func filterRemoved(_ incoming:Snapshot) {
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
