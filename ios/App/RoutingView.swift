import SwiftUI
import NetworkExtension

private extension View {
    func routingPage(_ title: String) -> some View {
        self.navigationTitle(title)
            .toolbar(.visible, for: .navigationBar)
            .scrollContentBackground(.hidden).background(NightSky())
            .environment(\.colorScheme, .dark).tint(.novaViolet)
    }
}

struct VPNSettings: View {
    var body: some View {
        List {
            NavigationLink {
                RoutingView()
            } label: {
                Label("Маршрутизация", systemImage: "arrow.triangle.branch")
            }.listRowBackground(Color.white.opacity(0.08))
        }.routingPage("Настройки VPN")
    }
}

private struct RuleEdit: Identifiable {
    let kind: RouteList
    var original: String? = nil
    let id = UUID()
}

private struct RoutingFeedback: View {
    @EnvironmentObject private var routing: RoutingModel
    var body: some View {
        if routing.applying {
            HStack { ProgressView(); Text("Применяем настройки") }
        } else if let problem = routing.error {
            Text(problem).foregroundStyle(.orange).font(.footnote)
        }
    }
}

private struct RoutingView: View {
    @EnvironmentObject private var routing: RoutingModel
    @EnvironmentObject private var m: Model
    @State private var edit: RuleEdit?
    @State private var reset = false

    private func list(_ kind: RouteList, _ rules: VPNRules) -> some View {
        Section {
            NavigationLink {
                RuleListView(kind: kind)
            } label: {
                HStack {
                    Label(kind.title, systemImage: kind.icon)
                    Spacer()
                    Text(rules[kind].count.formatted()).monospacedDigit().foregroundStyle(Color.novaMuted)
                }
            }
            Button { edit = RuleEdit(kind: kind) } label: { Label("Добавить", systemImage: "plus") }
        }.listRowBackground(Color.white.opacity(0.08))
    }
    private func info(_ rules: VPNRules) -> String {
        switch m.status {
        case .connected:
            return routing.confirmed == rules.version ? "Ядро применило версию \(rules.version)" : "Версия \(rules.version) · нет подтверждения ядра"
        case .invalid, .disconnected:
            return "Версия \(rules.version) · при следующем подключении"
        default: return "Состояние VPN меняется"
        }
    }
    var body: some View {
        List {
            if let rules = routing.rules {
                Section {
                    Toggle("Белый список VPN", isOn: Binding(get: { rules.enabled }, set: { on in
                        var next = rules
                        next.enabled = on
                        Task { await routing.save(next, model: m) }
                    })).tint(.novaMint)
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Домены и IP-адреса из списка открываются через VPN. Остальной трафик идёт напрямую.")
                        RoutingFeedback()
                        if !routing.applying {
                            Text(info(rules))
                            if routing.error != nil {
                                Button("Проверить состояние") {
                                    routing.load()
                                    Task { _ = await routing.status(m) }
                                }
                            }
                        }
                    }
                }.listRowBackground(Color.white.opacity(0.08))
                list(.domains, rules)
                list(.ips, rules)
                Section {
                    Button { reset = true } label: {
                        Label("Восстановить список Jeton", systemImage: "arrow.counterclockwise")
                    }
                } footer: {
                    Text("После изменения правил открытые соединения закрываются. Для зашифрованного или нераспознанного имени маршрут определяется по IP.")
                }.listRowBackground(Color.white.opacity(0.08))
            } else {
                RoutingFeedback()
                Button("Повторить") { routing.load() }
            }
        }
        .routingPage("Маршрутизация")
        .disabled(routing.applying)
        .task(id: m.status.rawValue) { _ = await routing.status(m) }
        .sheet(item: $edit) { RuleEditor(edit: $0) }
        .alert("Восстановить список Jeton?", isPresented: $reset) {
            Button("Отмена", role: .cancel) {}
            Button("Восстановить", role: .destructive) { Task { await routing.restore(nil, model: m) } }
        } message: { Text("Ваши изменения в обоих списках будут заменены встроенными записями. Положение тумблера сохранится.") }
    }
}

private struct RuleListView: View {
    let kind: RouteList
    @EnvironmentObject private var routing: RoutingModel
    @EnvironmentObject private var m: Model
    @State private var edit: RuleEdit?
    @State private var query = ""
    @State private var reset = false

    private var entries: [String] {
        let all = routing.rules?[kind] ?? []
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty ? all : all.filter { $0.localizedCaseInsensitiveContains(q) }
    }
    private func remove(_ entry: String) {
        guard var next = routing.rules else { return }
        next[kind].removeAll { $0 == entry }
        Task { await routing.save(next, model: m) }
    }
    var body: some View {
        let values = entries
        return List {
            if values.isEmpty {
                Text(query.isEmpty ? "Список пуст" : "Ничего не найдено").foregroundStyle(Color.novaMuted)
            }
            ForEach(values, id: \.self) { entry in
                Button { edit = RuleEdit(kind: kind, original: entry) } label: {
                    HStack {
                        Text(entry).font(.system(.body, design: .monospaced)).multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "pencil").foregroundStyle(Color.novaMuted)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .swipeActions {
                        Button(role: .destructive) { remove(entry) } label: { Label("Удалить", systemImage: "trash") }
                    }
            }.listRowBackground(Color.white.opacity(0.08))
        }
        .safeAreaInset(edge: .top) {
            if routing.error != nil || routing.applying { RoutingFeedback().padding(10).background(.regularMaterial) }
        }
        .searchable(text: $query, prompt: "Поиск")
        .routingPage(kind.title)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button("Добавить") { edit = RuleEdit(kind: kind) }
                    Button("Восстановить список Jeton") { reset = true }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .disabled(routing.applying)
        .sheet(item: $edit) { RuleEditor(edit: $0) }
        .alert("Восстановить список Jeton?", isPresented: $reset) {
            Button("Отмена", role: .cancel) {}
            Button("Восстановить", role: .destructive) { Task { await routing.restore(kind, model: m) } }
        } message: { Text("Будут заменены только записи раздела «\(kind.title)».") }
    }
}

private struct RuleEditor: View {
    let edit: RuleEdit
    @EnvironmentObject private var routing: RoutingModel
    @EnvironmentObject private var m: Model
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var report: RouteReport?
    @State private var candidate: VPNRules?
    @State private var parsing = false
    @State private var invalid = false

