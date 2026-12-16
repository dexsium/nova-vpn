import SwiftUI
import NovaCore

struct ServiceNotice:View {
    @EnvironmentObject var m:Model
    let sub:Subscription
    let issue:ImportError
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            if case .deviceRequired = issue, let url = sub.source {
                Label("Для получения серверов нужен ID установки",systemImage:"iphone")
                    .font(.headline)
                Text("Провайдер проверяет лимит устройств. Повторно вставлять ссылку не нужно.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Получить серверы") {
                    if m.access.allowed(url) { Task {await m.load(url.absoluteString,replacing:sub)} }
                    else {m.askForID(url)}
                }.buttonStyle(.borderedProminent).disabled(!m.canRefresh)
            } else {
                Text(issue.errorDescription ?? "Подписка недоступна")
            }
        }
    }
}

struct SubscriptionSummary: View {
    @EnvironmentObject var m:Model
    @EnvironmentObject private var shop:Shop
    let sub:Subscription
    @Binding var work:Task<Void,Never>?
    @State private var refreshing = false

    private var membership:Cabinet.Membership? {
        guard shop.authorized, !shop.locked, let user = shop.profile else {return nil}
        return shop.plans.first { plan in
            m.library.shopRecords?[plan.libraryKey(userID:user.id)] == sub.id ||
            (sub.source != nil && shop.link(for:plan) == sub.source)
        }
    }

    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:4) {
                Image(systemName:"server.rack").font(.title3).foregroundStyle(Color.novaViolet)
                Text("Серверы · \(sub.snapshot.nodes.count)").font(.subheadline)
                    .padding(.leading,8).minimumScaleFactor(0.8)
                Spacer(minLength:0)
                if let url = sub.source {
                    Button {
                        refreshing = true
                        work = Task {
                            defer {refreshing = false}
                            await m.load(url.absoluteString,replacing:sub)
                        }
                    } label:{
                        ZStack {
                            if refreshing {ProgressView().controlSize(.small)}
                            else {Image(systemName:"arrow.clockwise")}
                        }.serverControl()
                    }.disabled(!m.canRefresh)
                        .accessibilityLabel("Обновить подписку")
                }
                checkButton
            }.buttonStyle(.borderless)
            let usage = SubscriptionTraffic(header:sub.usage,membership:membership)
            if let caption = usage.caption {
                TrafficMeter(caption:caption,fraction:usage.fraction)
            }
        }.padding(.top,8).padding(.bottom,9)
    }

    private var checkButton:some View {
        let running = sub.snapshot.nodes.contains {m.checking.contains($0.id)}
        let eligible = sub.snapshot.nodes.contains { m.supportsPing($0) }
        return Button {
            if running {m.stopChecking()} else {m.measure(sub.snapshot.nodes)}
        } label:{
            Image(systemName:running ? "stop.fill":"waveform.path.ecg").serverControl()
        }.disabled(!running && (!m.canPing || m.busy || sub.revoked || !eligible || m.diagnosticTask != nil || !m.checking.isEmpty))
            .accessibilityLabel(running ? "Остановить проверку":"Проверить пинг серверов")
    }
}

private extension View {
    func serverControl() -> some View {
        font(.body.weight(.medium)).foregroundStyle(Color(red:0.68,green:0.69,blue:1))
            .frame(width:37,height:37)
            .background(Color(red:0.14,green:0.24,blue:0.52).opacity(0.58),in:Circle())
            .frame(width:44,height:44).contentShape(Rectangle())
    }
}

private struct TrafficMeter:View {
    let caption:String
    let fraction:Double?
    @ScaledMetric(relativeTo:.caption) private var trackHeight:CGFloat = 16

