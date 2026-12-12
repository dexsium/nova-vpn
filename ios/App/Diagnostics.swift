import SwiftUI
import Network
import VisionKit
import NovaCore
import UIKit

extension Model {
    func testNode(_ network:String) {
        if let task = diagnosticTask {task.cancel();return}
        guard let (sub,node) = current,canPing,!busy,!sub.revoked else {return}
        stopChecking()
        let target = JournalTarget(sub,node)
        let path = network + " · " + route
        let attempt = UUID()
        log("tcp","Проверка началась",target:target,network:path,attempt:attempt,state:"started")
        diagnosticTask = Task {
            defer {diagnosticTask = nil}
            let (_,value,ms) = await Latency.timed(node)
            let result:Latency = Task.isCancelled ? .cancelled : value
            if result != .cancelled {latency[node.id] = value}
            log("tcp",result.summary,target:target,network:path,attempt:attempt,state:result.outcome,duration:ms)
        }
    }

    func testAgent(_ network:String) {
        if let task = agentTask {task.cancel();return}
        guard let agent = library.agent else {return}
        let target = JournalTarget(agent:agent.origin)
        let path = network + " · " + route
        let attempt = UUID()
        log("agent.http","Проверка началась",target:target,network:path,attempt:attempt,state:"started")
        agentTask = Task {
            defer {agentTask = nil}
            let start = ProcessInfo.processInfo.systemUptime
            var state = "failed"
            var result:String
            do {
                let seen = try await agent.probe()
                try Task.checkCancellation()
                state = seen ? "ok" : "unavailable"
                result = seen ? "Агент подтвердил получение запроса" : "Агент ответил без подтверждения события"
            } catch {
                if Task.isCancelled {result = "Проверка остановлена";state = "cancelled"}
                else if (error as? URLError)?.code == .timedOut {result = "Таймаут HTTPS";state = "timeout"}
                else if case ImportError.denied = error {result = "Агент отклонил запрос. Проверьте привязку."}
                else {result = "Нет подтверждения от агента"}
            }
            log("agent.http",result,start,target:target,network:path,attempt:attempt,state:state)
        }
    }
}

struct Diagnostics:View {
    @EnvironmentObject var m:Model
    @Binding var tab:Int
    @State private var path = "Сеть определяется"
    @State private var monitor = NWPathMonitor()
    var body:some View {
        NavigationStack {
            List {
                Section {
                    if let (sub,node) = m.current {
                        VStack(alignment:.leading,spacing:5) {
                            Text(sub.title).font(.caption).foregroundStyle(.secondary)
                            Text(node.name).font(.headline)
                            Text(node.address).font(.subheadline.monospaced()).textSelection(.enabled)
                            Text(node.transport.uppercased()+" · "+node.security.uppercased()).font(.caption)
                        }
                        Button("Сменить сервер") {tab = 1}.disabled(m.busy)
                        Label(path,systemImage:"network")
                        Text(m.route).font(.footnote).foregroundStyle(.secondary)
                        Button {m.testNode(path)} label:{
                            Label(m.diagnosticTask == nil ? "Проверить сервер" : "Остановить проверку",
                                  systemImage:m.diagnosticTask == nil ? "waveform.path.ecg" : "stop.circle")
                        }.disabled(!m.canPing || m.busy || sub.revoked)
                        if let e = m.library.history.first(where:{$0.stage == "tcp" && $0.target == m.currentTarget}) {
                            EventResult(event:e)
                        }
                    } else {
                        Button("Выбрать VPN-сервер") {tab = 1}
                    }
                } header:{ Text("VPN-сервер") } footer:{
                    Text("Проверяется открытие TCP-соединения. Для этого агент не нужен. Результат не подтверждает доступ в интернет через VPN.")
                }
                Button {tab = 3} label:{Label("Открыть журнал",systemImage:"list.bullet.rectangle")}
                Section {
                    if let a = m.library.agent {
                        Text(a.origin.host ?? "").font(.headline)
                        Button(m.agentTask == nil ? "Проверить агента" : "Остановить проверку агента") {m.testAgent(path)}
                        if let e = m.library.history.first(where:{$0.stage == "agent.http" && $0.target == JournalTarget(agent:a.origin)}) {
                            EventResult(event:e)
                        }
                    } else {
                        Text("Работает проверка с iPhone. Для подтверждения запроса с VPS привяжите его по QR-коду.")
                    }
                    NavigationLink(m.library.agent == nil ? "Привязать агента по QR" : "Выбрать или добавить агента") {AgentSettings()}
                } header:{Text("Агент диагностики · необязательно")} footer:{
                    Text("Агент проверяется отдельно по HTTPS. Его ответ не подтверждает работу VPN-сервера.")
                }
                Section("Последние события") {ForEach(m.library.history.prefix(5)) {Row(event:$0)}}
            }.navigationTitle("Диагностика")
            .onAppear {
                monitor = NWPathMonitor()
                monitor.pathUpdateHandler = { p in
                    let name = p.usesInterfaceType(.wifi) ? "Wi-Fi" : p.usesInterfaceType(.cellular) ? "Сотовая сеть" : "Другая сеть"
                    DispatchQueue.main.async {path = p.status == .satisfied ? name : "Нет маршрута"}
                }
                monitor.start(queue:.global())
            }.onDisappear {monitor.cancel()}
        }
    }
}