    init(edit: RuleEdit) {
        self.edit = edit
        _text = State(initialValue: edit.original ?? "")
    }

    private func preview() async {
        guard var rules = routing.rules else { return }
        parsing = true
        defer { parsing = false }
        let source = text, kind = edit.kind
        var entries = rules[kind]
        let index = edit.original.flatMap { entries.firstIndex(of: $0) } ?? 0
        if let old = edit.original { entries.removeAll { $0 == old } }
        let existing = entries
        guard let result = await Task.detached(operation: {
            RouteReport.parse(kind, text: source, existing: existing)
        }).value else { invalid = true; return }
        report = result
        entries.insert(contentsOf: result.values, at: index)
        rules[kind] = entries
        if !result.values.isEmpty { candidate = rules }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextEditor(text: $text)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .font(.system(.body, design: .monospaced)).frame(minHeight: 140)
                        .onChange(of: text) { _ in report = nil; candidate = nil; invalid = false }
                } header: { Text(edit.kind.title) } footer: {
                    Text(edit.kind == .domains ? "По одному домену на строку. Поддомены учитываются автоматически." : "По одному IPv4, IPv6, CIDR или диапазону через дефис на строку.")
                }
                if let report {
                    Section {
                        Text("Принято \(report.values.count) · повторов \(report.duplicates) · ошибок \(report.issues.count)")
                        if candidate == nil { Text("Нет новых записей").foregroundStyle(.secondary) }
                        ForEach(report.issues, id: \.line) { issue in
                            Text("Строка \(issue.line) · \(issue.reason)").foregroundStyle(.orange)
                        }
                    } header: { Text("Результат проверки") }
                } else if invalid { Text("Не удалось проверить список. Вставьте меньше строк.").foregroundStyle(.orange) }
                if routing.applying || routing.error != nil { RoutingFeedback() }
            }
            .routingPage(edit.original == nil ? "Добавить" : "Изменить")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if let candidate {
                        Button("Сохранить") {
                            Task { if await routing.save(candidate, model: m) { dismiss() } }
                        }
                    } else {
                        Button("Проверить") { Task { await preview() } }.disabled(text.isEmpty || report != nil)
                    }
                }
            }
            .disabled(parsing || routing.applying)
        }
        .interactiveDismissDisabled(routing.applying)
    }
}

struct RouteDiagnostics: View {
    @EnvironmentObject private var routing: RoutingModel
    @EnvironmentObject private var m: Model
    @State private var snapshot: RouteStatus?

    private func problem(_ event: RouteStatus.Event) -> String {
        switch event.detail {
        case "timeout": return "Время ожидания истекло"
        case "route": return "Нет маршрута"
        case "interface": return "Сеть недоступна"
        case "refused": return "Соединение отклонено"
        case "reset": return "Соединение сброшено"
        case "denied": return "Доступ к сети запрещён"
        default: return event.transport.hasPrefix("DNS/") ? "Ошибка DNS" : "Ошибка соединения"
        }
    }
    private func reason(_ value: String) -> String {
        switch value {
        case "domain": return "Домен"
        case "ip": return "IP"
        case "all": return "Весь трафик"
        case "default": return "Вне списка"
        case "network-dns": return "DNS сети"
        case "nova-dns": return "DNS Nova"
        default: return "Имя не определено"
        }
    }
    private func route(_ value: String) -> String {
        switch value {
        case "vpn": return "VPN"
        case "direct": return "Напрямую"
        default: return "Остановлено"
        }
    }
    var body: some View {
        Section {
            if m.status == .connected, let status = snapshot {
                LabeledContent("Версия правил", value: String(status.version))
                if status.events.isEmpty { Text("Ожидание соединений").foregroundStyle(.secondary) }
                ForEach(status.events.indices, id: \.self) { index in
                    let event = status.events[index]
                    HStack {
                        VStack(alignment: .leading) {
                            Text(route(event.route)).foregroundStyle(event.route == "vpn" ? Color.novaMint : Color.primary)
                            if event.failed {
                                Text(problem(event))
                                    .font(.caption).foregroundStyle(.orange)
                            } else if event.transport.hasPrefix("DNS/") {
                                Text("Получен ответ DNS").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text(event.transport + " · " + reason(event.reason)).font(.subheadline)
                            if let family = event.family {
                                Text(event.bound == true ? family + " · интерфейс сети" : family)
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } else {
                Text(m.status == .connected ? "Ожидаем ответ ядра" : "Для просмотра маршрутов подключите VPN")
                    .foregroundStyle(.secondary)
            }
        } header: { Text("Маршрутизация") } footer: {
            Text("Последние решения ядра, новые сверху. Выбор пути не подтверждает доставку. Адреса и содержимое запросов не сохраняются.")
        }
        .task(id: m.status.rawValue) {
            snapshot = nil
            while !Task.isCancelled && m.status == .connected {
                let latest = await routing.status(m)
                if Task.isCancelled { return }
                snapshot = latest
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }
}
