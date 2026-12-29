import Foundation

extension Endpoint {
    public var isXrayJSON:Bool { options["format"] == "xray-json" }
}

/// A server row represents a whole Xray profile. The serialized profile stays
/// with the credentials in the encrypted library, never in the public row.
enum XrayProfile {
    typealias Map = [String:Any]
    static let dnsTag = "nova-profile-dns"
    static let services:Set<String> = ["freedom","blackhole","dns"]
    static let supported:Set<String> = ["vless","vmess","trojan","shadowsocks","hysteria"]

    // Keep selections and removals when only the provider's DNS or routing
    // changes. All outbound details, including credentials, still participate.
    static func outboundIdentity(_ raw:String) -> String {
        guard let config = (try? JSONSerialization.jsonObject(with:Data(raw.utf8))) as? Map,
              let outputs = config["outbounds"] as? [Map],
              let data = try? JSONSerialization.data(withJSONObject:outputs,options:[.sortedKeys,.withoutEscapingSlashes])
        else {return raw}
        return String(decoding:data,as:UTF8.self)
    }

    static func parse(_ input:Map, outputs:[Map]) throws -> (Endpoint,String) {
        guard !outputs.isEmpty,outputs.count <= 64 else {throw ImportError.limit}
        var tags = Set<String>()
        var proxies:[Map] = [], auxiliary:[Map] = []
        var primary:Endpoint?
        let hasRules = input["routing"] != nil || input["dns"] != nil
        for original in outputs {
            var out = original
            guard var kind = out["protocol"] as? String else {throw ImportError.invalid}
            if ["hy2","hysteria2"].contains(kind) {
                kind = "hysteria";out["protocol"] = kind
                guard var settings = out["settings"] as? Map else {throw ImportError.invalid}
                settings["version"] = 2
                var stream = out["streamSettings"] as? Map ?? [:]
                stream["network"] = "hysteria";stream["security"] = "tls"
                var hy = stream["hysteriaSettings"] as? Map ?? [:]
                hy["version"] = 2
                if hy["auth"] == nil {hy["auth"] = settings["auth"] ?? settings["password"]}
                stream["hysteriaSettings"] = hy
                if stream["tlsSettings"] == nil {stream["tlsSettings"] = ["serverName":settings["address"] as? String ?? ""]}
                out["settings"] = settings;out["streamSettings"] = stream
            }
            if let tag = out["tag"] as? String {
                guard !tag.isEmpty,tag != dnsTag,tags.insert(tag).inserted else {throw ImportError.invalid}
            } else if out["tag"] != nil {throw ImportError.invalid}
            if services.contains(kind) {
                // Do not allow direct handlers to redirect flows to a different address.
                let settings = out["settings"] as? Map ?? [:]
                guard settings.keys.allSatisfy({$0.lowercased() != "redirect"}) else {throw ImportError.unsupported}
                auxiliary.append(out.filter { ["tag","protocol","settings"].contains($0.key) })
                continue
            }
            guard supported.contains(kind) else {throw ImportError.unsupported}
            let (candidate,proxy) = try endpoint(out,kind:kind,remarks:input["remarks"] as? String,hasRules:hasRules)
            if candidate.restriction != nil && (primary != nil || outputs.count > 1) {throw ImportError.unsupported}
            if primary == nil {primary = candidate}
            proxies.append(proxy)
        }
        guard let node = primary else {throw ImportError.unsupported}
        // PacketTunnel supplies ingress and logging. Never accept listeners,
        // management APIs, foreign engine envelopes or file-backed services.
        var profile:Map = ["outbounds":proxies + auxiliary]
        if let routing = input["routing"] {
            guard var routes = routing as? Map else {throw ImportError.invalid}
            try validateRouting(routes,tags:tags)
            // Clients normally feed SOCKS, HTTP or TUN listeners. Map their
            // tags to the single packet source without opening any listeners.
            let sources = Set((input["inbounds"] as? [Map] ?? []).compactMap { inbound -> String? in
                guard let name = inbound["protocol"] as? String,["socks","http","tun","mixed"].contains(name) else {return nil}
                return inbound["tag"] as? String
            })
            if !sources.isEmpty,var rules = routes["rules"] as? [Map] {
                for i in rules.indices {
                    guard let value = rules[i]["inboundTag"] else {continue}
                    let names = value as? [String] ?? (value as? String).map {[$0]} ?? []
                    if !sources.isDisjoint(with:names) {
                        rules[i]["inboundTag"] = names.filter { !sources.contains($0) } + ["nova-packets"]
                    }
                }
                routes["rules"] = rules
            }
            profile["routing"] = routes
        }
        if let dns = input["dns"] {
            guard let resolver = dns as? Map else {throw ImportError.invalid}
            profile["dns"] = resolver
        }
        try validateTree(profile)
        let bytes = try JSONSerialization.data(withJSONObject:profile,options:[.sortedKeys,.withoutEscapingSlashes])
        guard bytes.count <= 255 * 1024 else {throw ImportError.limit}
        return (node,String(decoding:bytes,as:UTF8.self))
    }

