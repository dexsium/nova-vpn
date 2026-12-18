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
        ZStack(alignment: .topTrailing) {
            Button(action: select) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "paperplane.fill").font(.title3)
                            .foregroundStyle(.white).frame(width: 40, height: 40)
                            .background(LinearGradient(colors: [.cyan, .blue], startPoint: .topLeading,
                                                       endPoint: .bottomTrailing), in: Circle())
                            .overlay(alignment: .bottomTrailing) {
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(Color.novaMint, Color.novaInk)
                                        .offset(x: 2, y: 2)
                                }
                            }
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(node.name).font(.headline).foregroundStyle(.white)
                                .minimumScaleFactor(0.85)
                            Text("Без подписки · 50 МБ в сутки").font(.footnote.weight(.medium))
                                .foregroundStyle(Color.novaMint)
                        }
                    }
                    .padding(.trailing, 80).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    if selected, m.status == .connected, let used = m.telegramUsed {
                        ProgressView(value: Double(used), total: Double(TelegramQuota.limit))
                            .tint(used >= TelegramQuota.limit ? .orange : .cyan)
                        Text(used >= TelegramQuota.limit ? "Лимит исчерпан" : "Осталось " + TelegramQuota.remaining(used))
                            .font(.subheadline.weight(.medium)).monospacedDigit()
                    }
                    Text("Через VPN идёт только трафик Telegram. Остальные подключения идут напрямую.")
                        .font(.footnote).foregroundStyle(Color.novaMuted).fixedSize(horizontal: false, vertical: true)
                    Label("Лимит обновляется в 00:00 по МСК", systemImage: "clock")
                        .font(.footnote.weight(.medium)).foregroundStyle(Color.novaIce)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).multilineTextAlignment(.leading)
            .disabled(m.busy || m.restoring || !m.canPing || m.switching)
            .accessibilityAddTraits(selected ? .isSelected : [])
            PingButton(node: node)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(GlassPanel(emphasized: selected))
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
