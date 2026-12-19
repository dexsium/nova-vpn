import SwiftUI
import NovaCore
import NetworkExtension

struct ConfigurationTest:View {
    @EnvironmentObject private var m:Model
    @State private var link = ""
    @State private var pending:Endpoint?
    @State private var note:String?
    @State private var importing = false
    private var locked:Bool { m.busy || !m.canPing || m.diagnosticTask != nil || m.agentTask != nil || importing }
    private func select(_ node:Endpoint) {
        note = nil
        if let reason = node.restriction {note = reason;return}
        if m.idle {m.library.selected = node.id;m.save()}
        else if m.status == .connected && m.current?.1.id != node.id {pending = node}
    }
    private func add() {
        let input = link.trimmingCharacters(in:.whitespacesAndNewlines)
        let singleLink = !input.contains(where:{$0.isWhitespace}) &&
            ["vless://","vmess://","trojan://","ss://","hy2://","hysteria2://"].contains(where:{input.hasPrefix($0)})
        guard input.hasPrefix("{") || input.hasPrefix("[") || input.hasPrefix("olcrtc://") || singleLink else {
            note = "Вставьте ссылку на сервер или один профиль Xray JSON."
            return
        }
        importing = true
        Task { @MainActor in
            defer {importing = false}
            do {
                let profile = try await Subscription.load(input)
                guard let node = profile.snapshot.nodes.first,profile.snapshot.nodes.count == 1,profile.snapshot.skipped == 0 else {
                    note = "Для списка профилей откройте «Серверы» и нажмите «+»."
                    return
                }
                if let reason = node.restriction {note = reason;return}
                _ = try profile.tunnelConfiguration(for:node)
                link = ""
                m.library.records.append(profile)
                m.save()
                select(node)
            } catch {
                note = (error as? ImportError)?.errorDescription ?? "Не удалось импортировать конфигурацию."
            }
        }
    }

    var body:some View {
        Section {
            if !m.library.records.isEmpty {
                Menu {
                    ForEach(m.library.records) {sub in
                        Menu(sub.title) {
                            ForEach(sub.snapshot.nodes) {node in
                                Button(node.name + " · " + node.address) {select(node)}
                            }
                        }.disabled(sub.revoked || sub.snapshot.serviceError != nil)
                    }
                } label:{Label("Выбрать VPN-сервер",systemImage:"server.rack")}
                .disabled(locked)
            }
            DisclosureGroup("Добавить конфигурацию") {
                SecureField("Ссылка или профиль Xray JSON",text:$link)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Сохранить в подписках и выбрать") {add()}.disabled(link.isEmpty || locked)
                Text("VLESS, VMess, Trojan, Shadowsocks, Hysteria 2 или olcRTC. Ссылка хранится в библиотеке Nova.").font(.footnote)
            }
            if let note {Text(note).foregroundStyle(.orange)}
        } header:{Text("Конфигурация")}
        .confirmationDialog("Переключить активный VPN на " + (pending?.name ?? "") + "?",
                            isPresented:Binding(get:{pending != nil},set:{if !$0 {pending = nil}}),
                            titleVisibility:.visible,presenting:pending) {node in
            Button("Переключить") {Task {await m.toggle(switchTo:node)}}
        } message:{_ in Text("Во время переключения трафик может идти вне VPN. Если подключение не удастся, VPN останется отключён.")}
        if let (sub,node) = m.current, !node.isTelegram {
            Section {
                Text(node.name).font(.headline)
                Text(node.address).font(.subheadline.monospaced())
                Text(node.kind.uppercased()+" · "+node.transport.uppercased()+" · "+node.security.uppercased())
                Text(m.state).font(.subheadline)
                Button(m.idle ? "Подключить VPN" : "Отключить VPN") {Task {await m.toggle()}}
                    .disabled(locked || (m.idle && sub.revoked))
                Button {
                    if let task = m.diagnosticTask {task.cancel()}
                    else {m.fullCheck(network:m.path,available:m.available,xrayOnly:true)}
                } label:{
                    Label(m.diagnosticTask == nil ? (node.isNovaLink ? "Проверить Nova Link" : "Проверить через Xray") : "Остановить проверку",
                          systemImage:m.diagnosticTask == nil ? "checkmark.shield" : "stop.circle")
                }.disabled(m.diagnosticTask == nil && (locked || m.status != .connected || sub.revoked))
                if m.diagnosticTask != nil {ProgressView("Идёт проверка…")}
            } header:{Text("Узел Nova VPN")} footer:{
                Text("Подключение включает системный VPN. Контрольный запрос HTTPS к cp.cloudflare.com идёт через выбранный узел. Агент не требуется. После проверки VPN остаётся включённым.")
            }
            let stage = node.isNovaLink ? "nova.https" : "xray"
            if let last = m.library.history.first(where:{$0.stage == stage && $0.state != "started" && $0.target == m.currentTarget}),
               let id = last.attempt {
                let events = m.library.history.filter {$0.attempt == id && $0.stage.hasPrefix(stage) && $0.state != "started"}
                Section("Последняя проверка") {
                    EventResult(event:last)
                    ForEach(events.filter {$0.stage == "xray.dial"}.reversed()) {event in EventResult(event:event)}
                    CopyLog(text:Journal.report(Array(events.reversed())),label:"Скопировать проверку")
                }
            }
        }
    }
}
