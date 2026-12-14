import SwiftUI
import NovaCore
import NetworkExtension
import Control

struct NetworkTests:View {
    @EnvironmentObject private var m:Model
    @State private var vpn = false
    @State private var mode = TestMode.tls
    @State private var address = ""
    @State private var port = "443"
    @State private var sni = ""
    @State private var running = false
    @State private var interrupted:String?
    @State private var warning:String?
    @State private var clear = false
    @FocusState private var editing:Bool

    private var entries:[Entry] {m.library.history.filter {$0.inspection != nil}}
    private var path:String {m.path + " · " + m.route}
    private var hint:String {
        switch mode {
        case .dns:return "Системный DNS. Будут показаны до 16 адресов."
        case .ping:return "Один ICMP-запрос. Сервер может не отвечать на пинг и при этом работать."
        case .tcp:return "Открытие TCP-соединения без передачи данных."
        case .tls:return "Можно заполнить только SNI. Для проверки конкретного сервера укажите также его адрес. Проверяется сертификат. HTTP не отправляется."
        case .https:return "Запрос HEAD / после проверки сертификата. Имя SNI используется и для Host. Переходов по ссылкам нет."
        case .http:return "Открытый запрос HEAD / без TLS и без переходов по ссылкам."
        case .sample:return "GET / с проверкой TLS. Читаем до 256 КиБ тела. Скорость включает ожидание ответа. Одиночный замер не доказывает ограничение скорости."
        }
    }
    private func fill(_ node:Endpoint) {
        address = node.host
        port = String(node.port)
        sni = node.options["sni"] ?? ""
        warning = nil
        editing = false
    }
    private func reuse(_ d:TestDestination) {
        mode = d.mode
        address = d.host
        port = String(d.port)
        sni = d.sni
        warning = nil
    }
    private var input:some View {
        Section {
            Picker("Проверка",selection:$mode) {
                ForEach(TestMode.allCases,id:\.rawValue) {item in Text(item.title).tag(item)}
            }.onChange(of:mode) { value in
                warning = nil
                if value == .http && port == "443" {port = "80"}
                if value.secure && port == "80" {port = "443"}
            }
            if !m.library.records.isEmpty {
                Menu {
                    if let node = m.current?.1 {Button("Текущий · " + node.name) {fill(node)}}
                    ForEach(m.library.records) {sub in
                        Menu(sub.title) {
                            ForEach(sub.snapshot.nodes) {node in
                                Button(node.name + " · " + node.address) {fill(node)}
                            }
                        }
                    }
                } label:{Label("Взять адрес из подписки",systemImage:"server.rack")}
            }
            if mode.secure {
                LabeledContent("SNI") {
                    TextField("example.com",text:$sni).keyboardType(.URL).focused($editing)
                }
            }
            LabeledContent("Адрес") {
                TextField(mode == .dns ? "Домен" : "IP или домен",text:$address).keyboardType(.URL).focused($editing)
            }
            if mode.usesPort {
                LabeledContent("Порт") {
                    TextField("443",text:$port).keyboardType(.numberPad).focused($editing)
                }
            }
        } header:{ Text("Цель") } footer:{ Text(hint) }
        .multilineTextAlignment(.trailing)
        .autocorrectionDisabled().textInputAutocapitalization(.never).disabled(running)
    }

