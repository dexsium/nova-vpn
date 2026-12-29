import SwiftUI
import NovaCore

struct ServiceNotice:View {
    @EnvironmentObject var m:Model
    let sub:Subscription
    let issue:ImportError
    let refresh: () -> Void
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            if case .deviceRequired = issue, let url = sub.source {
                Label("Для получения серверов нужен ID установки",systemImage:"iphone")
                    .font(.headline)
                Text("Провайдер проверяет лимит устройств. Повторно вставлять ссылку не нужно.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Получить серверы") {
                    if m.access.allowed(url) { refresh() }
                    else {m.askForID(url)}
                }.buttonStyle(.borderedProminent).disabled(!m.canRefresh)
            } else {
                Text(issue.errorDescription ?? "Подписка недоступна")
            }
        }
    }
}

struct SubscriptionControls: View {
    @EnvironmentObject var m:Model
    let sub:Subscription
    let nodes:[Endpoint]
    let work: Task<Void,Never>?
    let refresh: () -> Void
    var compact = false

    var body: some View {
        HStack(spacing:1) {
            if !compact {ServerVerticalRule().padding(.trailing,7)}
            if sub.source != nil {
                let refreshing = m.subscriptionActivity == .refreshing(sub.id)
                let canStop = refreshing && work != nil
                Button {
                    if refreshing { work?.cancel() } else { refresh() }
                } label:{
                    Image(systemName:canStop ? "stop.fill" : "arrow.clockwise")
                        .serverControl(active:refreshing)
                }.disabled(!canStop && !m.canRefresh)
                    .accessibilityLabel(canStop ? "Остановить обновление" : "Обновить подписку")
                    .accessibilityValue(refreshing ? "Идёт обновление" : "")
            }
            checkButton
        }.buttonStyle(.plain)
    }

    private var checkButton:some View {
        let ids = Set(nodes.map(\.id))
        let batch = ids.intersection(nodes.count == 1 ? m.checking : m.batchChecks)
        let running = !batch.isEmpty
        let eligible = nodes.contains { !m.checking.contains($0.id) && m.supportsPing($0) }
        return Button {
            if running {m.stopChecking(batch)} else {m.measure(nodes)}
        } label:{
            Image(systemName:running ? "stop.fill":"waveform.path.ecg").serverControl(active:running)
        }.disabled(!running && (!m.canPing || m.busy || sub.revoked || !eligible || m.diagnosticTask != nil || m.switching))
            .accessibilityLabel(running ? "Остановить проверку":"Проверить пинг серверов")
    }
}

private extension View {
    func serverControl(active:Bool) -> some View {
        font(.system(size:17,weight:.regular)).foregroundStyle(Color.serverLilac)
            .frame(width:34,height:32)
            .background(.white.opacity(0.035), in:RoundedRectangle(cornerRadius:7))
            .overlay(ServerButtonBorder(radius:7,color:Color.serverLilac.opacity(0.68),active:active))
            .frame(width:44,height:44).contentShape(Rectangle())
    }
}

