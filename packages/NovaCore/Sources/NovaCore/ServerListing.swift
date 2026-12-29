import Foundation

public enum ServerGroup: String, CaseIterable {
    case wifi = "WI-FI"
    case lte = "LTE"
    case other = "Другие"
}

/// Display metadata only. The original endpoint and its stable selection ID
/// are used unchanged for connection, diagnostics, deletion and refresh.
public struct ServerListing: Identifiable {
    public let node: Endpoint
    public let title: String
    public let flag: String?
    public let group: ServerGroup
    public var id: UUID { node.id }

    public static func countLabel(_ count: Int) -> String {
        let noun: String
        switch (count % 100, count % 10) {
        case (11...14, _): noun = "серверов"
        case (_, 1): noun = "сервер"
        case (_, 2...4): noun = "сервера"
        default: noun = "серверов"
        }
        return "\(count) \(noun)"
    }

    private static let network = try! NSRegularExpression(
        pattern: #"(?i)(?<![\p{L}\d])(wi[\s‐‑‒–—-]?fi|lte)(?![\p{L}\d])"#)
    fileprivate static let edges = CharacterSet.whitespacesAndNewlines.union(
        CharacterSet(charactersIn: "|·•:/‐‑‒–—-()[]"))
    private static let countries = [
        ("австрия","🇦🇹"),("финляндия","🇫🇮"),("казахстан","🇰🇿"),("германия","🇩🇪"),
        ("нидерланды","🇳🇱"),("россия","🇷🇺"),("польша","🇵🇱"),("франция","🇫🇷"),
        ("южная корея","🇰🇷"),("швеция","🇸🇪"),("турция","🇹🇷"),("сша","🇺🇸"),("великобритания","🇬🇧")
    ]

    public static func rows(_ nodes: [Endpoint]) -> [Self] {
        var section = ServerGroup.other
        var rows: [Self] = []
        for (index, node) in nodes.enumerated() {
            var name = node.labelWithoutAddress.trimmingCharacters(in: .whitespacesAndNewlines)
            // Remnawave subscriptions may use decorative separator records.
            // Only recognize explicit section labels followed by actual entries.
            if index + 1 < nodes.count {
                let label = name.replacingOccurrences(of:"\u{FE0F}", with:"").lowercased()
                if label == "⭐ стандартные локации" || label == "⭐ локации wi-fi" {
                    section = .wifi
                    continue
                }
                if label == "🔒 локации lte" || label == "🔐 локации lte" {
                    section = .lte
                    continue
                }
            }
            var flag: String?
            if let i = name.firstIndex(where: { c in
                c.unicodeScalars.count == 2 && c.unicodeScalars.allSatisfy { (0x1F1E6...0x1F1FF).contains($0.value) }
            }) {
                flag = String(name.remove(at:i))
                name = name.trimmingCharacters(in:edges)
            }
            var group = section
            if let match = network.firstMatch(in:name, range:NSRange(name.startIndex..., in:name)),
               let range = Range(match.range, in:name) {
                group = name[range].lowercased() == "lte" ? .lte : .wifi
                let before = name[..<range.lowerBound].trimmingCharacters(in:edges)
                let after = name[range.upperBound...].trimmingCharacters(in:edges)
                name = [before,after].filter { !$0.isEmpty }.joined(separator:" · ")
            }
            if name.isEmpty { name = "Сервер \(rows.count + 1)" }
            if flag == nil {
                let lower = name.lowercased()
                flag = countries.first { lower.contains($0.0) }?.1
            }
            rows.append(Self(node:node,title:name,flag:flag,group:group))
        }
        return rows
    }
}

extension Endpoint {
    /// Imports without a label use the connection host as the endpoint name.
    fileprivate var labelWithoutAddress: String {
        guard !isTelegram, !host.isEmpty, name.range(of:host,options:.caseInsensitive) != nil else { return name }
        var label = name
        if host.contains(".") || host.contains(":") {
            label = label.replacingOccurrences(of:address,with:"",options:.caseInsensitive)
            if host.contains(":") {
                label = label.replacingOccurrences(of:"\(host):\(port)",with:"",options:.caseInsensitive)
                    .replacingOccurrences(of:"[\(host)]",with:"",options:.caseInsensitive)
            }
            label = label.replacingOccurrences(of:host,with:"",options:.caseInsensitive)
        } else if label.caseInsensitiveCompare(host) == .orderedSame || label.caseInsensitiveCompare(address) == .orderedSame {
            label = ""
        }
        if label != name { label = label.trimmingCharacters(in:ServerListing.edges) }
        return label
    }

    public var displayName: String {
        let label = labelWithoutAddress
        return label.isEmpty ? "Сервер" : label
    }
}

extension Subscription {
    public var displayTitle: String {
        guard renamed != true else { return title }
        if let first = snapshot.nodes.first, title == first.name {
            let label = first.labelWithoutAddress
            return label.isEmpty ? "Подписка" : label
        }
        return title == source?.host ? "Подписка" : title
    }
}

/// Keep the full set of nodes for the subscription count and batch ping.
/// Favorite rows are shown once above all subscriptions, with their original owner.
public struct SubscriptionListing: Identifiable {
    public let subscription: Subscription
    public var id: UUID { subscription.id }
    public let all: [ServerListing]
    public let favorites: [ServerListing]
    public let groups: [ServerGroup: [ServerListing]]

    public init(_ subscription: Subscription, favorites ids: Set<UUID>, search: String = "") {
        self.subscription = subscription
        let snapshot = subscription.snapshot
        all = snapshot.serviceError == nil ? ServerListing.rows(snapshot.nodes) : []
        let matches = all.filter { row in
            search.isEmpty || [row.node.name, row.title, row.node.address, row.node.kind]
                .joined(separator:" ").localizedCaseInsensitiveContains(search)
        }
        favorites = matches.filter { ids.contains($0.id) }
        groups = Dictionary(grouping:matches.filter { !ids.contains($0.id) },by:\.group)
    }
}
