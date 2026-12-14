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

struct Diagnostics: View {
    var body: some View {
        NavigationStack {
            List {
                NovaListHeading("Диагностика")
                RouteDiagnostics()
            }
            .novaPageNavigation("Диагностика")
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
