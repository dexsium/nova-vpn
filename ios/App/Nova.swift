import SwiftUI
import NovaCore
import NetworkExtension
import UniformTypeIdentifiers
import VisionKit

@main struct Nova: App {
    @StateObject private var model = Model()
    var body: some Scene {
        WindowGroup {
            Root().environmentObject(model)
                .task { await model.restore() }
                .alert("Nova VPN",isPresented:Binding(get:{model.message != nil},set:{if !$0 {model.message = nil}})) { Button("OK") {} } message: {Text(model.message ?? "")}
        }
    }
}

struct Root: View {
    @EnvironmentObject var m:Model
    @StateObject private var shop = Shop()
    @Environment(\.scenePhase) private var phase
    @State var tab = 0
    var body: some View {
        Group {
            if m.restoring {
                ProgressView("Открываем библиотеку…")
            } else if m.library.accepted {
                TabView(selection:$tab) {
                    Home(tab:$tab).tabItem { Label("VPN",systemImage:"power") }.tag(0)
                    Servers(tab:$tab).tabItem { Label("Серверы",systemImage:"server.rack") }.tag(1)
                    Diagnostics(tab:$tab).tabItem { Label("Диагностика",systemImage:"waveform.path.ecg") }.tag(2)
                    History().tabItem { Label("Журнал",systemImage:"list.bullet.rectangle") }.tag(3)
                    ShopProfile(tab:$tab).tabItem { Label("Профиль",systemImage:"person.crop.circle") }.tag(4)
                }
                .environmentObject(shop)
                .task {await shop.start(m)}
                .onChange(of:phase) { value in Task {await shop.scene(value,model:m)} }
                .onChange(of:m.idle) { idle in
                    if idle && shop.importNote != nil {Task {await shop.reload(m,forceImport:true)}}
                }
                .onReceive(NotificationCenter.default.publisher(for:.NEVPNStatusDidChange)) { _ in m.sync() }
                .onReceive(Timer.publish(every:1,on:.main,in:.common).autoconnect()) { _ in m.sync() }
                .alert(item:$m.sourcePrompt) { prompt in
                    Alert(title:Text("Передать ID установки?"),
                          message:Text("\(prompt.origin)\n\nДля всех подписок этого источника при загрузке и обновлении будет передаваться один случайный ID. Он позволит провайдеру узнавать установку и может занять место в лимите устройств. UDID и серийный номер не передаются. Разрешение можно отключить в настройках."),
                          primaryButton:.default(Text("Разрешить")) {
                              m.sourcePrompt = nil
                              Task { await m.approve(prompt) }
                          },secondaryButton:.cancel(Text("Отмена")))
                }
            } else {
                NavigationStack {
                    Privacy().safeAreaInset(edge:.bottom) {
                        VStack(spacing:12) {
                            if let notice = m.storageNotice {
                                Text(notice).font(.footnote).foregroundStyle(.secondary)
                            }
                            Button("Войти через Telegram") {
                                tab = 4
                                m.library.accepted = true
                                m.save()
                                shop.login(m)
                            }
                                .buttonStyle(.borderedProminent).controlSize(.large)
                            Button("Добавить подписку вручную") { tab = 1;m.library.accepted = true;m.save() }
                        }.padding().background(.regularMaterial)
                    }
                }
            }
        }.tint(.indigo)
    }
}
struct Privacy:View {
    var body:some View {
        List {
            Section("На устройстве") {
                Text("Ссылки, ключи и профили хранятся зашифрованными до удаления. Локальная история проверок хранится до 7 дней. Экспорт запускаете только вы.")
            }
            Section("Сеть") {
                Text("При входе через Telegram магазин получает подтверждение вашего аккаунта. Nova запрашивает профиль и активные подписки. Сеанс хранится в связке ключей iPhone. Оплата открывается у выбранного провайдера.")
                Text("При обновлении поставщик подписки видит ваш IP, адрес запроса и версию клиента. Выбранный узел передаёт трафик и видит сетевые назначения. Для DNS используется Cloudflare через туннель. Сроки хранения зависят от этих сервисов.")
                Text("При проверке Xray по вашей команде приложение отправляет запрос HTTPS на cp.cloudflare.com через выбранный узел. Cloudflare видит адрес выхода. Ссылка подписки, ID устройства и данные агента не отправляются.")
            }
            Section("По желанию") {
                Text("Nova Link подключается к указанному TURN-сервису по TLS. Он видит ваш IP и адрес шлюза. Шлюз Nova Link видит сетевые назначения. Ключи и пароли не включаются в журнал.")
                Text("При подключении olcRTC сервис видеосвязи видит IP и участие в комнате. Выходной сервер видит сетевые назначения. Для подключения используются ссылка комнаты и общий ключ из профиля. Эти данные исключены из экспорта журнала.")
                Text("В разделе «Тесты» адрес разрешает системная служба DNS. Сервер видит IP подключения и переданное имя SNI. Обычный HTTP передаётся открыто. Адреса и SNI сохраняются в локальной истории и исключены из экспорта.")
                Text("Для провайдеров с лимитом устройств Nova может передавать случайный ID установки (HWID) только с вашего разрешения. У каждого HTTPS-источника свой ID. Отключение передачи не удаляет устройство на сервере.")
                Text("После привязки и запуска проверки сервер диагностики получает случайные идентификаторы и время запроса. История хранится 24 часа, доступ устройства — до отзыва. Журналы посещений не отправляются.")
                Text("Сервер до 24 часов хранит общие счётчики TCP и TLS на порту агента без IP-адресов. После сбоя Nova может запросить сводку за время проверки.")
            }
        }.navigationTitle("Конфиденциальность").navigationBarTitleDisplayMode(.inline)
    }
}
private struct VPNPowerControl:View {
    let phase:VPNControlState
    let busy:Bool
    let perform:() -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme

