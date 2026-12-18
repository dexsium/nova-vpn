import SwiftUI
import NovaCore

struct PingSettingsView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.dismiss) private var dismiss
    @State private var draftURL = PingSettings.defaultURL
    @State private var sliderValue: Double?
    @FocusState private var editingURL: Bool

    private var settings: PingSettings { model.pingSettings }
    private var validURL: String? { PingSettings.validatedURL(draftURL) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                NovaPageHeading("Настройки пинга").padding(.horizontal, 6)
                section("Протоколы пинга") {
                    ForEach(PingSettings.Method.allCases, id: \.self) { method in
                        if method != .get { divider }
                        Button {
                            model.pingSettings.method = method
                        } label: {
                            HStack {
                                Text(method.title)
                                Spacer()
                                if method == settings.method {
                                    Image(systemName: "checkmark").font(.body.bold()).foregroundStyle(Color.novaViolet)
                                }
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(method == settings.method ? .isSelected : [])
                    }
                }
                if settings.method.isProxy {
                    proxyOptions
                } else {
                    Text(settings.method == .icmp
                         ? "ICMP проверяет ответ сервера при выключенном Nova VPN. Некоторые серверы не отвечают на такие запросы."
                         : "Измеряется время подключения к TCP-порту сервера с учётом DNS. Для серверов Hysteria 2 выберите пинг через прокси.")
                        .font(.footnote).foregroundStyle(Color.novaMuted).padding(.horizontal, 8)
                }
                Text("Для «Доступа к Telegram» всегда проверяется ответ Telegram через бесплатный сервер. Пинг расходует часть суточного лимита.")
                    .font(.footnote).foregroundStyle(Color.novaMuted).padding(.horizontal, 8)
                section("Интерфейс") {
                    menu("Способ отображения", value: settings.display == .time ? "Время" : "Значок") {
                        Picker("Способ отображения", selection: $model.pingSettings.display) {
                            Text("Время").tag(PingSettings.Display.time)
                            Text("Значок").tag(PingSettings.Display.icon)
                        }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .background {
            Color(red: 0.035, green: 0.061, blue: 0.119)
                .overlay(RadialGradient(colors: [.blue.opacity(0.20), .clear],
                                        center: .topTrailing, startRadius: 0, endRadius: 300))
                .ignoresSafeArea()
        }
        .tint(.novaViolet)
        .environment(\.colorScheme, .dark)
        .toolbar(.visible, for: .navigationBar)
        .novaPageNavigation("Настройки пинга")
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left").font(.body.bold()).foregroundStyle(.white)
                        .frame(width: 32, height: 32).background(.white.opacity(0.09), in: Circle())
                }.accessibilityLabel("Назад")
            }
        }
        .onAppear { draftURL = settings.url }
        .onChange(of: editingURL) { focused in if !focused { commitURL() } }
        .onDisappear { commitURL() }
    }

    private func commitURL() {
        if let validURL, validURL != settings.url { model.pingSettings.url = validURL }
    }

    @ViewBuilder private var proxyOptions: some View {
        VStack(alignment: .leading, spacing: 8) {
            card {
                menu("Режим (via Proxy)", value: settings.mode.rawValue) {
                    Picker("Режим (via Proxy)", selection: $model.pingSettings.mode) {
                        ForEach(PingSettings.Mode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                }
                divider
                Toggle("Отключать Mux при пинге", isOn: $model.pingSettings.disableMux)
                    .tint(.blue).frame(minHeight: 48)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Default — один запрос до получения полного ответа.")
                Text("Double — два запроса без Keep-Alive.")
                Text("Keepalive — второй запрос использует уже открытое соединение, если сервер его сохранил.")
                Text("В Double и Keepalive показывается лучшее время из двух замеров.")
            }.font(.footnote).foregroundStyle(Color.white.opacity(0.77)).padding(.horizontal, 8)
        }
        section("Таймаут прокси-пинга") {
            let seconds = Int(sliderValue ?? Double(settings.timeout))
            Slider(value: Binding(get: { Double(seconds) }, set: { sliderValue = $0 }),
                   in: 5...15, step: 1, onEditingChanged: { editing in
                if !editing, let sliderValue {
                    model.pingSettings.timeout = Int(sliderValue)
                    self.sliderValue = nil
                }
            })
                .accessibilityLabel("Таймаут прокси-пинга")
                .accessibilityValue("\(seconds) с")
                .accessibilityAdjustableAction { direction in
                    model.pingSettings.timeout = min(15, max(5, seconds + (direction == .increment ? 1 : -1)))
                }
            HStack {
                Text("5 с")
                Spacer()
                Text("\(seconds) с")
                Spacer()
                Text("15 с")
            }.font(.subheadline.weight(.semibold).monospacedDigit()).padding(.bottom, 6).accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: 6) {
            section("Настройки URL-теста") {
                HStack {
                    TextField(PingSettings.defaultURL, text: $draftURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($editingURL).submitLabel(.done).onSubmit { editingURL = false }
                        .accessibilityLabel("URL для пинга через прокси")
                    if draftURL != PingSettings.defaultURL {
                        Button {
                            draftURL = PingSettings.defaultURL
                            commitURL()
                        } label: {
                            Image(systemName: "arrow.counterclockwise").frame(width: 32, height: 44)
                        }.accessibilityLabel("Восстановить URL по умолчанию")
                    }
                }.frame(minHeight: 46)
            }
            if validURL == nil {
                Text("Введите адрес HTTP или HTTPS без логина и пароля. Пока сохранён прежний адрес.")
                    .font(.footnote).foregroundStyle(.orange).padding(.horizontal, 8)
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(Color(red: 0.63, green: 0.73, blue: 0.9).opacity(0.44)).frame(height: 0.5)
    }

    private func menu<Content: View>(_ title: String, value: String, @ViewBuilder content: () -> Content) -> some View {
        Menu {
            content()
        } label: {
            HStack {
                Text(title).foregroundStyle(.white).multilineTextAlignment(.leading)
                Spacer()
                Text(value)
                Image(systemName: "chevron.up.chevron.down").font(.caption.bold())
            }.frame(minHeight: 46).contentShape(Rectangle())
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).foregroundStyle(Color.white.opacity(0.75))
                .padding(.horizontal, 6).accessibilityAddTraits(.isHeader)
            card(content: content)
        }
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return VStack(spacing: 0, content: content)
            .padding(.horizontal, 16).padding(.vertical, 4)
            .background(shape.fill(Color(red: 0.14, green: 0.18, blue: 0.27).opacity(0.85)))
            .overlay(shape.strokeBorder(Color(red: 0.55, green: 0.67, blue: 0.86).opacity(0.7), lineWidth: 0.65))
    }
}
