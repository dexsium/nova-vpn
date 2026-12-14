import SwiftUI
import NovaCore
import NetworkExtension

private struct Candidate:Identifiable {
    let node:Endpoint
    let target:JournalTarget
    var id:UUID {node.id}
    var label:String {target.name + " · " + target.alias}
}

@MainActor
struct ComparisonView:View {
    @EnvironmentObject private var m:Model
    @State private var first:UUID?
    @State private var second:UUID?
    @State private var attempts:[UUID] = []
    @State private var task:Task<Void,Never>?
    @State private var notice = ""
    @State private var confirm = false
    @State private var stopping = false
    private var candidates:[Candidate] {
        var items:[Candidate] = []
        for sub in m.library.records where !sub.revoked && sub.snapshot.serviceError == nil {
            for n in sub.snapshot.nodes where n.restriction == nil && n.supportsTCPProbe {
                items.append(Candidate(node:n,target:JournalTarget(sub,n)))
            }
        }
        return items
    }
    private var mobile:Bool {m.available && JournalNetwork(snapshot:m.path) == .cellular}
    private var ready:Bool {
        first != nil && second != nil && first != second && m.library.agent != nil &&
        mobile && !m.busy && !m.library.onDemand && m.idle && m.agentTask == nil && m.diagnosticTask == nil
    }
    private func picker(_ title:String,_ selection:Binding<UUID?>) -> some View {
        Picker(title,selection:selection) {
            Text("Выбрать").tag(nil as UUID?)
            ForEach(candidates) {c in Text(c.label).tag(Optional(c.id))}
        }.pickerStyle(.navigationLink).disabled(task != nil)
    }
    private func suggest() {
        guard first == nil && second == nil else {return}
        let options = candidates
        var recent:[UUID] = []
        for event in m.library.history where event.stage == "network.path" && event.connection == .cellular {
            let hits = options.filter {$0.target.alias == event.target?.alias}
            if hits.count == 1,let hit = hits.first,!recent.contains(hit.id) {recent.append(hit.id)}
            if recent.count == 2 {first = recent[1];second = recent[0];return}
        }
    }
    var body:some View {
        List {
            NovaListHeading("Сравнение A → B → A")
            Section {
                picker("A", $first)
                picker("B", $second)
                if let a = m.library.agent {Text(a.title + " · " + a.journal.label)}
                else {Text("Сначала выберите агента в диагностике.")}
                Text(m.path)
                if !m.idle && task == nil {Text("Перед стартом отключите Nova VPN.")}
                if m.library.onDemand {Text("Выключите автоподключение в настройках Nova.")}
            } header:{Text("Два узла и один агент")} footer:{
                Text("Предложены два последних разных узла из сотовых проверок, если они сохранились. Отключите Wi-Fi, другие VPN и переключение сотовых данных. Используйте одну SIM. Nova проверяет тип сети, а не идентификатор SIM.")
            }
            Section {
                if task == nil {
                    Button("Запустить A → B → A") {confirm = true}.disabled(!ready)
                } else {
                    Button("Остановить",role:.destructive) {stop()}.disabled(stopping)
                }
                if !notice.isEmpty {Text(notice)}
            } footer:{
                Text("Для каждого узла сначала проверяется TCP без Nova, затем HTTPS к cp.cloudflare.com через Xray и отдельный запрос агенту. Между этапами трафик устройства может идти вне VPN. Оставьте экран открытым.")
            }
            ForEach(attempts,id:\.self) {id in
                let rows = m.library.history.filter {$0.attempt == id && $0.state != "started"}
                if let target = rows.first?.target {
                    Section {
                        Text(target.alias + " · №" + String(id.uuidString.prefix(8))).font(.caption.monospaced())
                        ComparisonResult(title:"Прямой TCP",event:rows.first{$0.stage == "tcp.direct"})
                        ComparisonResult(title:"HTTPS через Xray",event:rows.first{$0.stage == "xray"})
                        ComparisonResult(title:"HTTPS агента",event:rows.first{$0.stage == "agent.probe" || $0.stage == "agent.session"})
                    } header:{Text(target.name)}
                }
            }
            if !attempts.isEmpty {
                CopyLog(text:Journal.report(m.library.history.filter { e in
                    guard let id = e.attempt else {return false}
                    return attempts.contains(id)
                }.reversed().map{$0}),label:"Скопировать серию")
            }
        }
        .novaPageNavigation("Сравнение A → B → A")
        .onAppear {suggest()}
        .onChange(of:m.path) { value in
            let link = JournalNetwork(snapshot:value)
            if link == .wifi || link == .ethernet {stop()}
        }
        .onDisappear {stop()}
        .confirmationDialog("Nova подключит и отключит VPN несколько раз. Трафик между подключениями будет идти без Nova. В конце останется узел A.",isPresented:$confirm,titleVisibility:.visible) {
            Button("Начать сравнение") {start()}
        }
    }
    private func stop() {
        guard let task else {return}
        stopping = true
        task.cancel()
        m.diagnosticTask?.cancel()
    }
    private func start() {
        guard ready,task == nil,let a = candidates.first(where:{$0.id == first}),
              let b = candidates.first(where:{$0.id == second}),let agent = m.library.agent else {return}
        attempts = []
        stopping = false
        task = Task { @MainActor in
            defer {task = nil;stopping = false}
            do {
                for (index,c) in [a,b,a].enumerated() {
                    try Task.checkCancellation()
                    if index > 0 {
                        guard m.status == .connected else {throw CancellationError()}
                        notice = "Отключение перед прямой проверкой…"
                        await m.toggle()
                        try await waitFor(false)
                    }
                    guard mobile,m.idle,!m.busy,m.library.agent?.journal == agent.journal else {throw CancellationError()}
                    m.library.selected = c.id
                    m.save()
                    guard m.currentTarget == c.target else {throw CancellationError()}
                    let id = UUID()
                    attempts.append(id)
                    let network = m.path + " · " + m.route
                    notice = "\(index+1)/3 · " + c.target.name + " · прямой TCP"
                    m.log("tcp.direct","Проверка порта",target:c.target,network:network,attempt:id,state:"started",agent:agent.journal)
                    let (_,latency,elapsed) = await Latency.timed(c.node)
                    try Task.checkCancellation()
                    guard m.idle,mobile,m.currentTarget == c.target else {throw CancellationError()}
                    m.log("tcp.direct",latency.detail(active:false,port:c.node.port),target:c.target,network:network,
                          attempt:id,state:latency.outcome,duration:elapsed,agent:agent.journal)
                    notice = "\(index+1)/3 · " + c.target.name + " · подключение VPN"
                    await m.toggle()
                    try await waitFor(true)
                    guard m.currentTarget == c.target,m.library.agent?.journal == agent.journal,
                          m.diagnosticTask == nil else {throw CancellationError()}
                    notice = "\(index+1)/3 · " + c.target.name + " · Xray и агент"
                    m.fullCheck(network:m.path,available:m.available,attempt:id)
                    guard let check = m.diagnosticTask else {throw CancellationError()}
                    await check.value
                    try Task.checkCancellation()
                    guard !check.isCancelled,mobile,m.status == .connected,m.currentTarget == c.target,
                          m.library.agent?.journal == agent.journal else {throw CancellationError()}
                }
                notice = "Серия завершена. VPN оставлен на узле A."
            } catch {
                notice = "Серия прервана. Проверьте сотовую сеть, выбранный узел и статус VPN."
            }
        }
    }
    private func waitFor(_ connected:Bool) async throws {
        for _ in 0..<100 {
            try await Task.sleep(nanoseconds:200_000_000)
            if JournalNetwork(snapshot:m.path) == .wifi {throw CancellationError()}
            if mobile && (connected ? m.status == .connected : m.idle) {
                try await Task.sleep(nanoseconds:700_000_000)
                if mobile && (connected ? m.status == .connected : m.idle) {return}
            }
        }
        throw CancellationError()
    }
}

private struct ComparisonResult:View {
    let title:String
    let event:Entry?
    var body:some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.headline)
            if let event {EventResult(event:event)}
            else {Text("Нет результата").foregroundStyle(.secondary)}
        }
    }
}
