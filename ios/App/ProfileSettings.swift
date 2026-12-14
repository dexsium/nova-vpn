import SwiftUI
import UIKit
import UserNotifications
import NovaCore

struct ProfileSettings: View {
    @EnvironmentObject private var m: Model
    @EnvironmentObject private var shop: Shop
    @Environment(\.openURL) private var openURL
    @ObservedObject private var alerts = NovaAlerts.shared

    private var notificationsAllowed: Bool {
        alerts.permission == .authorized || alerts.permission == .provisional || alerts.permission == .ephemeral
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                NovaPageHeading("Настройки").padding(.horizontal, 4)
                caption("VPN").padding(.top, 19)
                automaticVPN
                notificationSettings.padding(.top, 18)
                caption("О приложении").padding(.top, 26)
                about
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 22)
            .frame(maxWidth: 534)
            .frame(maxWidth: .infinity)
        }
        .background(SettingsNight())
        .font(.subheadline)
        .foregroundStyle(.white)
        .tint(Color.profileAccent)
        .environment(\.colorScheme, .dark)
        .novaPageNavigation("Настройки")
    }

    private func caption(_ title: String) -> some View {
        Text(title).font(.footnote.weight(.medium)).foregroundStyle(Color.novaMuted)
            .padding(.horizontal, 8).padding(.bottom, 10)
            .accessibilityAddTraits(.isHeader)
    }

    private var automaticVPN: some View {
        VStack(alignment: .leading, spacing: 8) {
            panel {
                Toggle(isOn: $m.library.onDemand) {
                    iconRow("power") {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Автоподключение").fontWeight(.medium)
                            Text("При следующем запуске VPN")
                                .font(.caption).foregroundStyle(Color.novaMuted)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Color.novaViolet)
                .onChange(of: m.library.onDemand) { _ in m.save() }
                .disabled(m.vpnNotice != nil || m.manualOnly)
                .padding(.vertical, 9)
                .frame(minHeight: 59)
            }
            if m.manualOnly {
                note("Автоподключение недоступно. Запускайте VPN вручную в приложении.")
            }
            if let notice = m.vpnNotice {
                note(m.provider == nil ? "VPN недоступен. Проверьте установку приложения." : notice)
            }
        }
    }

    private var notificationSettings: some View {
        VStack(alignment: .leading, spacing: 7) {
            panel {
                Button {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                } label: {
                    iconRow("bell") {
                        linkLabel("Уведомления", detail: alerts.permission == .denied ? "Выключены" : nil)
                    }
                    .frame(minHeight: 46).contentShape(Rectangle())
                }
                if notificationsAllowed {
                    rule
                    let signedIn = shop.profile != nil && !shop.locked
                    valueRow("Ответы поддержки", signedIn ? alerts.status.title : "Откройте профиль")
                        .padding(.leading, 55)
                    if signedIn, !alerts.remoteReady {
                        rule
                        Button {
                            Task { await shop.registerPush(force: true) }
                        } label: {
                            iconRow("arrow.clockwise") {
                                Text("Повторить регистрацию push")
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.vertical, 9)
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .disabled(alerts.status.busy || shop.changing)
                    }
                }
            }
            if notificationsAllowed, shop.profile != nil, !shop.locked, let detail = alerts.status.detail {
                note(detail)
            }
            note("Напоминания об окончании подписки приходят за 7, 3 и 1 день. Для push войдите в профиль. Если push недоступны, приложение проверит ответы при открытии и фоновом обновлении iOS. Для просмотра разблокируйте защищённый профиль.")
        }
        .buttonStyle(.plain)
    }

    private var about: some View {
        panel {
            valueRow("Установленная версия", Bundle.main.novaVersion)
            rule
            NavigationLink { AgentSettings() } label: { linkLabel("Агенты диагностики") }
            rule
            NavigationLink { Privacy(manageSubscriptions: true) } label: { linkLabel("Конфиденциальность") }
            rule
            valueRow("Xray", "26.3.27")
            rule
            valueRow("olcRTC", "0.17.0")
        }
        .buttonStyle(.plain)
    }

    private func panel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        return VStack(alignment: .leading, spacing: 0, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 17)
            .background(LinearGradient(colors: [Color.white.opacity(0.064), Color.white.opacity(0.029)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), in: shape)
            .overlay(shape.strokeBorder(Color.profileAccent.opacity(0.56), lineWidth: 0.6)
                .allowsHitTesting(false))
    }

    private func iconRow<Content: View>(_ symbol: String, @ViewBuilder label: () -> Content) -> some View {
        HStack(spacing: 0) {
            Image(systemName: symbol).font(.system(size: 19, weight: .medium))
                .foregroundStyle(Color.novaViolet).frame(width: 26.5)
                .accessibilityHidden(true)
            Rectangle().fill(Color.profileAccent.opacity(0.43))
                .frame(width: 0.5, height: 32).padding(.horizontal, 14).accessibilityHidden(true)
            label().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var rule: some View {
        Rectangle().fill(Color.novaMuted.opacity(0.42)).frame(height: 0.5)
            .accessibilityHidden(true)
    }

    private func valueRow(_ title: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                Text(title).fixedSize()
                Spacer(minLength: 0)
                Text(value).foregroundStyle(Color.novaMuted).fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                Text(value).foregroundStyle(Color.novaMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func linkLabel(_ title: String, detail: String? = nil) -> some View {
        HStack(spacing: 8) {
            Text(title).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let detail { Text(detail).foregroundStyle(Color.novaMuted) }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                .foregroundStyle(Color.novaMuted).accessibilityHidden(true)
        }
        .padding(.vertical, 9)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(Color.novaMuted)
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 5)
    }
}

private struct SettingsNight: View {
    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack {
                Color(red: 0.016, green: 0.034, blue: 0.077)
                RadialGradient(colors: [Color.blue.opacity(0.18), .clear],
                               center: UnitPoint(x: 0.58, y: 0.11), startRadius: 0, endRadius: width * 0.6)
                Ellipse()
                    .fill(LinearGradient(colors: [.clear, Color.blue.opacity(0.32), .clear],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: width * 0.84, height: width * 0.125)
                    .blur(radius: 21)
                    .rotationEffect(.degrees(-33))
                    .position(x: width * 0.69, y: width * 0.235)
            }
        }
        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}