    private func stop(_ message:String) {
        guard running,interrupted == nil else {return}
        interrupted = message
        ControlStopInspection()
    }
    private func start() {
        editing = false
        warning = nil
        let target:TestDestination
        do {
            target = try TestDestination(mode:mode,address:address,port:port,sni:sni)
        } catch {
            warning = (error as? TestDestination.Issue)?.rawValue ?? "Проверьте параметры."
            return
        }
        guard !running,let data = try? JSONEncoder().encode(target),ControlBeginInspection() else {
            warning = "Дождитесь завершения предыдущего теста."
            return
        }
        let snapshot = path
        let via = m.idle ? nil : m.currentTarget?.alias
        let state = m.status
        running = true
        interrupted = nil
        Task { @MainActor in
            defer {running = false}
            let raw:Data? = await Task.detached {ControlInspect(data)}.value
            if let interrupted {warning = interrupted;return}
            guard snapshot == path,state == m.status,via == (m.idle ? nil : m.currentTarget?.alias) else {
                warning = "Маршрут изменился. Повторите тест."
                return
            }
            guard let raw,let result = try? JSONDecoder().decode(NovaCore.Measurement.self,from:raw) else {
                warning = "Не удалось прочитать результат проверки."
                return
            }
            let record = InspectionRecord(destination:target,measurement:result,vpn:!m.idle,via:via)
            let entry = Entry(stage:"inspection",result:record.summary,milliseconds:result.Total,
                              network:snapshot,attempt:UUID(),state:result.outcome,inspection:record)
            m.library.history.insert(entry,at:0)
            m.trimHistory()
            m.save()
        }
    }
    private var controls:some View {
        Section {
            if let warning {Label(warning,systemImage:"exclamationmark.triangle").foregroundStyle(.orange)}
            Button {
                if running {stop("Тест отменён.")} else {start()}
            } label:{
                HStack {
                    Spacer()
                    if running {ProgressView().tint(.white)}
                    Label(running ? "Остановить" : "Проверить",systemImage:running ? "stop.fill" : "play.fill")
                    Spacer()
                }
            }.buttonStyle(.borderedProminent).controlSize(.large)
            .disabled(!running && (!m.canPing || m.switching || (mode == .ping && !m.idle)))
        } footer:{
            if mode == .ping && !m.idle {Text("Туннель Nova передаёт TCP и UDP. Для ICMP отключите Nova VPN.")}
            else if !m.idle {Text("Системный маршрут iOS. TCP может завершиться внутри туннеля. Для прямого замера отключите VPN.")}
            else if mode != .dns {Text("Для домена проверяется первый IP из ответа DNS.")}
        }
    }
    @ViewBuilder private var results:some View {
        if let latest = entries.first,let record = latest.inspection {
            Section("Последний тест · " + record.destination.mode.title) {
                Text(record.measurement.verdict).font(.headline)
                    .foregroundStyle(latest.state == "ok" ? Color.green : Color.orange)
                Text(latest.time.formatted(date:.abbreviated,time:.standard)).font(.caption)
                Text(latest.network ?? "").font(.caption).foregroundStyle(.secondary)
                InspectionDetails(record:record)
                CopyLog(text:Journal.report([latest]),label:"Скопировать без адресов")
                Button("Заполнить по этому тесту") {reuse(record.destination)}.disabled(running)
            }
            ComparisonRows(history:entries,reference:record)
            Section("История тестов") {
                NavigationLink("Все результаты · \(entries.count)") {
                    TestHistory()
                }
                CopyLog(text:Journal.report(entries),label:"Скопировать историю без адресов")
            }
        }
    }
    var body:some View {
        NavigationStack {
            List {
                NovaListHeading("Тесты")
                Picker("Раздел",selection:$vpn) {
                    Text("Адрес и SNI").tag(false)
                    Text("VPN-конфиг").tag(true)
                }.pickerStyle(.segmented).disabled(running)
                Section {
                    Label(m.path,systemImage:"iphone")
                    Text(m.route).font(.footnote).foregroundStyle(.secondary)
                    if let notice = m.storageNotice {Text(notice).font(.footnote)}
                }
                if vpn {ConfigurationTest()} else {
                    input
                    controls
                    results
                }
            }.novaPageNavigation("Тесты").scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement:.navigationBarTrailing) {
                    if editing {
                        Button("Готово") {editing = false}
                    } else if !vpn {
                        Button(role:.destructive) {clear = true} label:{Label("Очистить тесты адресов",systemImage:"trash")}
                            .disabled(entries.isEmpty || running)
                    }
                }
            }
            .confirmationDialog("Удалить все тесты адресов и SNI из журнала?",isPresented:$clear,titleVisibility:.visible) {
                Button("Удалить тесты",role:.destructive) {
                    m.library.history.removeAll {$0.inspection != nil}
                    m.save()
                }
            }
            .onChange(of:m.path) {_ in stop("Сеть изменилась. Повторите тест.")}
            .onChange(of:m.status) {_ in stop("Состояние VPN изменилось. Повторите тест.")}
            .onDisappear {stop("Тест остановлен при выходе.")}
        }
    }
}

