import SwiftUI
import NovaCore

func shopMoney(_ kopeks:Int) -> String {
    (Double(kopeks)/100).formatted(.currency(code:"RUB").locale(Locale(identifier:"ru_RU")).precision(.fractionLength(0...2)))
}
func shopDate(_ raw:String?) -> String {
    guard let raw else {return "—"}
    let parser = ISO8601DateFormatter()
    parser.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
    guard let date = parser.date(from:raw) ?? ISO8601DateFormatter().date(from:raw) else {return String(raw.prefix(10))}
    return date.formatted(.dateTime.day().month().year().locale(Locale(identifier:"ru_RU")))
}
func shopPath(_ path:String, _ id:Int?) -> String {
    guard let id else {return path}
    return path + "?subscription_id=\(id)"
}
struct StoreNotice:View {
    let text:String
    var body:some View {
        Label(text,systemImage:"info.circle").font(.subheadline)
            .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
    }
}
enum ProfileRoute:Hashable {
    case history, promo, invite, tickets, newTicket, ticket(Int), settings, topUp, plans(Int?), devices(Int)
    case invoice(Cabinet.PaymentMethod)
}

struct ShopProfile:View {
    @EnvironmentObject var shop:Shop
    @EnvironmentObject var m:Model
    @Binding var tab:Int
    let phase:ScenePhase
    @State private var leave = false
    @State private var showSettings = false
    @State private var routes:[ProfileRoute] = []
    @ObservedObject private var alerts = NovaAlerts.shared

    private func resumeInvoice() {
        guard routes.isEmpty, shop.profileScreen == .account, let bill = shop.checkout,
              shop.profile?.id == bill.owner else {return}
        routes = [.topUp, .invoice(bill.method)]
    }

    private func openTicketIfReady() {
        guard tab == 4,shop.profileScreen == .account,let user = shop.profile,
              case let .support(owner,ticket)? = alerts.target else {return}
        alerts.target = nil
        guard owner == NovaAlerts.digest(String(user.id)) else {return}
        routes = [.tickets,.ticket(ticket)]
    }

