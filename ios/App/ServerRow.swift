import SwiftUI
import NovaCore

struct SubscriptionSummary: View {
    @EnvironmentObject var m:Model
    let sub:Subscription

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
                if m.checking.isEmpty {
                    Button("Проверить пинг") { m.measure(sub.snapshot.nodes) }
                        .disabled(!m.idle || m.busy || sub.revoked)
                } else {
                    Button("Стоп · \(m.checking.count)") {m.stopChecking()}
                }
            }.buttonStyle(.borderless)
            if !usage.isEmpty { Text(usage).font(.footnote) }
            Text("Время подключения TCP с учётом DNS. Проверяйте только доверенные узлы при отключённом VPN.")
                .foregroundStyle(.secondary).font(.caption)
        }
    }
}

struct ServerRow: View {
    @EnvironmentObject var m:Model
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
            Button { m.measure([node]) } label:{
                if m.checking.contains(node.id) { ProgressView().controlSize(.small) }
                else {
                    Text(m.latency[node.id]?.label ?? "Пинг")
                        .font(.subheadline.monospacedDigit().weight(.medium))
                        .foregroundStyle(color).padding(.horizontal,10).padding(.vertical,7)
                        .background(color.opacity(0.12),in:Capsule())
                }
            }.buttonStyle(.borderless).disabled(!m.checking.isEmpty)
                .accessibilityLabel("Пинг, " + node.name)
                .accessibilityValue(m.latency[node.id]?.label ?? "Не измерен")
        }.padding(.vertical,4)
    }
}
