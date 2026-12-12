import SwiftUI
import Network
import VisionKit
import NovaCore

struct Diagnostics:View {
    @EnvironmentObject var m:Model
    @State var work:Task<Void,Never>?
    @State var path = "Не определено"
    @State var monitor = NWPathMonitor()
    var body:some View {
        NavigationStack {
            List {
                Section("iPhone") {
                    Text(path)
                    Text(m.idle ? "Прямая проверка по команде" : "Маршрут неизвестен")
                    Button(work == nil ? "Проверить" : "Остановить") {
                        if let work {work.cancel();return}
                        work = Task {
                            defer {work = nil}
                            m.diagnostic = "Проверка…"
                            if let node = m.current?.1, m.idle {
                                let start = ProcessInfo.processInfo.systemUptime
                                let c = NWConnection(host:NWEndpoint.Host(node.host),port:NWEndpoint.Port(rawValue:UInt16(node.port))!,using:.tcp)
                                c.start(queue:.global())
                                var result = "Лимит 8 с"
                                for _ in 0..<80 {
                                    if Task.isCancelled {result = "Отменено";break}
                                    if case .ready = c.state { result = "Соединение установлено";break }
                                    if case .failed(let e) = c.state { result = code(e);break }
                                    if case .waiting(let e) = c.state {result = code(e)}
                                    try? await Task.sleep(nanoseconds:100_000_000)
                                }
                                c.cancel()
                                m.log("tcp",result,start)
                            }
                            if Task.isCancelled {m.diagnostic = "Отменено";return}
                            guard let agent = m.library.agent else {m.diagnostic = "Агент не привязан. Состояние VPN-ноды неизвестно.";return}
                            let start = ProcessInfo.processInfo.systemUptime
                            do {
                                let seen = try await agent.probe()
                                m.diagnostic = "Агент ответил. Состояние VPN-ноды неизвестно."
                                m.log("agent.http",seen ? "Сервер подтвердил получение" : "Ответ получен, нет события сервера",start)
                            } catch {
                                m.diagnostic = Task.isCancelled ? "Отменено" : "Нет подтверждения от агента. Состояние VPN неизвестно."
                                m.log("agent.http",m.diagnostic,start)
                            }
                        }
                    }.disabled(m.current == nil && m.library.agent == nil)
                }
                Section("Сервер") {Text(m.diagnostic.isEmpty ? "Не выполнялось" : m.diagnostic)}
                Section("Последние события") {ForEach(m.library.history.prefix(12)) { event in Row(event:event) }}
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
    func code(_ e:NWError)->String {
        switch e {case .dns:return "Ошибка DNS";case .posix(.ECONNREFUSED):return "Отказ TCP";case .posix(.ECONNRESET):return "Сброс TCP";default:return "Соединение недоступно"}
    }
}
struct Row:View {
    let event:Entry
    var body:some View {
        DisclosureGroup {
            Text(event.time.formatted());Text(event.result)
        } label: { HStack {Text(event.stage);Spacer();Text("\(event.milliseconds) мс").foregroundStyle(.secondary)} }
    }
}
struct History:View {
    @EnvironmentObject var m:Model
    @State var filter = ""
    var events:[Entry] {m.library.history.filter {filter.isEmpty || ($0.stage+$0.result).localizedCaseInsensitiveContains(filter)}}
    var body:some View {
        NavigationStack {
            List {
                if events.isEmpty {Text("Событий пока нет")}
                ForEach(events) {e in Row(event:e).swipeActions {Button("Удалить",role:.destructive){m.library.history.removeAll{$0.id == e.id};m.save()}}}
            }.navigationTitle("История").searchable(text:$filter,prompt:"Этап или результат")
            .toolbar {
                NavigationLink("Экспорт") { ExportPreview(entries:events) }
                Button("Очистить",role:.destructive){m.library.history = [];m.save()}
            }
        }
    }
}
struct ExportPreview: View {
    let entries:[Entry]
    @State var machine = false
    var report:String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return entries.compactMap { item -> String? in
            if machine {
                guard let data = try? encoder.encode(item) else {return nil}
                return String(decoding:data,as:UTF8.self)
            }
            return "\(item.time.ISO8601Format()) · \(item.stage) · \(item.milliseconds) мс · \(item.result)"
        }.joined(separator:"\n")
    }
    var body: some View {
        VStack {
            Picker("Формат",selection:$machine) {
                Text("TXT").tag(false)
                Text("JSONL").tag(true)
            }.pickerStyle(.segmented)
            ScrollView { Text(report).textSelection(.enabled) }
            ShareLink(item:report) {Label("Поделиться",systemImage:"square.and.arrow.up")}
        }.padding().navigationTitle("Экспорт")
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
    @State var scan = false
    @State var pairing:Pairing?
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
                Section("Сервер диагностики") {
                    if let a = m.library.agent {
                        Text(a.origin.host ?? "")
                        Button("Отозвать доступ",role:.destructive) {
                            Task {
                                do {_ = try await a.call("device",verb:"DELETE");m.library.agent = nil;m.save()}
                                catch {m.message = "Не удалось подтвердить отзыв."}
                            }
                        }
                    } else if m.sessionOnly {
                        Text("Для привязки устройства нужен доступ к защищённому хранилищу.")
                    } else {
                        Text("Необязательно. Сервер получает случайные идентификаторы диагностики и время запроса. Срок хранения — 24 часа.")
                        Button("Привязать по QR") {scan = true}.disabled(!DataScannerViewController.isSupported || !DataScannerViewController.isAvailable)
                        if let p = pairing {
                            Button("Разрешить связь с "+(p.origin.host ?? "")) {
                                Task {
                                    defer {pairing = nil}
                                    do {
                                        var a = Agent(origin:p.origin,token:"")
                                        let reply = try await a.call("pair",body:["secret":p.secret])
                                        guard let token = reply["token"] as? String,!token.isEmpty else {throw ImportError.invalid}
                                        a.token = token;m.library.agent = a;m.save()
                                    } catch {m.message = "Проверьте адрес и срок действия QR-кода."}
                                }
                            }
                        }
                    }
                }
                NavigationLink("Конфиденциальность") {Privacy()}
                Text("Xray 26.3.27")
            }.navigationTitle("Настройки").sheet(isPresented:$scan) {
                Scanner { text in scan = false;pairing = try? JSONDecoder().decode(Pairing.self,from:Data(text.utf8));if pairing == nil {m.message = "Неверный код привязки."} }
            }
        }
    }
}