struct AgentSettings:View {
    @EnvironmentObject var m:Model
    @State private var scan = false
    @State private var pairing:Pairing?
    @State private var busy = false
    var body:some View {
        Form {
            Section("Серверы диагностики") {
                ForEach(m.library.agents,id:\.origin) { a in
                    Button {m.library.selectAgent(a);m.save()} label:{
                        Label(a.origin.host ?? "",systemImage:a.origin == m.library.agent?.origin ? "checkmark.circle.fill" : "circle")
                    }.swipeActions {
                        Button("Отозвать доступ",role:.destructive) {
                            busy = true
                            Task {
                                defer {busy = false}
                                do {
                                    _ = try await a.call("device",verb:"DELETE")
                                    m.library.removeAgent(a)
                                    m.log("agent.pair","Доступ отозван",target:JournalTarget(agent:a.origin))
                                } catch {m.message = "Не удалось подтвердить отзыв."}
                            }
                        }
                    }
                }
                if m.library.agents.isEmpty {Text("Привязанных агентов пока нет.")}
            }.disabled(busy || m.agentTask != nil)
            Section {
                if m.sessionOnly { Text("Для привязки нужен доступ к защищённому хранилищу.") }
                else {
                    Button("Сканировать QR-код") {scan = true}
                        .disabled(!DataScannerViewController.isSupported || !DataScannerViewController.isAvailable)
                    if let p = pairing {
                        Text(p.origin.absoluteString).font(.footnote)
                        Button("Разрешить привязку") {
                            busy = true
                            Task {
                                defer {pairing = nil;busy = false}
                                do {
                                    var a = Agent(origin:p.origin,token:"")
                                    let reply = try await a.call("pair",body:["secret":p.secret])
                                    guard let token = reply["token"] as? String,!token.isEmpty else {throw ImportError.invalid}
                                    a.token = token
                                    m.library.selectAgent(a)
                                    m.log("agent.pair","Агент привязан",target:JournalTarget(agent:a.origin))
                                    if m.sessionOnly {m.message = "Не удалось сохранить привязку на устройстве."}
                                } catch {m.message = "Не удалось привязать агента. Проверьте HTTPS и срок действия QR-кода."}
                            }
                        }
                    }
                }
            } header:{Text("Добавить агента")} footer:{
                Text("Откройте одноразовый QR-код агента на компьютере. Срок действия — 5 минут. Для каждого VPS нужен отдельный код. Агент получает случайные номера проверок и время запроса. История хранится 24 часа. Чтобы отозвать доступ, смахните строку влево.")
            }.disabled(busy || m.agentTask != nil)
        }.navigationTitle("Агенты").sheet(isPresented:$scan) {
            Scanner { text in
                scan = false
                pairing = nil
                guard let p = try? JSONDecoder().decode(Pairing.self,from:Data(text.utf8)),
                      SourceAccess.origin(p.origin) != nil,p.origin.query == nil,
                      p.origin.path.isEmpty || p.origin.path == "/",
                      p.secret.count == 64,p.secret.allSatisfy({$0.isHexDigit}) else {m.message = "Неверный QR-код агента.";return}
                guard !m.library.agents.contains(where:{$0.origin == p.origin}) else {m.message = "Этот агент уже привязан.";return}
                pairing = p
            }
        }
    }
}

extension Bundle {
    var novaVersion:String {
        let name = object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "?"
        let number = object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? ""
        return name + " · b" + (Int(number).map { String(format:"%03d",$0) } ?? "?")
    }
}

private struct InstallationInfo:View {
    @EnvironmentObject var m:Model
    private let app = Bundle.main
    private var shared:Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:Vault.group) != nil
    }
    var body:some View {
        Section {
            LabeledContent("Nova VPN",value:app.novaVersion)
            LabeledContent("App Group приложения",value:shared ? "Доступна" : "Нет доступа")
            LabeledContent("PacketTunnel.appex",value:m.provider == nil ? "Не найдено" : "Найдено")
            Text(app.bundleIdentifier ?? "Нет Bundle ID").font(.caption).textSelection(.enabled)
            if let provider = m.provider {
                Text(provider).font(.caption).textSelection(.enabled)
            }
        } header: { Text("Установленная версия") } footer: {
            Text("Наличие расширения не подтверждает права его подписи. Для проверки запустите VPN из приложения.")
        }
    }
}

struct Settings:View {
    @EnvironmentObject var m:Model
    var body:some View {
        NavigationStack {
            Form {
                Section("VPN") {
                    Toggle("Автоподключение при следующем запуске VPN",isOn:$m.library.onDemand).onChange(of:m.library.onDemand){_ in m.save()}.disabled(m.vpnNotice != nil || m.manualOnly)
                    if m.manualOnly {
                        Text("Доступен ручной запуск из Nova VPN. Для автоподключения приложению и расширению нужна общая группа \(Vault.group) и общая связка ключей.").font(.footnote)
                    }
                    if let notice = m.vpnNotice { Text(notice).font(.footnote) }
                }
                InstallationInfo()
                if !m.access.allowedOrigins.isEmpty {
                    Section {
                        ForEach(m.access.allowedOrigins,id:\.self) { origin in
                            VStack(alignment:.leading,spacing:6) {
                                Text(origin).font(.subheadline)
                                Button("Отключить передачу ID",role:.destructive) {m.revoke(origin)}
                                    .disabled(m.busy)
                            }
                        }
                    } header: { Text("ID установки для подписок") } footer: {
                        Text("Отключение действует для всех подписок указанного источника. ID остаётся в зашифрованном хранилище для повторного включения. Место в лимите освобождается у провайдера.")
                    }
                }
                NavigationLink("Агенты диагностики") {AgentSettings()}
                NavigationLink("Конфиденциальность") {Privacy()}
                Text("Xray 26.3.27")
            }.navigationTitle("Настройки")
        }
    }
}