    private var tone:Color {
        switch phase {
        case .on: return Color(red:0.02,green:0.44,blue:0.30)
        case .off,.choose: return Color(red:0.72,green:0.12,blue:0.20)
        default: return Color(red:0.62,green:0.32,blue:0.01)
        }
    }

    private var symbol:String {
        switch phase {
        case .on: return "checkmark.shield.fill"
        case .off: return "power"
        case .choose: return "server.rack"
        case .unknown: return "questionmark.circle"
        default: return "arrow.triangle.2.circlepath"
        }
    }

    var body:some View {
        let large = typeSize.isAccessibilitySize
        let shape = RoundedRectangle(cornerRadius:large ? 30 : 96,style:.circular)
        VStack(spacing:16) {
            Text(phase.title).font(.title2.bold()).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Button(action:perform) {
                VStack(spacing:12) {
                    if phase == .on || phase == .off || phase == .choose || phase == .unknown {
                        Image(systemName:symbol).font(.system(size:52,weight:.semibold))
                    } else {
                        ProgressView().controlSize(.large).tint(.white)
                    }
                    if let action = phase.action {
                        Text(action).font(.headline).multilineTextAlignment(.center)
                            .fixedSize(horizontal:false,vertical:true)
                    }
                }
                .foregroundStyle(.white)
                .padding(large ? 20 : 14)
                .frame(width:large ? nil : 192,height:large ? nil : 192)
                .frame(maxWidth:large ? .infinity : nil)
                .background(tone,in:shape)
                .overlay(shape.fill(LinearGradient(colors:[.clear,.black.opacity(0.14)],
                                                   startPoint:.center,endPoint:.bottom)))
                .overlay(shape.strokeBorder(.white.opacity(0.22),lineWidth:1))
                .contentShape(shape)
                .padding(8)
                .background(tone.opacity(scheme == .dark ? 0.32 : 0.13),
                            in:RoundedRectangle(cornerRadius:large ? 38 : 104,style:.circular))
            }
            .buttonStyle(.plain)
            .disabled(busy || phase.action == nil)
            .accessibilityLabel(Text(phase.action ?? phase.title))
            .accessibilityValue(Text(phase.title))
        }
    }
}