    private static func endpoint(_ out:Map,kind:String,remarks:String?,hasRules:Bool) throws -> (Endpoint,Map) {
        guard var settings = out["settings"] as? Map else {throw ImportError.invalid}
        guard out["proxySettings"] == nil, out["sendThrough"] == nil || out["sendThrough"] as? String == "0.0.0.0" else {throw ImportError.unsupported}
        guard out["streamSettings"] == nil || out["streamSettings"] is Map else {throw ImportError.invalid}
        var stream = out["streamSettings"] as? Map ?? [:]
        if let mask = stream["finalmask"] {try validateMask(mask,network:stream["network"] as? String ?? "tcp")}
        let network = (stream["network"] as? String ?? "tcp").lowercased()
        let security = (stream["security"] as? String ?? "none").lowercased()
        guard ["none","tls","reality"].contains(security),
              kind == "hysteria" ? network == "hysteria" :
                ["tcp","raw","ws","grpc","httpupgrade","xhttp","splithttp","kcp","mkcp"].contains(network)
        else {throw ImportError.unsupported}
        let peer:Map
        let account:Map
        if let list = settings["vnext"] as? [Map] {
            guard ["vless","vmess"].contains(kind),list.count == 1,
                  let users = list[0]["users"] as? [Map],users.count == 1,settings["address"] == nil else {throw ImportError.unsupported}
            peer = list[0]
            account = users[0]
        } else if let list = settings["servers"] as? [Map] {
            guard ["trojan","shadowsocks"].contains(kind),list.count == 1,settings["address"] == nil else {throw ImportError.unsupported}
            peer = list[0]
            account = peer
        } else {
            peer = settings
            account = settings
        }
        guard let address = peer["address"] as? String else {throw ImportError.invalid}
        let host = address.trimmingCharacters(in:CharacterSet(charactersIn:"[]"))
        var restriction:String?
        guard !host.isEmpty,host.utf8.count <= 255,
              host.rangeOfCharacter(from:CharacterSet.whitespacesAndNewlines.union(.controlCharacters).union(.init(charactersIn:"/@?#"))) == nil,
              let port = peer["port"] as? Int,(1...65535).contains(port) else {throw ImportError.invalid}
        switch kind {
        case "vless","vmess":
            guard let id = account["id"] as? String,UUID(uuidString:id) != nil else {throw ImportError.invalid}
            if kind == "vless" {
                if account["encryption"] == nil {
                    if var peers = settings["vnext"] as? [Map] {
                        var user = account
                        user["encryption"] = "none"
                        peers[0]["users"] = [user]
                        settings["vnext"] = peers
                    } else {settings["encryption"] = "none"}
                }
            }
        case "hysteria":
            guard security == "tls",settings["version"] as? Int == 2,
                  let hy = stream["hysteriaSettings"] as? Map,hy["version"] as? Int == 2,
                  let auth = hy["auth"] as? String,!auth.isEmpty else {throw ImportError.invalid}
        case "trojan","shadowsocks":
            guard let password = account["password"] as? String,!password.isEmpty else {throw ImportError.invalid}
            if kind == "trojan" && security == "none" {restriction = "Для Trojan требуется TLS"}
            if kind == "shadowsocks" {
                guard let method = account["method"] as? String,!["","none","plain"].contains(method.lowercased()) else {throw ImportError.unsupported}
            }
        default:throw ImportError.unsupported
        }

        stream["security"] = security
        stream["network"] = network
        var options = ["format":"xray-json"]
        if hasRules {options["xrayRules"] = "1"}
        if let mux = out["mux"] as? Map,mux["enabled"] as? Bool == true {options["mux"] = "1"}
        let tls = stream[security+"Settings"] as? Map
        if let name = tls?["serverName"] as? String,!name.isEmpty {options["sni"] = name}
        if security == "reality" {
            guard options["sni"] != nil,
                  let key = (tls?["password"] ?? tls?["publicKey"]) as? String,!key.isEmpty else {throw ImportError.invalid}
        }
        let label = SubscriptionParser.title(remarks) ?? SubscriptionParser.title(out["tag"] as? String) ?? "Xray"
        let node = Endpoint(name:label,host:host,kind:kind == "hysteria" ? "hysteria2" : kind,
                            transport:network,security:security,port:port,options:options,authRef:UUID(),restriction:restriction)
        var proxy = out.filter { ["tag","protocol","mux","targetStrategy"].contains($0.key) }
        proxy["settings"] = settings
        proxy["streamSettings"] = stream
        return (node,proxy)
    }