    var body:some View {
        VStack(alignment:.leading,spacing:5) {
            Text("Расход трафика").font(.caption)
            if let fraction {
                Text(caption).font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.white).shadow(color:.black,radius:1.6,y:1)
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .padding(.horizontal,6).frame(maxWidth:.infinity,minHeight:trackHeight,alignment:.center)
                    .background {
                        GeometryReader { geo in
                            Capsule().fill(LinearGradient(colors:[Color(red:0.29,green:0.55,blue:1),.novaViolet],
                                                          startPoint:.leading,endPoint:.trailing))
                                .frame(width:geo.size.width * CGFloat(fraction))
                        }.background(Color.novaInk.opacity(0.56))
                    }
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.68),lineWidth:0.55))
            } else {
                Text(caption).font(.subheadline.monospacedDigit()).foregroundStyle(Color.novaIce)
            }
        }.accessibilityElement(children:.combine)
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

    private var running: Bool { m.checking.contains(node.id) }
    private var result: Latency? { m.latency[node.id] }
    private var color: Color {
        switch result {
        case .milliseconds(let t): return t < 150 ? .novaMint : .orange
        case nil, .cancelled: return .novaViolet
        default: return .red
        }
    }

    var body: some View {
        Button {
            if running { m.stopChecking() } else { m.measure([node]) }
        } label: {
            Group {
                if running {
                    ProgressView().controlSize(.small)
                } else if let result, m.pingSettings.display == .icon {
                    PingIndicator(latency: result)
                } else if m.pingSettings.display == .icon {
                    Image(systemName: "waveform.path.ecg").foregroundStyle(Color.novaViolet)
                } else {
                    let prefix = m.idle || m.pingSettings.method != .tcp ? "" : "VPN · "
                    Text(prefix + (result?.label ?? (node.isRTC ? "Интернет" : "Пинг")))
                        .font(.footnote.monospacedDigit().weight(.medium))
                        .lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(color)
                }
            }.padding(.horizontal, 9).frame(minWidth: 50, minHeight: 28)
                .background(Color(red: 0.13, green: 0.22, blue: 0.46).opacity(0.55), in: Capsule())
                .frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.borderless)
            .disabled(!running && (!m.checking.isEmpty || m.busy || m.switching || m.diagnosticTask != nil))
            .accessibilityLabel(running ? "Остановить проверку" : "Пинг, " + node.name + ", " + m.pingSettings.method.title)
            .accessibilityValue(result?.label ?? "Не измерен")
    }
}

struct ServerRow: View {
    @EnvironmentObject var m:Model
    @State private var confirmSwitch = false
    let node:Endpoint
    @Binding var tab:Int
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
                HStack(spacing:10) {
                    Image(systemName:m.library.selected == node.id ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(m.library.selected == node.id ? Color.novaViolet : Color.white.opacity(0.9))
                    VStack(alignment:.leading,spacing:3) {
                        HStack(spacing:4) {
                            Text(node.name).font(.subheadline.bold()).foregroundStyle(.primary)
                            if m.library.favorites.contains(node.id) {Image(systemName:"star.fill").foregroundStyle(.orange)}
                        }
                        Text(node.address).font(.caption).foregroundStyle(.white.opacity(0.86)).privacySensitive()
                        Text([node.kind.uppercased(),node.transport,node.security].filter { !$0.isEmpty }.joined(separator:" · ")).font(.caption).foregroundStyle(.white.opacity(0.82))
                        if let reason = node.restriction {Text(reason).font(.caption).foregroundStyle(.orange)}
                    }
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
                .confirmationDialog("Переключиться на \(node.name)?",isPresented:$confirmSwitch,titleVisibility:.visible) {
                    Button("Переключить сервер") {
                        tab = 0
                        Task {await m.toggle(switchTo:node)}
                    }
                    Button("Отмена",role:.cancel){}
                } message:{Text("Во время переподключения трафик может идти вне VPN. Если новый сервер не ответит, VPN останется отключён.")}
            if m.supportsPing(node) {
                PingButton(node: node)
            } else if node.isRTC {
                Label("RTC", systemImage: "video").font(.caption).foregroundStyle(.secondary)
            } else if node.kind == "hysteria2" {
                Text("UDP").font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.vertical,8)
    }
}