struct InspectionDetails:View {
    let record:InspectionRecord
    var body:some View {
        let d = record.destination
        let r = record.measurement
        Group {
            LabeledContent("Адрес",value:d.address)
            if d.mode.secure {LabeledContent("SNI",value:d.sni)}
            if r.DNS != nil,let ips = r.Addresses,!ips.isEmpty {
                LabeledContent(d.mode == .dns ? "DNS" : "Выбранный IP",value:ips[0])
                if ips.count > 1 {
                    DisclosureGroup("Другие адреса DNS") {Text(ips.dropFirst().joined(separator:"\n"))}
                }
            }
            if let via = record.via {LabeledContent("Выбран в Nova",value:via)}
            ForEach(r.times,id:\.0) { step in
                LabeledContent(step.0,value:step.1 == 0 ? "< 1 мс" : "\(step.1) мс")
            }
            if !r.Version.isEmpty {LabeledContent("Версия",value:r.Version)}
            if let matches = r.Matches {
                LabeledContent("Имя сертификата",value:matches ? "Совпадает" : "Не совпадает")
                LabeledContent("Действует с",value:Date(timeIntervalSince1970:Double(r.Before)).formatted())
                LabeledContent("До",value:Date(timeIntervalSince1970:Double(r.After)).formatted())
            }
            if r.Status > 0 {LabeledContent("Ответ HTTP",value:String(r.Status))}
            if d.mode == .sample && r.Transfer != nil {
                LabeledContent("Прочитано",value:"\(r.Bytes) Б")
                LabeledContent("Скорость",value:r.rate ?? "Недостаточно данных")
            }
        }.font(.subheadline.monospacedDigit()).textSelection(.enabled)
    }
}

private struct ComparisonRows:View {
    let history:[Entry]
    let reference:InspectionRecord
    private func recent(_ link:JournalNetwork) -> Entry? {
        history.first { $0.connection == link && $0.inspection?.comparable(to:reference) == true }
    }
    var body:some View {
        Section {
            ForEach([JournalNetwork.wifi,.cellular],id:\.rawValue) { link in
                if let event = recent(link) {
                    Label(link.label,systemImage:link == .wifi ? "wifi" : "antenna.radiowaves.left.and.right")
                        .font(.subheadline.bold())
                    Text(event.result).font(.footnote)
                    Text(event.time.formatted(date:.abbreviated,time:.standard)).font(.caption)
                    if let ip = event.inspection?.measurement.Addresses?.first {Text(ip).font(.caption.monospaced())}
                } else {LabeledContent(link.label,value:"Нет замера")}
            }
        } header:{Text("Wi-Fi и сотовая сеть")} footer:{
            Text("Последние замеры с теми же параметрами и состоянием Nova VPN. Для сравнения смените сеть и повторите тест. Ответы DNS могут различаться.")
        }
    }
}

private struct TestHistory:View {
    @EnvironmentObject var m:Model
    @State private var search = ""
    var body:some View {
        List {
            NovaListHeading("История тестов")
            ForEach(m.library.history.filter {$0.inspection != nil && $0.matches(search)}) {entry in Row(event:entry)}
        }
        .novaPageNavigation("История тестов").searchable(text:$search,prompt:"Адрес, SNI или сеть")
    }
}