    private static func validateMask(_ raw:Any,network:String) throws {
        guard let mask = raw as? Map,Set(mask.keys).isSubset(of:["tcp","udp","quicParams"]) else {throw ImportError.unsupported}
        if let tcp = mask["tcp"] {guard let list = tcp as? [Any],list.isEmpty else {throw ImportError.unsupported}}
        if let udp = mask["udp"] {
            guard let list = udp as? [Map],list.count <= 8,network == "hysteria" || list.isEmpty else {throw ImportError.unsupported}
            for item in list {
                guard Set(item.keys).isSubset(of:["type","settings"]),item["type"] as? String == "salamander",
                      let settings = item["settings"] as? Map,Set(settings.keys) == ["password"],
                      let password = settings["password"] as? String,!password.isEmpty,password.count <= 1024 else {throw ImportError.unsupported}
            }
        }
        if let value = mask["quicParams"] {
            let fields:Set<String> = ["congestion","debug","brutalUp","brutalDown","udpHop","initStreamReceiveWindow","maxStreamReceiveWindow","initConnectionReceiveWindow","maxConnectionReceiveWindow","maxIdleTimeout","keepAlivePeriod","disablePathMTUDiscovery","maxIncomingStreams"]
            guard network == "hysteria",let q = value as? Map,Set(q.keys).isSubset(of:fields),q["debug"] as? Bool != true else {throw ImportError.unsupported}
            if let congestion = q["congestion"] {guard let c = congestion as? String,["reno","bbr","brutal","force-brutal"].contains(c) else {throw ImportError.unsupported}}
            try validateTree(q)
        }
    }

    private static func validateRouting(_ routing:Map,tags:Set<String>) throws {
        guard routing["rules"] == nil || routing["rules"] is [Map] else {throw ImportError.invalid}
        let balancers = routing["balancers"] as? [Map] ?? []
        let ids = Set(balancers.compactMap { $0["tag"] as? String })
        for rule in routing["rules"] as? [Map] ?? [] {
            if let tag = rule["outboundTag"] as? String,tags.contains(tag) {continue}
            if let balancer = rule["balancerTag"] as? String,ids.contains(balancer) {continue}
            throw ImportError.invalid
        }
    }

    // Xray decodes keys case-insensitively, including nested transport settings.
    private static func validateTree(_ value:Any) throws {
        if let object = value as? Map {
            var seen = Set<String>()
            for (key,child) in object {
                let field = key.lowercased()
                guard seen.insert(field).inserted else {throw ImportError.invalid}
                switch field {
                case "masterkeylog","certificates","certificatefile","keyfile","reverse","dialerproxy","proxysettings","echserverkeys":
                    throw ImportError.unsupported
                case "allowinsecure","insecure","usesystemhosts":
                    guard child as? Bool == false else {throw ImportError.unsupported}
                default:break
                }
                try validateTree(child)
            }
        } else if let list = value as? [Any] {
            for item in list {try validateTree(item)}
        } else if let s = value as? String {
            let key = s.lowercased()
            if key.hasPrefix("ext:") || key.hasPrefix("ext-ip:") || key.hasPrefix("ext-domain:") {
                throw ImportError.unsupported
            }
        }
    }

    /// Render only after the row ID has been reconciled with the previous
    /// subscription. Pings use just the primary proxy and cannot hit freedom.
    static func render(_ raw:String,node:Endpoint,useRules:Bool) throws -> Data {
        guard let config = try JSONSerialization.jsonObject(with:Data(raw.utf8)) as? Map,
              var outputs = config["outbounds"] as? [Map],let primary = outputs.first,
              let kind = primary["protocol"] as? String,supported.contains(kind) else {throw ImportError.invalid}
        let original = primary["tag"] as? String
        let tag = node.outboundTag
        outputs[0]["tag"] = tag
        var result:Map = ["log":["loglevel":"none"]]
        if useRules {
            if var routing = config["routing"] as? Map {
                if let old = original {
                    if var rules = routing["rules"] as? [Map] {
                        for i in rules.indices where rules[i]["outboundTag"] as? String == old {
                            rules[i]["outboundTag"] = tag
                        }
                        routing["rules"] = rules
                    }
                    if var groups = routing["balancers"] as? [Map] {
                        for i in groups.indices {
                            if groups[i]["fallbackTag"] as? String == old {groups[i]["fallbackTag"] = tag}
                            if var selectors = groups[i]["selector"] as? [String],selectors.contains(where:{old.hasPrefix($0)}) {
                                selectors.append(tag)
                                groups[i]["selector"] = selectors
                            }
                        }
                        routing["balancers"] = groups
                    }
                }
                result["routing"] = routing
            }
            if let dns = config["dns"] {
                result["dns"] = dns
                outputs.append(["protocol":"dns","tag":dnsTag,"settings":["nonIPQuery":"reject"]])
            }
            result["outbounds"] = outputs
        } else {
            result["outbounds"] = [outputs[0]]
        }
        let data = try JSONSerialization.data(withJSONObject:result)
        guard data.count <= (useRules ? 256 : 128) * 1024 else {throw ImportError.limit}
        return data
    }
}
