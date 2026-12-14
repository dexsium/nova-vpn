import SwiftUI
import VisionKit
import NovaCore
import UIKit
import NetworkExtension

extension Model {
    func testAgent(_ network:String) {
        if let task = agentTask {task.cancel();return}
        guard let agent = library.agent else {return}
        let target = JournalTarget(agent:agent.origin)
        let path = network + " · " + route
        let attempt = UUID()
        log("agent.http","Системный маршрут iOS · проверка началась",target:target,network:path,attempt:attempt,state:"started",agent:agent.journal)
        agentTask = Task {
            defer {agentTask = nil}
            let start = ProcessInfo.processInfo.systemUptime
            let startedAt = Date()
            var state = "failed"
            var result:String
            do {
                let seen = try await agent.probe(attempt:attempt)
                try Task.checkCancellation()
                state = seen ? "ok" : "unavailable"
                result = seen ? "Агент подтвердил получение запроса" : "Агент ответил без подтверждения события"
            } catch {
                if Task.isCancelled {result = "Проверка остановлена";state = "cancelled"}
                else {
                    if (error as? URLError)?.code == .timedOut || (error as? AgentReply)?.TimedOut == true {state = "timeout"}
                    result = agentFailure(error)
                    if scheduleWindow(agent:agent,attempt:attempt,started:startedAt,path:path,target:target,error:error) {
                        result += " · ожидается сверка TCP с VPS"
                    }
                }
            }
            log("agent.http","Системный маршрут iOS · " + result,start,target:target,network:path,attempt:attempt,state:state,agent:agent.journal)
        }
    }
}

