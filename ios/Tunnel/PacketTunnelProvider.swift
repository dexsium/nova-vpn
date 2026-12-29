import Foundation
import NetworkExtension
import Network
import Engine

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let queue = DispatchQueue(label:"nova.control")
    private lazy var cellularProbe = CellularProbe(queue: queue)
    private var monitor: NWPathMonitor?
    private var previousPath: [Int]?
    private var engine: EngineTunnel? {
        didSet {
            monitor?.cancel()
            monitor = nil
            previousPath = nil
            cellularProbe.updatePath(nil)
            guard let core = engine else { return }
            let watcher = NWPathMonitor()
            watcher.pathUpdateHandler = { [weak self, weak core] path in
                guard let self, let core, self.engine === core else { return }
                self.cellularProbe.updatePath(path)
                let interfaces = path.availableInterfaces.filter {
                    ($0.type == .wifi || $0.type == .cellular || $0.type == .wiredEthernet) && path.usesInterfaceType($0.type)
                }
                let physical = interfaces.map { $0.index }
                if path.status != .satisfied { core.setRouteNetwork(4) }
                else {
                    switch interfaces.first?.type {
                    case .wifi: core.setRouteNetwork(1)
                    case .cellular: core.setRouteNetwork(2)
                    case .wiredEthernet: core.setRouteNetwork(3)
                    default: core.setRouteNetwork(0)
                    }
                }
                // Follow the physical path selected by iOS, not a tunnel interface.
                core.setPhysicalInterface(physical.first ?? 0)
                if let last = self.previousPath, last != physical {
                    core.refreshResolvers()
                }
                self.previousPath = physical
            }
            monitor = watcher
            watcher.start(queue: queue)
        }
    }
    private var routeLease: RouteLease?
    private var sent: UInt64 = 0
    private var received: UInt64 = 0

    override func startTunnel(options: [String:NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        queue.async {
            do {
                guard self.engine == nil,
                      let configuration = self.protocolConfiguration as? NETunnelProviderProtocol,
                      let id = configuration.providerConfiguration?["id"] as? String, UUID(uuidString:id) != nil
                else { throw CocoaError(.fileReadCorruptFile) }
                let data:Data
                if let payload = options?["novaOutbound"] as? Data {
                    guard options?["novaID"] as? String == id, !payload.isEmpty,
                          payload.count <= 256 * 1024 else { throw CocoaError(.fileReadCorruptFile) }
                    data = payload
                } else {
                    // System-initiated connections have no per-launch options.
                    data = try Vault.read(id)
                }
                guard EngineConfigureAssets(try RoutingAssets.path()) else {throw CocoaError(.fileReadCorruptFile)}
                var error:NSError?
                guard let core = EngineStart(data,&error) else { throw error ?? NSError(domain:"Nova.Core",code:1) }
                let routes: String = core.telegramRoutes()
                let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress:"192.0.2.1")
                settings.mtu = 1280
                let v4 = NEIPv4Settings(addresses:["198.18.0.2"], subnetMasks:["255.255.255.0"])
                let v6 = NEIPv6Settings(addresses:["fd72:6e6f:7661::2"], networkPrefixLengths:[64])
                do {
                    if routes.isEmpty {
                        v4.includedRoutes = [.default()]
                        v6.includedRoutes = [.default()]
                        let dns = NEDNSSettings(servers:["1.1.1.1","2606:4700:4700::1111"])
                        dns.matchDomains = [""]
                        settings.dnsSettings = dns
                        let store = RouteStore(root: try Vault.folder())
                        let lease = try store.lease()
                        if let snapshot = try store.current() {
                            let rules = try JSONDecoder().decode(VPNRules.self, from: snapshot)
                            guard core.prepareRules(snapshot), core.commitRules(rules.version) else {
                                throw CocoaError(.fileReadCorruptFile)
                            }
                        }
                        self.routeLease = lease
                    } else {
                        guard !configuration.includeAllNetworks else {
                            throw CocoaError(.fileReadCorruptFile)
                        }
                        try TelegramRoutes.apply(routes, ipv4: v4, ipv6: v6)
                        let port = core.telegramProxyPort()
                        if port > 0 {
                            let proxy = NEProxySettings()
                            proxy.httpsEnabled = true
                            proxy.httpsServer = NEProxyServer(address: "127.0.0.1", port: port)
                            proxy.matchDomains = core.telegramServices().split(separator: "\n").map(String.init)
                            proxy.excludeSimpleHostnames = true
                            settings.proxySettings = proxy
                        }
                        self.routeLease = nil
                    }
                } catch Vault.Failure.missingGroup {
                    // Legacy manual connections have no shared container. Full VPN only.
                } catch {
                    core.stop()
                    throw error
                }
                self.engine = core
                self.sent = 0
                self.received = 0
                settings.ipv4Settings = v4
                settings.ipv6Settings = v6
                self.setTunnelNetworkSettings(settings) { failure in
                    self.queue.async {
                        guard self.engine === core else { completionHandler(CancellationError()); return }
                        if let failure { core.stop(); self.engine = nil; self.routeLease = nil; completionHandler(failure); return }
                        self.input(core)
                        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                            // gomobile bridges every packet through Objective-C. Drain its
                            // temporary objects per read, even when the tunnel lives for hours.
                            while true {
                                let ok = autoreleasepool { () -> Bool in
                                    guard let packet = core.read(), !packet.isEmpty else {
                                        self?.queue.async { [weak self] in
                                            guard let self,self.engine === core else {return}
                                            core.stop()
                                            self.engine = nil; self.routeLease = nil
                                            self.cancelTunnelWithError(NSError(domain:"Nova.Core",code:2))
                                        }
                                        return false
                                    }
                                    let family = packet[0] >> 4 == 6 ? AF_INET6 : AF_INET
                                    guard let self else {core.stop();return false}
                                    return self.queue.sync {
                                        guard self.engine === core else { return false }
                                        if self.packetFlow.writePackets([packet],withProtocols:[NSNumber(value:family)]) {
                                            self.received &+= UInt64(packet.count)
                                        }
                                        return true
                                    }
                                }
                                if !ok { break }
                            }
                        }
                        completionHandler(nil)
                    }
                }
            } catch { completionHandler(error) }
        }
    }
    private func input(_ core: EngineTunnel) {
        packetFlow.readPackets { [weak self] packets,_ in
            guard let self else { return }
            self.queue.async {
                guard self.engine === core else { return }
                autoreleasepool {
                    for packet in packets { core.input(packet); self.sent &+= UInt64(packet.count) }
                }
                self.input(core)
            }
        }
    }
    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)? = nil) {
        if messageData.first == 9 {
            queue.async {
                if messageData == CellularProbe.stopMessage { self.cellularProbe.stop() }
                guard messageData == CellularProbe.pollMessage, self.engine != nil,
                      let results = self.cellularProbe.poll() else { completionHandler?(nil); return }
                completionHandler?(try? JSONEncoder().encode(results))
            }
            return
        }
        if messageData.first == 7 || messageData.first == 8 {
            guard messageData.count >= 37, messageData.count <= 8229,
                  let id = String(data: messageData[1..<37], encoding: .utf8), UUID(uuidString: id) != nil
            else { completionHandler?(nil); return }
            queue.async {
                guard let engine = self.engine else { completionHandler?(nil); return }
                if messageData.first == 8 {
                    engine.stopPing(id)
                    completionHandler?(nil)
                    return
                }
                DispatchQueue.global(qos: .utility).async {
                    let reply = engine.serverPing(id, request: Data(messageData.dropFirst(37)))
                    self.queue.async { completionHandler?(self.engine === engine ? reply : nil) }
                }
            }
            return
        }
        if messageData.first == 6 {
            guard messageData.count == 2, let action = messageData.last, action <= 2 else {
                completionHandler?(nil)
                return
            }
            queue.async { completionHandler?(self.engine?.routeJournal(Int(action))) }
            return
        }
        if messageData.first == 4 || messageData.first == 5 {
            queue.async {
                guard let engine = self.engine else { completionHandler?(nil); return }
                if messageData.first == 4 {
                    guard self.routeLease != nil, messageData.count == 37,
                          let id = UUID(uuidString: String(decoding: messageData.dropFirst(), as: UTF8.self))
                    else { completionHandler?(nil); return }
                    do {
                        try RouteStore(root: Vault.folder()).activate(id,
                            prepare: { engine.prepareRules($0) },
                            commit: { engine.commitRules($0) })
                    } catch { completionHandler?(nil); return }
                }
                completionHandler?(engine.routeStatus())
            }
            return
        }
        if messageData.first == 3, messageData.count == 42,
           let tag = String(data:Data(messageData.dropFirst()),encoding:.utf8) {
            queue.async {
                guard let engine = self.engine else {completionHandler?(nil);return}
                DispatchQueue.global(qos:.utility).async {
                    let reply = engine.checkOutbound(tag)
                    self.queue.async {completionHandler?(self.engine === engine ? reply : nil)}
                }
            }
            return
        }
        if messageData.first == 2, messageData.count <= 8193 {
            queue.async {
                guard let engine = self.engine else {completionHandler?(nil);return}
                DispatchQueue.global(qos:.utility).async {
                    completionHandler?(engine.probe(Data(messageData.dropFirst())))
                }
            }
            return
        }
        queue.async {
            var stats = [self.sent, self.received]
            // Only a tagged foreground request may trigger a reachability check.
            if messageData.count == 43, messageData.first == 1,
               messageData[1] == 2 || messageData[1] == 3,
               let tag = String(data: messageData.dropFirst(2), encoding: .utf8) {
                if let core = self.engine, !core.telegramRoutes().isEmpty {
                    let used = core.telegramUsed(messageData[1] == 3)
                    // A quota reply confirms the gateway, never general Internet access.
                    stats.append(used == -1 ? 0 : used < 0 ? 1 : 3)
                    stats.append(UInt64(max(0, used)))
                } else {
                    let state = self.engine?.internetStatus(tag, refresh: messageData[1] == 3) ?? 1
                    stats.append(UInt64(state))
                }
            }
            completionHandler?(try? JSONEncoder().encode(stats))
        }
    }
    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        queue.async { self.engine?.stop(); self.engine = nil; self.routeLease = nil; completionHandler() }
    }
}
