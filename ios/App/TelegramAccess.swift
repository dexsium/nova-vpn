import SwiftUI
import NetworkExtension
import NovaCore

extension TelegramServer {
    func configuration() throws -> Data {
        let seed = try Vault.telegramSeed()
        guard seed.count == 32 else { throw CocoaError(.fileReadCorruptFile) }
        let profile = ["endpoint": endpoint, "seed": seed.base64EncodedString(), "tag": node.outboundTag]
        return try JSONSerialization.data(withJSONObject: ["telegram": profile])
    }
}

struct TelegramCard: View {
    @EnvironmentObject private var m: Model
    let node: Endpoint
    @Binding var tab: Int
    @State private var confirmSwitch = false
    private var selected: Bool { m.current?.1.isTelegram == true }

    private func select() {
        if !m.idle && !selected {
            confirmSwitch = true
            return
        }
        m.library.selected = node.id
        m.save()
        tab = 0
    }

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: "paperplane.fill").font(.title3)
                        .foregroundStyle(.white).frame(width: 42, height: 42)
                        .background(LinearGradient(colors: [.cyan, .blue], startPoint: .topLeading,
                                                   endPoint: .bottomTrailing), in: Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        Text(node.name).font(.headline).foregroundStyle(.white)
                        Text("Без подписки · 50 МБ в сутки").font(.subheadline).foregroundStyle(Color.novaMint)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(selected ? Color.novaViolet : .white.opacity(0.8))
                }
                if selected, m.status == .connected, let used = m.telegramUsed {
                    ProgressView(value: Double(used), total: Double(TelegramQuota.limit))
                        .tint(used >= TelegramQuota.limit ? .orange : Color.novaViolet)
                    Text(used >= TelegramQuota.limit ? "Лимит исчерпан" : "Осталось " + TelegramQuota.remaining(used))
                        .font(.subheadline.weight(.medium)).monospacedDigit()
                }
                Text("Через VPN идут только подключения к сети Telegram. Остальной трафик идёт напрямую.\nЛимит обновляется в 00:00 по Омску.")
                    .font(.footnote).foregroundStyle(Color.novaMuted).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(GlassPanel()).contentShape(Rectangle())
        }
        .buttonStyle(.plain).multilineTextAlignment(.leading)
        .disabled(m.busy || m.restoring || !m.canPing || m.switching)
        .accessibilityValue(selected ? "Выбрано" : "Выбрать сервер")
        .alert("Переключиться на Telegram?", isPresented: $confirmSwitch) {
            Button("Переключиться") {
                tab = 0
                Task { await m.toggle(switchTo: node) }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Приложения за пределами сети Telegram будут подключаться напрямую.")
        }
    }
}
