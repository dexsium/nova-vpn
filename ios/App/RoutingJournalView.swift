import SwiftUI
import NetworkExtension

struct RoutingJournalView: View {
    @EnvironmentObject private var routing: RoutingModel
    @EnvironmentObject private var m: Model
    @State private var snapshot: RouteStatus?
    @State private var filter = 0
    @State private var refresh = true
    @State private var busy = false
    @State private var failed = false
    @State private var clearing = false
    @State private var revision = 0

    private var active: Bool { m.status == .connected }
    private var pushSetting: String {
        guard active, let config = m.manager?.protocolConfiguration as? NETunnelProviderProtocol else {
            return "Параметры APNs недоступны"
        }
        guard #available(iOS 16.4, *), config.includeAllNetworks else {
            return "Системное исключение APNs не определено"
        }
        return config.excludeAPNs ? "iOS исключает APNs из этого VPN. Системные соединения push могут не попасть в журнал." :
            "В профиле VPN нет явного исключения APNs. Фактический маршрут зависит от правил."
    }
    private var summary: String {
        guard active, let snapshot else { return "" }
        let mode = snapshot.enabled ? "включён" : "выключен"
        let scope: String
        switch filter {
        case 1: scope = "Только ошибки"
        case 2: scope = "Только DNS"
        case 3: scope = "Только APNs"
        default: scope = "Все события"
        }
        var text = "Правила v\(snapshot.version) · список \(mode) · \(scope) · профиль · " + pushSetting
        if filter == 3 {
            text += "\nAPNs · " + (snapshot.events.isEmpty ? "Нет наблюдаемых записей. Это не доказывает отсутствие соединения." :
                "Получение данных не подтверждает доставку push на iPhone.")
        }
        return text
    }
    private var visible: [RouteStatus.Event] {
        let all = active ? (snapshot?.events ?? []) : []
        switch filter {
        case 1: return all.filter(\.failed)
        case 2: return all.filter { $0.transport.hasPrefix("DNS/") }
        default: return all
        }
    }

    private func update(_ action: Int = 0) async {
        guard active, !busy else { return }
        revision += 1
        let tick = revision
        if action != 0 { busy = true }
        defer { if action != 0 { busy = false } }
        let pushOnly = filter == 3
        let status = await routing.journal(m, action: action == 0 && pushOnly ? 2 : action)
        guard !Task.isCancelled, tick == revision, active else { return }
        failed = status == nil
        if let status { snapshot = status }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Picker("Показать", selection: $filter) {
                Text("Все").tag(0)
                Text("Ошибки").tag(1)
                Text("DNS").tag(2)
                Text("APNs").tag(3)
            }.pickerStyle(.segmented).disabled(busy)
            HStack(spacing: 12) {
                CopyLog(text: RouteReportText.make(visible, version: Bundle.main.novaVersion, context: visible.isEmpty && filter != 3 ? "" : summary),
                        label: "Скопировать журнал")
                Spacer(minLength: 0)
                Button {
                    refresh.toggle()
                    if !refresh { revision += 1 }
                } label: {
                    Image(systemName: refresh ? "pause.circle" : "play.circle").font(.title2)
                        .frame(width: 40, height: 40)
                }.disabled(!active || busy)
                    .accessibilityLabel(refresh ? "Приостановить обновление экрана" : "Возобновить обновление")
                Button(role: .destructive) { clearing = true } label: {
                    Image(systemName: "trash").frame(width: 40, height: 40)
                }.disabled(snapshot?.events.isEmpty != false || busy)
                    .accessibilityLabel("Очистить журнал маршрутизации")
            }
        }.padding(.horizontal, 18).padding(.top, 8).background(.ultraThinMaterial)
    }

    private var options: some View {
        Section {
            if filter == 3 {
                Text(pushSetting).font(.subheadline)
                Text("Здесь сохраняются до 24 событий APNs. Запрос DNS или init не подтверждает доставку push.").font(.footnote).foregroundStyle(.secondary)
            }
            Label("В копию попадут все видимые имена сайтов и IP, в том числе из фоновых приложений.", systemImage: "info.circle")
                .font(.footnote).foregroundStyle(.secondary)
            if !active {
                Text("Подключите VPN для записи событий.").foregroundStyle(.secondary)
            } else if failed {
                Text("Ядро не ответило. Показаны последние полученные данные.").foregroundStyle(.orange)
                Button("Обновить") { Task { await update() } }
            } else if !refresh {
                Text("Обновление экрана на паузе. Ядро продолжает запись.").foregroundStyle(.secondary)
            }
        } footer: {
            Text("До 96 событий текущего подключения хранятся в памяти. Имена видимых сайтов записываются автоматически. Одинаковый номер связывает попытки одного запроса. Для HTTPS видны только открытые метаданные. Буфер обмена доступен на этом iPhone 10 минут.")
        }.listRowBackground(Color.white.opacity(0.08))
    }

    var body: some View {
        let rows = visible
        return List {
            options
            Section("События · \(rows.count)") {
                if rows.isEmpty {
                    Text(snapshot == nil && active && !failed ? "Загрузка…" : "Нет записей по этому фильтру")
                        .foregroundStyle(.secondary)
                }
                ForEach(rows, id: \.id) { event in
                    RoutingJournalRow(event: event)
                        .listRowBackground(Color.white.opacity(0.065))
                }
            }
        }
        .navigationTitle("Журнал маршрутизации")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top, spacing: 0) { controls }
        .scrollContentBackground(.hidden).background(NightSky())
        .environment(\.colorScheme, .dark).tint(.novaViolet)
        .task(id: refresh && active) {
            guard active, refresh else { return }
            while !Task.isCancelled {
                await update()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
        .onChange(of: filter) { _ in
            revision += 1
            snapshot = nil
            Task { await update() }
        }
        .onDisappear { snapshot = nil; revision += 1 }
        .onChange(of: active) { connected in
            revision += 1
            snapshot = nil
            if connected { refresh = true }
        }
        .alert("Очистить журнал маршрутизации?", isPresented: $clearing) {
            Button("Отмена", role: .cancel) {}
            Button("Очистить", role: .destructive) {
                if active { Task { await update(1) } }
                else { snapshot = nil }
            }
        } message: { Text("Будут удалены записи всех фильтров. Основной журнал останется без изменений.") }
    }
}

private struct RoutingJournalRow: View {
    let event: RouteStatus.Event
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(event.moment.formatted(date: .omitted, time: .standard))
                Text(event.identity)
                Spacer()
                Text(event.network)
            }.font(.caption.monospacedDigit()).foregroundStyle(Color.novaMuted)
            Text(verbatim: event.site ?? "Домен неизвестен").font(.headline)
                .foregroundStyle(event.site == nil ? Color.secondary : Color.primary)
            if let address = event.addressLabel { Text(address).font(.caption.monospaced()).foregroundStyle(Color.novaMuted) }
            if let service = event.serviceLabel { Text(service).font(.subheadline.weight(.medium)).foregroundStyle(Color.novaIce) }
            Text(event.operation).font(.subheadline)
            Text(event.routeLabel + " · " + event.why).font(.subheadline)
                .foregroundStyle(event.route == "vpn" ? Color.novaMint : Color.novaIce)
            Text(event.step + " · " + event.result)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(event.failed ? Color.orange : Color.primary)
            HStack {
                Text(event.mode)
                Spacer()
                Text("\(event.ms ?? 0) мс")
            }.font(.caption).foregroundStyle(Color.novaMuted)
        }
        .padding(.vertical, 5)
    }
}