struct Home:View {
    @EnvironmentObject var m:Model
    @Binding var tab:Int
    func amount(_ n:UInt64) -> String { n == 0 ? "0 Б" : ByteCountFormatter.string(fromByteCount:Int64(clamping:n),countStyle:.file) }
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(spacing:18) {
                    VPNPowerControl(phase:m.controlState,busy:m.busy) {
                        if m.controlState == .choose {tab = 1}
                        else { Task {await m.toggle()} }
                    }
                    if m.controlState == .on {
                        VStack(spacing:5) {
                            if let date = m.since { Text(date,style:.timer).font(.headline.monospacedDigit()) }
                            Text(m.state).font(.subheadline).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                    if let notice = m.vpnNotice {
                        Label(notice,systemImage:"exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Button {tab = 1} label:{
                        HStack {
                            Image(systemName:"globe")
                            VStack(alignment:.leading) {
                                if let sub = m.current?.0 { Text(sub.title).font(.caption).foregroundStyle(.secondary) }
                                Text(m.current?.1.name ?? "Выбрать сервер").bold()
                                if let node = m.current?.1 { Text(node.kind.uppercased()+" · "+node.address).font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if let node = m.current?.1,!node.isRTC,let latency = m.latency[node.id] {
                                Text(latency.label).font(.caption.monospacedDigit())
                            }
                            Image(systemName:"chevron.right")
                        }.padding().background(.thinMaterial,in:RoundedRectangle(cornerRadius:20))
                    }
                    if let node = m.activeRTC {
                        HStack {
                            VStack(alignment:.leading,spacing:4) {
                                Text("Пинг интернета").font(.subheadline.bold())
                                Text("HTTPS через olcRTC").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            InternetPing(node:node)
                        }.padding(.horizontal)
                    }
                    HStack {
                        ForEach(0..<2,id:\.self) { i in
                            VStack(spacing:6) {
                                Label(i == 0 ? "Отправлено" : "Получено",systemImage:i == 0 ? "arrow.up" : "arrow.down")
                                Text(amount(m.bytes[i])).bold()
                                Text(amount(m.speed[i])+"/с").foregroundStyle(.secondary)
                            }.frame(maxWidth:.infinity)
                        }
                    }.font(.subheadline)
                    Button("Открыть журнал") {tab = 3}
                    Text(Bundle.main.novaVersion).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }.padding()
            }.navigationTitle("Nova VPN")
            .toolbar {
                ToolbarItem(placement:.navigationBarTrailing) {
                    Button { tab = 4 } label:{ Label("Профиль и настройки",systemImage:"person.crop.circle") }
                }
            }
        }
    }
}
struct Servers:View {
    @EnvironmentObject var m:Model
    @Binding var tab:Int
    @State var search = ""
    @State var input = ""
    @State var add = false
    @State var file = false
    @State var scan = false
    @State var favorite = false
    @State var rename:UUID?
    @State var title = ""
    @State var work:Task<Void,Never>?
    @State private var pendingInput:String?
    @State private var pendingConsent:URL?
    private var newSource:URL? {
        guard let url = URL(string:input.trimmingCharacters(in:.whitespacesAndNewlines)),
              SourceAccess.origin(url) != nil, !m.access.allowed(url) else {return nil}
        return url
    }
    func load(_ text:String) { pendingInput = text;add = false }
    private func finishAdding() {
        // Present consent only after the form has finished dismissing.
        input = ""
        if let url = pendingConsent {
            pendingConsent = nil
            m.askForID(url)
        } else if let text = pendingInput {
            pendingInput = nil
            work = Task {await m.load(text)}
        }
    }
    var body:some View {
        NavigationStack {
            List {
                if let notice = m.storageNotice {
                    Label(notice,systemImage:"lock.shield").font(.footnote)
                }
                if m.busy { Button("Остановить") { work?.cancel() } }
                if m.library.records.isEmpty {
                    Button("Войти в магазин через Telegram") {tab = 4}
                    Button("Добавить подписку") { add = true }
                    Text("Вставьте HTTPS-ссылку поставщика или импортируйте файл. Здесь появятся адреса серверов.").foregroundStyle(.secondary)
                } else {
                    Toggle("Только избранные",isOn:$favorite)
                    Button("Обновить все") {
                        work = Task {
                            for sub in m.library.records {
                                if Task.isCancelled || m.sourcePrompt != nil {return}
                                if let url = sub.source {await m.load(url.absoluteString,replacing:sub)}
                            }
                        }
                    }.disabled(m.busy || !m.idle)
                }
                ForEach(m.library.records) { sub in
                    Section {
                        if sub.revoked { Text("Подписка отозвана").foregroundStyle(.red) }
                        if let issue = sub.snapshot.serviceError {
                            ServiceNotice(sub:sub,issue:issue)
                        } else {
                            SubscriptionSummary(sub:sub,work:$work)
                        }
                        if sub.snapshot.skipped > 0 {Text("Пропущено строк: \(sub.snapshot.skipped)")}
                        ForEach(sub.snapshot.nodes.filter { n in
                            sub.snapshot.serviceError == nil &&
                            (!favorite || m.library.favorites.contains(n.id)) && (search.isEmpty || (n.name+" "+n.address+" "+n.kind).localizedCaseInsensitiveContains(search))
                        }) { node in
                            ServerRow(node:node,tab:$tab)
                            .disabled(!m.canPing || m.busy || sub.revoked)
                            .swipeActions { Button("Избранное") {
                                if !m.library.favorites.insert(node.id).inserted {m.library.favorites.remove(node.id)}
                                m.save()
                            }.tint(.orange) }
                        }
                    } header: {
                        HStack {
                            Text(sub.title).font(.title3.bold()).foregroundStyle(.primary).textCase(nil)
                            Spacer()
                            Menu {
                                if let url = sub.source {
                                    Button("Обновить") {work = Task {await m.load(url.absoluteString,replacing:sub)}}
                                    if !m.access.allowed(url) {
                                        Button("Обновить с ID установки…") {m.askForID(url)}
                                    }
                                }
                                Button("Переименовать") {title = sub.title;rename = sub.id}
                                Button("Удалить",role:.destructive) {Task {await m.remove(sub)}}
                            } label: { Image(systemName:"ellipsis.circle").font(.title3) }.disabled(!m.idle || m.busy)
                        }
                    }
                }
            }.navigationTitle("Подписки").searchable(text:$search,prompt:"Имя или адрес")
            .toolbar { Button {add = true} label:{ Image(systemName:"plus") }.disabled(m.busy) }
            .alert("Название",isPresented:Binding(get:{rename != nil},set:{_ in})) {
                TextField("Название",text:$title)
                Button("Сохранить") { if let i = m.library.records.firstIndex(where:{$0.id == rename}) {m.library.records[i].title = title;m.library.records[i].renamed = true;m.save()};rename = nil }.disabled(title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                Button("Отмена",role:.cancel) {rename = nil}
            }
            .sheet(isPresented:$add,onDismiss:finishAdding) {
                NavigationStack {
                    Form {
                        Section {
                            TextField("https://… или olcrtc://…",text:$input,axis:.vertical)
                                .lineLimit(2...5).textInputAutocapitalization(.never)
                                .keyboardType(.URL).autocorrectionDisabled().privacySensitive()
                            PasteButton(payloadType:String.self) { strings in
                                input = strings.joined(separator:"\n")
                            }
                            Button("Добавить подписку") {load(input)}.disabled(input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                            if let url = newSource {
                                Button("Добавить с ID установки…") {pendingConsent = url; add = false}
                            }
                        } header: { Text("Ссылка подписки или узла") } footer: {
                            Text("Ссылка видна целиком и может содержать ключ доступа. Не показывайте её посторонним.")
                        }
                        NavigationLink { LinkImport(onAdd:load) } label:{
                            Label("Nova Link · TURN и QUIC",systemImage:"point.3.connected.trianglepath.dotted")
                        }
                        NavigationLink { RTCImport(onAdd:load) } label:{
                            Label("Подключение olcRTC",systemImage:"video")
                        }
                        Button("Открыть файл") {file = true}
                        Button("Сканировать QR") {scan = true}.disabled(!DataScannerViewController.isSupported || !DataScannerViewController.isAvailable)
                    }.navigationTitle("Новая подписка").navigationBarTitleDisplayMode(.inline)
                    .toolbar {Button("Закрыть"){add = false}}
                    .sheet(isPresented:$scan) { Scanner { text in scan = false;input = text } }
                    .fileImporter(isPresented:$file,allowedContentTypes:[.data]) { v in
                        do {
                            let url = try v.get()
                            let access = url.startAccessingSecurityScopedResource()
                            defer { if access {url.stopAccessingSecurityScopedResource()} }
                            let f = try FileHandle(forReadingFrom:url)
                            defer {try? f.close()}
                            let data = try f.read(upToCount:SubscriptionParser.limit+1) ?? Data()
                            guard data.count <= SubscriptionParser.limit, let text = String(data:data,encoding:.utf8) else {throw ImportError.invalid}
                            load(text)
                        } catch {add = false;m.message = "Файл недоступен или слишком большой."}
                    }
                }
            }
        }
    }
}

struct Scanner:UIViewControllerRepresentable {
    let found:(String)->Void
    func makeCoordinator()->Delegate {Delegate(found)}
    func makeUIViewController(context:Context)->DataScannerViewController {
        let v = DataScannerViewController(recognizedDataTypes:[.barcode(symbologies:[.qr])])
        v.delegate = context.coordinator
        DispatchQueue.main.async {try? v.startScanning()}
        return v
    }
    func updateUIViewController(_ v:DataScannerViewController,context:Context){}
    class Delegate:NSObject,DataScannerViewControllerDelegate {
        var found:((String)->Void)?
        init(_ found:@escaping(String)->Void){self.found = found}
        func dataScanner(_ scanner:DataScannerViewController,didAdd addedItems:[RecognizedItem],allItems:[RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let code) = item,let text = code.payloadStringValue {
                    scanner.stopScanning();found?(text);found = nil;return
                }
            }
        }
    }
}
