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
                }.buttonStyle(.borderedProminent).disabled(m.busy || !m.idle)
            } else {
                Text(issue.errorDescription ?? "Подписка недоступна")
            }
        }
    }
}

struct SubscriptionSummary: View {
    @EnvironmentObject var m:Model
    let sub:Subscription
    @Binding var work:Task<Void,Never>?
    @State private var refreshing = false

    private var usage:String {
        var numbers:[String:Int64] = [:]
        for pair in (sub.usage ?? "").split(separator:";") {
            let parts = pair.split(separator:"=",maxSplits:1)
            if parts.count == 2,let n = Int64(parts[1].trimmingCharacters(in:.whitespaces)),n >= 0 {
                numbers[parts[0].trimmingCharacters(in:.whitespaces).lowercased()] = n
            }
        }
        var values:[String] = []
        if let up = numbers["upload"],let down = numbers["download"], up <= Int64.max-down {
            values.append(ByteCountFormatter.string(fromByteCount:up+down,countStyle:.file))
        }
        if let limit = numbers["total"],limit > 0 {
            values.append("Лимит " + ByteCountFormatter.string(fromByteCount:limit,countStyle:.file))
        }
        if let t = numbers["expire"],t > 0,t < 253402300800 {
            values.append("До " + Date(timeIntervalSince1970:Double(t)).formatted(date:.abbreviated,time:.omitted))
        }
        return values.joined(separator:" · ")
    }
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Label("Серверы · \(sub.snapshot.nodes.count)",systemImage:"server.rack").font(.subheadline)
                Spacer()
                if let url = sub.source {
                    Button {
                        refreshing = true
                        work = Task {
                            defer {refreshing = false}
                            await m.load(url.absoluteString,replacing:sub)
                        }
                    } label:{
                        ZStack {
                            if refreshing {ProgressView()}
                            else {Image(systemName:"arrow.clockwise")}
                        }.frame(width:44,height:44).background(.indigo.opacity(0.13),in:Circle())
                    }.disabled(m.busy || !m.idle)
                        .accessibilityLabel("Обновить подписку")
                }
                let count = sub.snapshot.nodes.filter {m.checking.contains($0.id)}.count
                let rtcID = m.activeRTC?.id
                let eligible = sub.snapshot.nodes.contains { $0.supportsTCPProbe || $0.id == rtcID }
                Button {
                    if count > 0 {m.stopChecking()} else {m.measure(sub.snapshot.nodes)}
                } label:{
                    Image(systemName:count == 0 ? "waveform.path.ecg" : "stop.fill")
                        .frame(width:44,height:44).background(.indigo.opacity(0.13),in:Circle())
                }.disabled(!m.canPing || m.busy || sub.revoked || !eligible || m.diagnosticTask != nil || (!m.checking.isEmpty && count == 0))
                    .accessibilityLabel(count == 0 ? "Проверить пинг" : "Остановить проверку")
            }.buttonStyle(.borderless)
            if !usage.isEmpty { Text(usage).font(.footnote) }
            if let url = sub.source,m.access.allowed(url) {
                Label("ID установки разрешён",systemImage:"iphone").font(.caption).foregroundStyle(.secondary)
            }
            if sub.snapshot.nodes.contains(where:{$0.isRTC}) {
                Text("olcRTC · пинг интернета доступен после подключения. Измеряется время HTTPS-запроса через выбранный туннель до cp.cloudflare.com.")
                    .foregroundStyle(.secondary).font(.caption)
            }
            if sub.snapshot.nodes.contains(where:{$0.supportsTCPProbe}) {
                Text("Время подключения TCP с учётом DNS. \(m.route).")
                    .foregroundStyle(.secondary).font(.caption)
            }
        }
    }
}

struct InternetPing:View {
    @EnvironmentObject private var m:Model
    let node:Endpoint
    private var running:Bool {m.checking.contains(node.id)}
    private var value:String {
        switch m.latency[node.id] {
        case .milliseconds(let ms):return "\(ms) мс"
        case .timeout:return "Таймаут"
        case .failed:return "Ошибка"
        default:return "Интернет"
        }
    }
    var body:some View {
        Button {
            if running {m.stopChecking()} else {m.measure([node])}
        } label:{
            HStack(spacing:5) {
                if running {ProgressView().controlSize(.small)}
                Label(running ? "Стоп" : value,systemImage:running ? "stop.fill" : "globe")
            }.font(.subheadline.monospacedDigit().weight(.medium))
                .padding(.horizontal,10).padding(.vertical,8)
                .background(Color.indigo.opacity(0.13),in:Capsule())
                .frame(minHeight:44)
        }.buttonStyle(.borderless)
            .disabled(!running && (!m.checking.isEmpty || m.busy || m.diagnosticTask != nil || m.activeRTC?.id != node.id))
            .accessibilityLabel(running ? "Остановить проверку" : "Пинг интернета через " + node.name)
            .accessibilityValue(value)
    }
}

struct ServerRow: View {
    @EnvironmentObject var m:Model
    @State private var confirmSwitch = false
    let node:Endpoint
    @Binding var tab:Int
    var color:Color {
        switch m.latency[node.id] {
        case .milliseconds(let t): return t < 150 ? .green : .orange
        case .failed, .timeout: return .red
        default:return .indigo
        }
    }
    var body:some View {
        HStack(spacing:10) {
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
                        .foregroundStyle(m.library.selected == node.id ? Color.indigo : Color.secondary)
                    VStack(alignment:.leading,spacing:4) {
                        HStack(spacing:4) {
                            Text(node.name).font(.headline).foregroundStyle(.primary)
                            if m.library.favorites.contains(node.id) {Image(systemName:"star.fill").foregroundStyle(.orange)}
                        }
                        if node.name != node.host {Text(node.address).font(.caption).foregroundStyle(.secondary)}
                        Text([node.kind.uppercased(),node.transport,node.security].joined(separator:" · ")).font(.caption).foregroundStyle(.secondary)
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
            if node.isRTC {
                if m.activeRTC?.id == node.id {InternetPing(node:node)}
                else {Label("RTC",systemImage:"video").font(.caption).foregroundStyle(.secondary)}
            } else if node.kind == "hysteria2" {
                Text("UDP").font(.caption).foregroundStyle(.secondary)
            } else {
                Button { m.measure([node]) } label:{
                    if m.checking.contains(node.id) { ProgressView().controlSize(.small) }
                    else {
                        Text((m.idle ? "" : "VPN · ") + (m.latency[node.id]?.label ?? "Пинг"))
                            .font(.subheadline.monospacedDigit().weight(.medium))
                            .foregroundStyle(color).padding(.horizontal,10).padding(.vertical,7)
                            .background(color.opacity(0.12),in:Capsule())
                    }
                }.buttonStyle(.borderless).disabled(!m.checking.isEmpty || m.diagnosticTask != nil)
                    .accessibilityLabel("Пинг, " + node.name)
                    .accessibilityValue(m.latency[node.id]?.label ?? "Не измерен")
            }
        }.padding(.vertical,4)
    }
}