struct Diagnostics:View {
    @EnvironmentObject var m:Model
    @Binding var tab:Int
    @State private var networkTests = false
    private var path:String {m.path}
    private var available:Bool {m.available}
    var body:some View {
        NavigationStack {
            List {
                NovaListHeading("Диагностика")
                Section {
                    if let (sub,node) = m.current {
                        VStack(alignment:.leading,spacing:5) {
                            Text(sub.title).font(.caption).foregroundStyle(.secondary)
                            Text(node.name).font(.headline)
                            Text(JournalTarget(sub,node).alias).font(.caption.monospaced())
                            Text(node.address).font(.subheadline.monospaced()).textSelection(.enabled)
                            Text(node.transport.uppercased()+" · "+node.security.uppercased()).font(.caption)
                        }
                        Button("Сменить сервер") {tab = 1}.disabled(m.busy)
                        Label(path,systemImage:"network")
                        Text(m.route).font(.footnote).foregroundStyle(.secondary)
                        Button {m.fullCheck(network:path,available:available)} label:{
                            Label(m.diagnosticTask == nil ? "Проверить по этапам" : "Остановить проверку",
                                  systemImage:m.diagnosticTask == nil ? "waveform.path.ecg" : "stop.circle")
                        }.disabled(!m.canPing || m.busy || sub.revoked || m.agentTask != nil)
                    } else {
                        Button("Выбрать VPN-сервер") {tab = 1}
                    }
                } header:{ Text("VPN-сервер") } footer:{
                    Text("При включённом VPN Nova проверит cp.cloudflare.com через выбранный узел. Сайт видит IP выхода. Агент проверяется отдельно по системному маршруту iOS. Пинг при включённом VPN может измерять только локальный туннель.")
                }
                Button {networkTests = true} label:{Label("Тесты адресов, SNI и VPN",systemImage:"network")}
                    .sheet(isPresented:$networkTests) {NetworkTests().environmentObject(m)}
                NavigationLink("Сравнить узлы A → B → A") {ComparisonView()}
                    .disabled(m.busy || m.agentTask != nil || m.diagnosticTask != nil)
                ProbeSummary()
                Button {tab = 3} label:{Label("Открыть журнал",systemImage:"list.bullet.rectangle")}
                Section {
                    if let a = m.library.agent {
                        Text(a.title).font(.headline)
                        Text(a.journal.label).font(.caption.monospaced())
                        Button(m.agentTask == nil ? "Проверить агента" : "Остановить проверку агента") {m.testAgent(path)}.disabled(m.diagnosticTask != nil)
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
                RouteDiagnostics()
                Section("Последние события") {ForEach(m.library.history.prefix(5)) {Row(event:$0)}}
            }.novaPageNavigation("Диагностика")
            .onAppear {if available {m.retryPending(manual:true)}}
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
            NovaListHeading("Агенты")
            Section("Серверы диагностики") {
                ForEach(m.library.agents,id:\.origin) { a in
                    Button {m.library.selectAgent(a);m.save()} label:{
                        Label(a.title,systemImage:a.origin == m.library.agent?.origin ? "checkmark.circle.fill" : "circle")
                    }.swipeActions {
                        Button("Отозвать доступ",role:.destructive) {
                            busy = true
                            let network = m.path
                            Task {
                                defer {busy = false}
                                do {
                                    _ = try await a.call("device",verb:"DELETE")
                                    m.library.removeAgent(a)
                                    m.log("agent.pair","Доступ отозван",target:JournalTarget(agent:a.origin),network:network,agent:a.journal)
                                } catch {m.message = "Не удалось подтвердить отзыв."}
                            }
                        }
                    }
                }
                if m.library.agents.isEmpty {Text("Привязанных агентов пока нет.")}
            }.disabled(busy || m.agentTask != nil || m.diagnosticTask != nil)
            Section {
                if m.sessionOnly { Text("Для привязки нужен доступ к защищённому хранилищу.") }
                else {
                    Button("Сканировать QR-код") {scan = true}
                        .disabled(!DataScannerViewController.isSupported || !DataScannerViewController.isAvailable)
                    if let p = pairing {
                        Text(p.origin.absoluteString).font(.footnote)
                        Button("Разрешить привязку") {
                            busy = true
                            let network = m.path
                            Task {
                                defer {pairing = nil;busy = false}
                                do {
                                    var a = Agent(origin:p.origin,token:"",certificate:p.certificate,name:p.name)
                                    let reply = try await a.call("pair",body:["secret":p.secret])
                                    guard let token = reply["token"] as? String,!token.isEmpty else {throw ImportError.invalid}
                                    a.token = token
                                    m.library.selectAgent(a)
                                    m.log("agent.pair","Агент привязан",target:JournalTarget(agent:a.origin),network:network,agent:a.journal)
                                    if m.sessionOnly {m.message = "Не удалось сохранить привязку на устройстве."}
                                } catch {m.message = "Не удалось привязать агента. Проверьте HTTPS и срок действия QR-кода."}
                            }
                        }
                    }
                }
            } header:{Text("Добавить агента")} footer:{
                Text("Откройте одноразовый QR-код агента на компьютере. Срок действия — 5 минут. Для каждого VPS нужен отдельный код. Агент получает случайные номера проверок и время запроса. История хранится 24 часа. При потере ответа Nova повторит только запрос истории при открытом приложении. Чтобы отозвать доступ, смахните строку влево.")
            }.disabled(busy || m.agentTask != nil)
        }.novaPageNavigation("Агенты").sheet(isPresented:$scan) {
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

struct Settings:View {
    @EnvironmentObject private var shop:Shop
    @Environment(\.openURL) private var openURL
    @ObservedObject private var alerts = NovaAlerts.shared
    @EnvironmentObject var m:Model
    var body:some View {
        Form {
            NovaListHeading("Настройки")
            Section("VPN") {
                Toggle("Автоподключение при следующем запуске VPN",isOn:$m.library.onDemand).onChange(of:m.library.onDemand){_ in m.save()}.disabled(m.vpnNotice != nil || m.manualOnly)
                if m.manualOnly {
                    Text("Автоподключение недоступно. Запускайте VPN вручную в приложении.").font(.footnote)
                }
                if let notice = m.vpnNotice {
                    Text(m.provider == nil ? "VPN недоступен. Проверьте установку приложения." : notice).font(.footnote)
                }
            }
            Section {
                Button {
                    if let url = URL(string:UIApplication.openNotificationSettingsURLString) {openURL(url)}
                } label:{
                    HStack {
                        Label("Уведомления",systemImage:"bell")
                        Spacer()
                        if alerts.permission == .denied {Text("Выключены").foregroundStyle(.secondary)}
                        Image(systemName:"chevron.right").font(.caption)
                    }
                }
                if alerts.permission == .authorized || alerts.permission == .provisional {
                    if shop.profile == nil || shop.locked {
                        LabeledContent("Ответы поддержки",value:"Откройте профиль")
                    } else {
                        LabeledContent("Ответы поддержки",value:alerts.status.title)
                        if let detail = alerts.status.detail {
                            Text(detail).font(.footnote).foregroundStyle(.secondary)
                        }
                        if !alerts.remoteReady {
                            Button {
                                Task {await shop.registerPush(force:true)}
                            } label:{
                                Label("Повторить регистрацию push",systemImage:"arrow.clockwise")
                            }.disabled(alerts.status.busy || shop.changing)
                        }
                    }
                }
            } footer:{
                Text("Nova напоминает об окончании подписки за 7, 3 и 1 день. Для push нужен вход в профиль. Если push недоступны, Nova проверяет ответы в приложении и при фоновом обновлении iOS. Защищённый профиль нужно разблокировать для просмотра.")
            }
            Section("Установленная версия") {
                LabeledContent("Nova VPN",value:Bundle.main.novaVersion)
            }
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
            Text("olcRTC 0.17.0")
        }.novaPageNavigation("Настройки")
    }
}