    var body:some View {
        // Keep the tab, navigation controller and root scroll view mounted across Face ID.
        NavigationStack(path:$routes) {
            ScrollViewReader { reader in
                ScrollView(showsIndicators:false) {
                    VStack(spacing:0) {
                        NovaPageHeading("Профиль")
                            .padding(.horizontal, shop.profileScreen == .account ? 12 : (shop.locked ? 18 : 15))
                            .padding(.bottom, 14)
                        switch shop.profileScreen {
                        case .locked: unlock
                        case .signIn: welcome
                        case .account: account
                        }
                    }
                    .frame(maxWidth:534).frame(maxWidth:.infinity)
                    .padding(.top,8).id("profile-top")
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .refreshable {
                    if shop.profileScreen == .account {await shop.reload(m,forceImport:true)}
                }
                .background {
                    if shop.profileScreen == .account {Color.profileNight.ignoresSafeArea()}
                    else {NightSky()}
                }
                .onChange(of:shop.profileScreen) { _ in
                    if routes.isEmpty {reader.scrollTo("profile-top",anchor:.top)}
                }
            }
            .foregroundStyle(.white)
            .novaPageNavigation("Профиль")
            .navigationDestination(for:ProfileRoute.self) { route in
                if shop.profileScreen == .account {destination(route)}
                else {ProgressView("Возвращаемся в профиль…")}
            }
        }
        .onChange(of:alerts.target) { _ in openTicketIfReady() }
        .onChange(of:tab) { _ in openTicketIfReady() }
        .onChange(of:shop.profile?.id) { _ in
            openTicketIfReady()
            resumeInvoice()
        }
        .onChange(of:routes) { path in
            if shop.profileScreen == .account, let bill = shop.checkout,
               path.last != .invoice(bill.method) {
                shop.checkout = nil
            }
        }
        .onChange(of:shop.profileScreen) { screen in
            if screen != .account {routes.removeAll();leave = false}
            else {resumeInvoice()}
            showSettings = false
        }
        .overlay {
            if phase != .active && shop.authorized {
                Color.profileNight.ignoresSafeArea().overlay {
                    Image(systemName:"lock.shield").font(.largeTitle).foregroundStyle(Color.profileAccent)
                }.transition(.identity)
            }
        }
        .environment(\.colorScheme,.dark)
        .sheet(isPresented:$showSettings) {
            NavigationStack {
                ProfileSettings().toolbar {Button("Готово") {showSettings = false}}
            }
        }
        .onAppear {
            openTicketIfReady()
            if shop.authorized && !shop.locked && !shop.loading && shop.lastUpdate == nil {
                Task {await shop.reload(m)}
            }
        }
    }

    @ViewBuilder private func destination(_ route:ProfileRoute) -> some View {
        switch route {
        case .history: StoreHistory()
        case .promo: StorePromo()
        case .invite: StoreInvite()
        case .tickets: StoreTickets(routes:$routes)
        case .newTicket: NewTicket(routes:$routes)
        case .ticket(let id): TicketThread(id:id,selected:tab == 4)
        case .settings: ProfileSettings()
        case .topUp: StoreTopUp()
        case .invoice(let method): InvoiceForm(method:method,routes:$routes,selected:tab == 4)
        case .plans(nil): StorePlans(item:nil)
        case .plans(.some(let id)):
            if let item = shop.plans.first(where:{$0.id == id}) {StorePlans(item:item)}
            else {StoreNotice(text:"Подписка больше недоступна.")}
        case .devices(let id):
            if let item = shop.plans.first(where:{$0.id == id}) {StoreDevices(item:item)}
            else {StoreNotice(text:"Подписка больше недоступна.")}
        }
    }
    private var unlock:some View {
        VStack(spacing:18) {
            Image(systemName:"lock.shield").font(.system(size:44)).foregroundStyle(Color.profileAccent)
            Text("Профиль защищён").font(.title2.bold())
            if let message = shop.note {StoreNotice(text:message)}
            Button {Task {await shop.biometric(m,toggle:false)}} label:{
                HStack {
                    if shop.verifying {ProgressView().tint(Color.profileNight)}
                    Label(shop.verifying ? "Проверка…" : "Повторить",systemImage:"faceid")
                }.font(.headline).frame(maxWidth:.infinity,minHeight:50)
                    .foregroundStyle(Color.profileNight).background(Color.profileAccent,in:RoundedRectangle(cornerRadius:14))
            }.disabled(shop.verifying)
            Button("Настройки приложения") {showSettings = true}.foregroundStyle(Color.profileAccent)
        }.padding(24).background(GlassPanel(emphasized:true)).padding(18)
    }
    private var account:some View {
        VStack(alignment:.leading,spacing:18) {
            if let user = shop.profile {
                AccountSummary(user:user)
                ForEach(shop.plans) {item in
                    ProfileSubscription(item:item,tab:$tab)
                }
                if shop.plans.isEmpty || shop.multiple {
                    NavigationLink(value:ProfileRoute.plans(nil)) {
                        Label("Купить подписку",systemImage:"plus.circle")
                            .foregroundStyle(Color.profileAccent).frame(maxWidth:.infinity,minHeight:46)
                            .background(GlassPanel(radius:13))
                    }
                }
                actions
            } else if !shop.loading {
                VStack(alignment:.leading,spacing:10) {
                    Text("Не удалось загрузить профиль").font(.headline)
                    Button("Повторить") {Task {await shop.reload(m)}}
                        .foregroundStyle(Color.profileAccent).frame(minHeight:44)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(16).background(GlassPanel())
            }
            if let warning = shop.sessionWarning {StoreNotice(text:warning)}
            if let note = shop.importNote {StoreNotice(text:note)}
            if shop.loading && shop.addingPlan == nil {ProgressView("Обновляем профиль…")}
            if let note = shop.note {StoreNotice(text:note)}
            preferences
        }
        .padding(.horizontal,12).padding(.bottom,22)
        .frame(maxWidth:.infinity,alignment:.leading)
        .buttonStyle(.plain)
        .confirmationDialog("Выйти из магазина?",isPresented:$leave,titleVisibility:.visible) {
            Button("Выйти",role:.destructive) {Task {await shop.logout(m)}}
        } message: {Text("Сеанс и подписки, добавленные из магазина, будут удалены с этого iPhone. Вручную добавленные подписки сохранятся.")}
    }

    private var actions:some View {
        VStack(alignment:.leading,spacing:0) {
            ProfileHeading(title:"Аккаунт")
            NavigationLink(value:ProfileRoute.history) {ProfileLine(title:"История операций",icon:"creditcard")}
            Divider().padding(.leading,44)
            NavigationLink(value:ProfileRoute.promo) {ProfileLine(title:"Активировать промокод",icon:"gift")}
            Divider().padding(.leading,44)
            NavigationLink(value:ProfileRoute.invite) {ProfileLine(title:"Пригласить друзей",icon:"person.2")}
            Divider().padding(.leading,44)
            NavigationLink(value:ProfileRoute.tickets) {ProfileLine(title:shop.inbox.unread.isEmpty ? "Поддержка" : "Поддержка · Непрочитанные (\(shop.inbox.unread.count))",icon:"bubble.left.and.bubble.right")}
        }.padding(.horizontal,12)
    }

    private var preferences:some View {
        VStack(alignment:.leading,spacing:0) {
            ProfileHeading(title:"Настройки")
            NavigationLink(value:ProfileRoute.settings) {ProfileLine(title:"Настройки приложения",icon:"gearshape")}
            if shop.authorized && !shop.locked {
                Divider().padding(.leading,44)
                Toggle(isOn:Binding(get:{shop.protected},set:{_ in Task {await shop.biometric(m,toggle:true)}})) {
                    ProfileLine(title:"Защитить профиль",icon:"faceid",chevron:false)
                }.tint(Color.profileAccent).disabled(shop.verifying)
                Text("После сворачивания для входа в профиль потребуется Face ID, Touch ID или код iPhone. Серверы останутся доступны.")
                    .font(.caption).foregroundStyle(Color.novaMuted).fixedSize(horizontal:false,vertical:true)
                    .padding(.bottom,14)
                Divider()
                Button {Task {await shop.reload(m,forceImport:true)}} label:{
                    ProfileLine(title:"Обновить профиль и серверы",icon:"arrow.clockwise",date:shop.lastUpdate)
                        .padding(.vertical,8)
                }.disabled(shop.loading || shop.changing)
                Divider()
                Button(role:.destructive) {leave = true} label:{
                    ProfileLine(title:"Выйти из аккаунта",icon:"rectangle.portrait.and.arrow.right",chevron:false,destructive:true)
                        .padding(.vertical,6)
                }.disabled(shop.loading || shop.changing)
            }
        }.padding(.horizontal,12)
    }
    private var welcome:some View {
        VStack(spacing:0) {
            SkyLetter()
                .padding(.horizontal,8).padding(.top,19).padding(.bottom,26)
            signInCard
            HStack(spacing:12) {
                Image(systemName:"lock").font(.title3)
                Text("Сеанс хранится в связке ключей iPhone. Никому не передавайте ссылку для входа.")
                    .font(.footnote).fixedSize(horizontal:false,vertical:true)
            }
            .foregroundStyle(Color.white.opacity(0.8)).padding(.horizontal,32).padding(.top,14)
            Button {showSettings = true} label:{
                HStack(spacing:13) {
                    Image(systemName:"gearshape").font(.title3).foregroundStyle(Color.novaViolet)
                    Text("Настройки").font(.body)
                    Spacer()
                    Image(systemName:"chevron.right").font(.subheadline.bold()).foregroundStyle(Color.novaMuted)
                }
                .frame(minHeight:47).padding(.horizontal,18)
                .background(GlassPanel(radius:14))
            }.buttonStyle(.plain).padding(.horizontal,15).padding(.top,24)
        }
        .frame(maxWidth:440)
        .padding(.bottom,12).frame(maxWidth:.infinity)
        .foregroundStyle(.white)
    }
    private var signInCard:some View {
        VStack(spacing:14) {
            Text("Вход в профиль").font(.title2.bold())
            if shop.loginStage.ticket != nil {
                Text("Если бот попросил зарегистрироваться, завершите регистрацию в Telegram и нажмите «Войти через Telegram» ещё раз.")
                    .font(.subheadline).fixedSize(horizontal:false,vertical:true)
                HStack(spacing:8) {
                    if shop.checkingLogin {ProgressView().tint(.white).controlSize(.small)}
                    Text(shop.loginStatus).font(.footnote).fixedSize(horizontal:false,vertical:true)
                }.foregroundStyle(Color.novaMuted)
            } else {
                Text(shop.waiting ? shop.loginStatus :
                    "Подтвердите вход в боте и вернитесь в приложение. Подписка и серверы загрузятся автоматически.")
                    .foregroundStyle(Color.white.opacity(0.82))
                    .font(.subheadline).fixedSize(horizontal:false,vertical:true)
            }
            if let issue = shop.note {
                Label(issue,systemImage:"exclamationmark.circle").font(.footnote)
                    .foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            }
            Button {shop.login(m)} label:{
                HStack(spacing:13) {
                    if shop.loginStage.canStart {Image(systemName:"paperplane.fill")}
                    else {ProgressView().tint(.white)}
                    Text("Войти через Telegram").font(.headline)
                }
                .frame(maxWidth:.infinity,minHeight:46)
                .foregroundStyle(.white)
                .background(LinearGradient(colors:[Color(red:0,green:0.61,blue:1),Color(red:0.12,green:0.2,blue:1)],startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:13,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:13,style:.continuous).strokeBorder(.white.opacity(0.3),lineWidth:0.7))
            }.buttonStyle(.plain)
            .disabled(!shop.loginStage.canStart)
            .padding(.top,3)
            if shop.waiting {
                if shop.loginStage.ticket != nil {
                    Button("Проверить вход"){shop.checkLogin(m,now:true)}
                        .foregroundStyle(Color.novaViolet).disabled(shop.checkingLogin)
                }
                Button("Отменить вход"){shop.cancelLogin()}.foregroundStyle(.white)
            } else {
                Button {tab = 1} label:{
                    Label("Своя подписка",systemImage:"link").font(.headline)
                        .foregroundStyle(Color.novaViolet)
                }.buttonStyle(.plain)
            }
        }
        .multilineTextAlignment(.center)
        .padding(16).frame(maxWidth:.infinity)
        .background(GlassPanel(radius:19,emphasized:true)).padding(.horizontal,15)
    }
}
struct StorePage<Value:Decodable,Content:View>:View {
    @EnvironmentObject var shop:Shop
    let path:String
    let content:(Value)->Content
    @State private var value:Value?
    @State private var error:String?
    init(_ path:String,_ type:Value.Type,@ViewBuilder content:@escaping (Value)->Content) {
        self.path = path
        self.content = content
    }
    var body:some View {
        Group {
            if let value {
                content(value)
            } else if let error {
                StoreNotice(text:error)
                Button("Повторить") {self.error = nil}
            } else {
                ProgressView("Загрузка…").task(id:path){await fetch()}
            }
        }
    }
    @MainActor private func fetch() async {
        do {
            let item = try await shop.call(path,Value.self)
            try Task.checkCancellation()
            value = item
        } catch {if !Task.isCancelled {self.error = Shop.message(error)}}
    }
}
