import SwiftUI
import NovaCore
import NetworkExtension
import UniformTypeIdentifiers
import VisionKit

@main @MainActor struct Nova: App {
    @UIApplicationDelegateAdaptor(PushDelegate.self) private var pushDelegate
    private let shop = Shop()
    init() {NovaAlerts.shared.start()}
    @StateObject private var routing = RoutingModel()
    @StateObject private var model = Model()
    var body: some Scene {
        WindowGroup {
            Root().environmentObject(model).environmentObject(shop).environmentObject(routing)
                .scrollIndicators(.hidden, axes: .vertical)
                .task {
                    routing.load()
                    await model.restore()
                    await routing.includeCabinetOnce(model)
                }
                .onChange(of: model.status) { _ in
                    Task { await routing.includeCabinetOnce(model) }
                }
                .alert("Nova VPN",isPresented:Binding(get:{model.message != nil},set:{if !$0 {model.message = nil}})) { Button("OK") {} } message: {Text(model.message ?? "")}
        }
        .backgroundTask(.appRefresh(NovaAlerts.refreshID)) {
            await shop.refreshSupportInBackground()
        }
    }
}

struct Root: View {
    @EnvironmentObject var m:Model
    @EnvironmentObject private var shop:Shop
    @Environment(\.scenePhase) private var phase
    @State var tab = 0
    @ObservedObject private var alerts = NovaAlerts.shared
    private var reminderPlan:ReminderPlan? {
        guard phase == .active,!m.restoring,!m.sessionOnly,m.library.accepted else {return nil}
        return ReminderPlan(m,shop)
    }
    private var pollingUser:Int? {
        guard phase == .active,shop.authorized,!shop.locked else {return nil}
        return shop.profile?.id
    }
    private var supportNotice:some View {
        Group {
            if pollingUser != nil,let ticket = shop.inbox.unread.keys.max(),let user = shop.profile,tab != 4 {
                Button {
                    alerts.target = .support(NovaAlerts.digest(String(user.id)),ticket)
                } label:{
                    HStack {
                        Image(systemName:"bubble.left.fill")
                        Text("Поддержка · Есть обновления").font(.subheadline.bold())
                        Spacer()
                        Image(systemName:"chevron.right")
                    }
                    .foregroundStyle(.white).padding(12)
                    .background(Color.indigo.opacity(0.85),in:RoundedRectangle(cornerRadius:16))
                }.padding(.horizontal,12)
            }
        }
    }
    private func openNotification() {
        guard let target = alerts.target else {return}
        if target == .expiry {
            tab = 1
            alerts.target = nil
        } else {tab = 4}
    }
    var body: some View {
        Group {
            if m.restoring {
                ProgressView("Открываем библиотеку…")
            } else if m.library.accepted {
                // Give the dock its own layout space, including above the home indicator.
                VStack(spacing:0) {
                    TabView(selection:$tab) {
                        Home(tab:$tab).toolbar(.hidden,for:.tabBar).tabItem { Label("VPN",systemImage:"power") }.tag(0)
                        Servers(tab:$tab).toolbar(.hidden,for:.tabBar).tabItem { Label("Серверы",systemImage:"server.rack") }.tag(1)
                        Diagnostics().toolbar(.hidden,for:.tabBar).tabItem { Label("Диагностика",systemImage:"waveform.path.ecg") }.tag(2)
                        History().toolbar(.hidden,for:.tabBar).tabItem { Label("Журнал",systemImage:"list.bullet.rectangle") }.tag(3)
                        ShopProfile(tab:$tab,phase:phase).toolbar(.hidden,for:.tabBar).tabItem { Label("Профиль",systemImage:"person.crop.circle") }.tag(4)
                    }
                    supportNotice
                    NovaDock(tab:$tab).fixedSize(horizontal:false,vertical:true)
                }
                .background(Color.novaInk.ignoresSafeArea())
                .modifier(CellularDetailsOverlay(indicator: m.cellularIndicator))
                .modifier(SubscriptionAddOverlay(failure:$m.subscriptionAddFailure))
                .task(id:reminderPlan) {
                    if let reminderPlan {await alerts.sync(reminderPlan)}
                }
                .task(id:alerts.token) {
                    if pollingUser != nil {await shop.registerPush()}
                }
                .task(id:pollingUser) {
                    guard pollingUser != nil else {return}
                    while !Task.isCancelled {
                        await shop.registerPush()
                        await shop.pollSupport()
                        do {
                            try await Task.sleep(nanoseconds:15_000_000_000)
                            if !alerts.remoteReady {await shop.registerPush()}
                            try await Task.sleep(nanoseconds:30_000_000_000)
                        } catch {return}
                    }
                }
                .onAppear {openNotification()}
                .onChange(of:alerts.incoming) { _ in
                    if pollingUser != nil {Task {await shop.pollSupport()}}
                }
                .onChange(of:alerts.target) { _ in openNotification() }
                .onChange(of:shop.profileRequest) { _ in tab = 4 }
                .onChange(of:m.revealSubscription) { id in
                    if id != nil {tab = 1}
                }
                .task {
                    shop.scene(phase,model:m)
                    await shop.start(m)
                    if tab == 4 && phase == .active {await shop.unlockIfNeeded(m)}
                }
                .onChange(of:tab) { value in
                    if value != 4 {shop.leaveProfile();return}
                    Task {
                        if tab == 4 && phase == .active {await shop.unlockIfNeeded(m)}
                    }
                }
                .onChange(of:phase) { value in
                    shop.scene(value,model:m)
                    if value == .active && tab == 4 {
                        Task {if tab == 4 {await shop.unlockIfNeeded(m)}}
                    }
                }
                .onChange(of:m.canPing) { ready in
                    if ready && m.canRefresh && shop.importNote != nil && !shop.loading {Task {await shop.reload(m,forceImport:true)}}
                }
                .onReceive(NotificationCenter.default.publisher(for:.NEVPNStatusDidChange)) { _ in m.sync() }
                .onReceive(Timer.publish(every:1,on:.main,in:.common).autoconnect()) { _ in m.sync();shop.checkLogin(m) }
                .alert(item:$m.sourcePrompt) { prompt in
                    Alert(title:Text("Передать ID установки?"),
                          message:Text("\(prompt.origin)\n\nДля всех подписок этого источника при загрузке и обновлении будут передаваться один случайный ID, тип устройства и версия iOS. Он позволит провайдеру узнавать установку и может занять место в лимите устройств. UDID и серийный номер не передаются."),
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
                            if let server = m.telegramServer {
                                Button("Доступ к Telegram · 50 МБ в сутки") {
                                    m.library.selected = server.node.id
                                    m.library.accepted = true
                                    m.save()
                                    tab = 0
                                }
                            } else if TelegramDirectory.address != nil {
                                Text(m.telegramLoadingText).font(.footnote).foregroundStyle(.secondary)
                            }
                            Button("Добавить подписку вручную") { tab = 1;m.library.accepted = true;m.save() }
                        }.padding().background(.regularMaterial)
                    }
                }
            }
        }.tint(.indigo)
            .task(id: phase == .active && !m.restoring && m.available ? m.path : nil) {
                guard phase == .active, !m.restoring, m.available else { return }
                await m.updateTelegramServer()
            }
    }
}
struct Privacy:View {
    var body:some View {
        List {
            Section("На устройстве") {
                Text("Ссылки, ключи и профили хранятся зашифрованными до удаления. Локальная история проверок хранится до 7 дней. Экспорт запускаете только вы.")
            }
            Section("Сеть") {
                if TelegramDirectory.address != nil {
                    Text("При открытии Nova автоматически получает подписанные настройки бесплатного сервера через Яндекс CDN. Для этого не нужен вход. Данные аккаунта и ключ устройства с этим запросом не передаются.")
                    Text("Бесплатный сервер направляет через VPN Telegram, профиль Nova и оплату Platega. Банки, остальные подключения и их DNS идут напрямую. Сервер считает отправленные и полученные данные по отдельному ключу устройства. Лимит 50 МБ обновляется ежедневно в 00:00 по МСК. Пинг Telegram расходует часть лимита.")
                }
                Text("При входе через Telegram магазин получает подтверждение вашего аккаунта. Nova запрашивает профиль и активные подписки. Сеанс хранится в связке ключей iPhone. Оплата открывается у выбранного провайдера.")
                Text("При обновлении поставщик подписки видит ваш IP, адрес запроса и версию клиента. Выбранный узел передаёт трафик и видит сетевые назначения. Для DNS используется Cloudflare через туннель. Сроки хранения зависят от этих сервисов.")
                Text("Пока открыт экран VPN, Nova проверяет доступ в интернет через активный узел. Запросы HTTPS идут на cp.cloudflare.com и www.gstatic.com. Эти сервисы видят IP выхода. Ссылка подписки, ID устройства и данные агента не отправляются. Ручной пинг через прокси использует адрес из настроек пинга.")
                Text("На сотовой сети индикатор БС оценивает ограничения оператора. Пока открыт экран VPN, Nova раз в минуту и при смене сети напрямую устанавливает TLS-соединения с yandex.ru, vk.com, google.com и github.com. Эти сайты видят мобильный IP даже при включённом Nova VPN. Страницы не загружаются, данные профиля не отправляются.")
            }
        }.navigationTitle("Конфиденциальность").navigationBarTitleDisplayMode(.inline)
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
    @State var filtering = false
    @State var info:Subscription?
    @State var rename:UUID?
    @State var deletingSubscription:Subscription?
    @State var title = ""
    @State var work:Task<Void,Never>?
    private enum PendingInput {
        case content(String)
        case fileError
    }
    @State private var pendingInput:PendingInput?
    func load(_ text:String) { pendingInput = .content(text);add = false }
    @MainActor func runSubscriptionWork(_ operation: @escaping @MainActor () async -> Void) {
        guard work == nil else { return }
        work = Task { @MainActor in
            defer { work = nil }
            await operation()
        }
    }
    private func finishAdding() {
        // Wait for dismissal so the result is visible above the server list.
        input = ""
        guard let pending = pendingInput else {return}
        pendingInput = nil
        switch pending {
        case .content(let text):
            runSubscriptionWork {await m.load(text,adding:true)}
        case .fileError:
            m.subscriptionAddFailure = .unreadableFile
        }
    }
    var body:some View {
        NavigationStack {
            subscriptionList
                .novaPageNavigation("Серверы")
            .confirmationDialog("Удалить подписку?",isPresented:Binding(
                get:{deletingSubscription != nil},set:{if !$0 {deletingSubscription = nil}}),
                titleVisibility:.visible) {
                if let item = deletingSubscription {
                    Button("Удалить с устройства",role:.destructive) {
                        deletingSubscription = nil
                        Task {await m.remove(item)}
                    }
                }
                Button("Отмена",role:.cancel) {deletingSubscription = nil}
            } message: {
                Text("Подписка и её серверы будут удалены только из Nova. Если VPN использует эту подписку, он будет отключён. Аккаунт и подписка у провайдера сохранятся.")
            }
            .alert("Название",isPresented:Binding(get:{rename != nil},set:{_ in})) {
                TextField("Название",text:$title)
                Button("Сохранить") { if let i = m.library.records.firstIndex(where:{$0.id == rename}) {m.library.records[i].title = title;m.library.records[i].renamed = true;m.save()};rename = nil }.disabled(title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                Button("Отмена",role:.cancel) {rename = nil}
            }
            .sheet(isPresented:$add,onDismiss:finishAdding) {
                NavigationStack {
                    NewSubscriptionForm(input: $input, onAdd: load, close: { add = false },
                                        openFile: { file = true }, scanQR: { scan = true })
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
                        } catch let error as CocoaError where error.code == .userCancelled {
                            return
                        } catch {
                            pendingInput = .fileError
                            add = false
                        }
                    }
                }
                .presentationDragIndicator(.hidden)
                .preferredColorScheme(.dark)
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