// A moving highlight follows the actual rounded perimeter, even on wide ping buttons.
private struct ServerButtonBorder: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let radius: CGFloat
    let color: Color
    let active: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius:radius)
        let steady = active && reduceMotion
        ZStack {
            shape.strokeBorder(steady ? Color.serverMint : color, lineWidth:steady ? 1.6 : 0.75)
            if active && !reduceMotion {
                TimelineView(.animation(minimumInterval:1.0 / 30)) { frame in
                    Canvas { context, size in
                        let path = shape.inset(by:1).path(in:CGRect(origin:.zero,size:size))
                        let seconds = frame.date.timeIntervalSinceReferenceDate
                        let head = CGFloat((seconds / 1.25).truncatingRemainder(dividingBy:1))
                        // Wrap the tail across the path's starting point without a gap.
                        func trail(_ length:CGFloat) -> Path {
                            let start = head - length
                            var segment = path.trimmedPath(from:max(0,start),to:head)
                            if start < 0 {
                                segment.addPath(path.trimmedPath(from:1 + start,to:1))
                            }
                            return segment
                        }
                        for i in 1...8 {
                            let portion = CGFloat(i) / 8
                            context.stroke(trail(0.30 - 0.26 * portion),
                                           with:.color(Color.serverMint.opacity(0.25)),
                                           style:StrokeStyle(lineWidth:1 + portion,lineCap:.round))
                        }
                        context.stroke(trail(0.025),with:.color(.white),
                                       style:StrokeStyle(lineWidth:2,lineCap:.round))
                    }
                    .shadow(color:Color.serverMint,radius:3)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct SubscriptionMeter: View {
    @EnvironmentObject var m:Model
    @EnvironmentObject private var shop:Shop
    let sub:Subscription

    var compact = false
    var details: (() -> Void)? = nil

    private var membership:Cabinet.Membership? {
        guard shop.authorized, !shop.locked, let user = shop.profile else {return nil}
        return shop.plans.first { plan in
            m.library.shopRecords?[plan.libraryKey(userID:user.id)] == sub.id ||
            (sub.source != nil && shop.link(for:plan) == sub.source)
        }
    }

    var body:some View {
        let usage = SubscriptionTraffic(header:sub.usage,membership:membership)
        if let caption = usage.caption {
            VStack(alignment:.leading,spacing:9) {
                if !compact {Text("Расход трафика").font(.caption).foregroundStyle(.white).padding(.leading,3)}
                HStack(spacing:6) {
                    if usage.limitGB == 0 {
                        if let used = usage.usedCaption {
                            Text(used).fontWeight(.semibold)
                            Text("·")
                        }
                        Text("Безлимит").foregroundStyle(Color.serverMint)
                    } else {
                        Text(caption).fontWeight(.semibold)
                    }
                }
                .font(.subheadline.monospacedDigit()).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal,8).frame(maxWidth:.infinity,minHeight:30)
                .background {
                    GeometryReader { geo in
                        ZStack(alignment:.leading) {
                            LinearGradient(colors:compact ? [Color(red:0.29,green:0.18,blue:0.64),Color(red:0.14,green:0.29,blue:0.69),Color(red:0,green:0.49,blue:0.67)] : [Color(red:0.17,green:0.24,blue:0.45),Color(red:0.24,green:0.26,blue:0.52)],
                                           startPoint:.leading,endPoint:.trailing)
                            if let fraction = usage.fraction {
                                LinearGradient(colors:[.blue,.novaViolet],startPoint:.leading,endPoint:.trailing)
                                    .frame(width:geo.size.width*CGFloat(fraction))
                            }
                        }
                    }
                }.clipShape(Capsule())
                    .overlay(alignment:.trailing) {
                        if compact {Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(Color.serverMint).padding(.trailing,12)}
                    }
                    .overlay(Capsule().strokeBorder(Color.serverLilac.opacity(compact ? 0.6 : 0),lineWidth:0.8))
                    .contentShape(Capsule()).onTapGesture {details?()}
                    .accessibilityAddTraits(details == nil ? [] : .isButton)
            }.padding(.top,16).accessibilityElement(children:.combine)
        }
    }
}

struct PingIndicator: View {
    let latency: Latency

    var body: some View {
        Group {
            if case .milliseconds(let t) = latency {
                let count = t < 100 ? 4 : t < 200 ? 3 : t < 400 ? 2 : 1
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(0..<4, id: \.self) { i in
                        Capsule().fill(i < count ? (count >= 3 ? Color.novaMint : Color.orange) : Color.white.opacity(0.19))
                            .frame(width: 3, height: CGFloat(5 + i * 4))
                    }
                }
            } else {
                Image(systemName: latency == .timeout ? "clock.badge.exclamationmark" : "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
        }.accessibilityElement(children: .ignore).accessibilityLabel(latency.label)
    }
}

struct PingButton: View {
    @EnvironmentObject private var m: Model
    let node: Endpoint
    var serverTitle: String? = nil

    private var running: Bool { m.checking.contains(node.id) }
    private var accent: Color { node.isTelegram ? .cyan : .serverLilac }
    private var result: Latency? { m.latency[node.id] }
    private var color: Color {
        switch result {
        case .milliseconds(let t): return t < 150 ? .novaMint : .orange
        case nil, .cancelled: return .novaViolet
        case .limit: return .orange
        default: return .red
        }
    }

    var body: some View {
        Button {
            if running { m.stopChecking([node.id]) } else { m.measure([node]) }
        } label: {
            HStack(spacing:7) {
                if running {
                    Image(systemName:"stop.fill").font(.caption2).foregroundStyle(Color.serverMint)
                    Text("Стоп").font(.caption).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                } else if let result, result != .limit, m.pingSettings.display == .icon {
                    PingIndicator(latency:result)
                } else if let result {
                    let prefix = node.isTelegram || m.idle || m.pingSettings.method != .tcp ? "" : "VPN · "
                    Text(prefix + result.label)
                        .font(.caption.monospacedDigit().weight(.medium))
                        .lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(color)
                } else {
                    Image(systemName:"waveform.path.ecg")
                        .font(.system(size:15)).foregroundStyle(accent)
                    Text(node.isRTC ? "Интернет" : "Пинг")
                        .font(.caption).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .padding(.horizontal,5).frame(width:node.isRTC ? 86 : 72,height:29)
            .background(node.isTelegram ? Color.cyan.opacity(0.10) : Color.novaInk.opacity(0.16),
                        in: RoundedRectangle(cornerRadius: node.isTelegram ? 10 : 6))
            .overlay(ServerButtonBorder(radius:node.isTelegram ? 10 : 6,color:accent.opacity(0.82),active:running))
            .frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .disabled(!running && (!m.canPing || m.busy || m.switching || m.diagnosticTask != nil))
            .accessibilityLabel(running ? "Остановить проверку" : "Пинг, " + (serverTitle ?? node.displayName) + ", " + (node.isTelegram ? "MTProto" : m.pingSettings.method.title))
            .accessibilityValue(running ? "Идёт проверка" : (result?.label ?? "Не измерен"))
    }
}

struct ServerRow: View {
    @EnvironmentObject var m:Model
    @State private var confirmSwitch = false
    let row:ServerListing
    @Binding var tab:Int
    var compact = false
    private var node:Endpoint { row.node }
    private var selected:Bool { m.library.selected == row.id }
    private var favorite:Bool { m.library.favorites.contains(row.id) }
    private var details:String {
        let network = favorite && row.group != .other ? row.group.rawValue : ""
        return [network,node.kind.uppercased(),node.transport,node.security]
            .filter { !$0.isEmpty }.joined(separator:" · ")
    }
    var body:some View {
        HStack(spacing:8) {
            Button {
                if let reason = node.restriction {m.message = reason;return}
                if !m.idle {
                    if m.library.selected == node.id {tab = 0}
                    else {confirmSwitch = true}
                    return
                }
                m.library.selected = node.id
                m.save()
                tab = 0
            } label:{
                HStack(spacing:17) {
                    ServerFlag(flag:row.flag)
                    VStack(alignment:.leading,spacing:1) {
                        HStack(spacing:7) {
                            Text(row.title).font(.system(size:14,weight:.semibold))
                                .lineLimit(2).minimumScaleFactor(0.88)
                            if favorite {
                                Image(systemName:"star.fill").font(.caption2).foregroundStyle(.orange)
                            }
                        }.foregroundStyle(.white).padding(.bottom,1)
                        Text(details)
                            .font(.caption).foregroundStyle(Color.serverSecondary).lineLimit(2)
                        if let reason = node.restriction {Text(reason).font(.caption).foregroundStyle(.orange)}
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(.vertical,7).padding(.leading,compact ? 5 : 19)
                .frame(maxWidth:.infinity,minHeight:compact ? 58 : 64,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .confirmationDialog("Переключиться на \(row.title)?",isPresented:$confirmSwitch,titleVisibility:.visible) {
                    Button("Переключить сервер") {
                        tab = 0
                        Task {await m.toggle(switchTo:node)}
                    }
                    Button("Отмена",role:.cancel){}
                } message:{Text("Во время переподключения трафик может идти вне VPN. Если новый сервер не ответит, VPN останется отключён.")}
            if m.supportsPing(node) {
                PingButton(node:node, serverTitle:row.title)
            } else if node.isRTC {
                Label("RTC", systemImage: "video").font(.caption).foregroundStyle(.secondary)
            } else if node.kind == "hysteria2" {
                Text("UDP").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.trailing,compact ? 2 : 7)
        .background(alignment:.bottomLeading) {
            // Each divider also forms the top edge of the next row.
            // Keep all three layers in the same full-width bounds during a swipe.
            ZStack(alignment:.bottomLeading) {
                if selected {
                    LinearGradient(colors:[.white.opacity(0.085),Color(red:0.15,green:0.22,blue:0.48).opacity(0.68),.white.opacity(0.085)],
                                   startPoint:.leading,endPoint:.trailing)
                }
                Rectangle().fill(Color.serverRule).frame(height:0.55)
                if selected {
                    Rectangle().fill(Color.serverMint).frame(width:3)
                }
            }
            .allowsHitTesting(false)
        }
    }
}
