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
struct ShopProfile:View {
    @EnvironmentObject var shop:Shop
    @EnvironmentObject var m:Model
    @Environment(\.scenePhase) private var phase
    @Binding var tab:Int
    @State private var leave = false
    @State private var showSettings = false
    var body:some View {
        ZStack {
            NightSky()
            if shop.locked || shop.authorized {
                NavigationStack {
                    account.background(NightSky())
                }
                .id(shop.locked)
                .privacySensitive()
                .overlay {
                    if phase != .active {
                        Color.novaInk.ignoresSafeArea().overlay(Image(systemName:"lock.shield").font(.largeTitle))
                    }
                }
            } else {
                welcome
                    .sheet(isPresented:$showSettings) {
                        NavigationStack {
                            Settings()
                                .toolbar {
                                    ToolbarItem(placement:.confirmationAction) {
                                        Button("Готово") {showSettings = false}
                                    }
                                }
                        }
                    }
            }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .environment(\.colorScheme,.dark)
        .onChange(of:shop.authorized) { _ in showSettings = false }
        .onAppear {
            if shop.authorized && !shop.locked && !shop.loading && shop.lastUpdate == nil {
                Task {await shop.reload(m)}
            }
        }
    }
    private var account:some View {
            List {
                if shop.locked {
                    Section {
                        Button {Task {await shop.biometric(m,toggle:false)}} label:{Label("Открыть профиль",systemImage:"lock.open")}
                    }
                } else if shop.authorized {
                    if let user = shop.profile {
                        AccountSummary(user:user)
                        subscriptions
                        actions
                    }
                    Section {
                        Button {Task {await shop.reload(m,forceImport:true)}} label:{Label("Обновить профиль и серверы",systemImage:"arrow.clockwise")}
                            .disabled(shop.loading || shop.changing)
                        if let last = shop.lastUpdate {
                            LabeledContent("Обновлено") {Text(last,style:.time)}
                        }
                        if let note = shop.importNote {StoreNotice(text:note)}
                    }
                }
                if !shop.locked, let warning = shop.sessionWarning {StoreNotice(text:warning)}
                if shop.loading {ProgressView("Обновляем профиль…")}
                if let note = shop.note {StoreNotice(text:note)}
                Section {
                    NavigationLink {Settings()} label:{Label("Настройки",systemImage:"gearshape")}
                    if shop.authorized && !shop.locked {
                        Toggle(isOn:Binding(get:{shop.protected},set:{_ in Task {await shop.biometric(m,toggle:true)}})) {
                            Label("Защитить профиль",systemImage:"faceid")
                        }
                        Button("Выйти из аккаунта",role:.destructive) {leave = true}
                            .disabled(shop.loading || shop.changing)
                    }
                } footer:{
                    if shop.authorized && !shop.locked {
                        Text("Для открытия профиля после сворачивания потребуется Face ID, Touch ID или код iPhone. Список серверов остаётся доступен.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .toolbarBackground(.hidden,for:.navigationBar)
            .navigationTitle("Профиль")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {await shop.reload(m,forceImport:true)}
            .confirmationDialog("Выйти из магазина?",isPresented:$leave,titleVisibility:.visible) {
                Button("Выйти",role:.destructive) {Task {await shop.logout(m)}}
            } message: {Text("Сеанс и автоматически добавленные подписки будут удалены с этого iPhone. Вручную добавленные подписки сохранятся.")}
    }
    private var welcome:some View {
        ScrollView(showsIndicators:false) {
            VStack(spacing:0) {
                Text("Профиль").font(.title.bold()).accessibilityAddTraits(.isHeader)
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
            .frame(maxWidth:440).padding(.top,18)
            .padding(.bottom,12).frame(maxWidth:.infinity)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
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
    @ViewBuilder private var subscriptions:some View {
        Section("Подписки") {
            ForEach(shop.plans) {item in
                MembershipRow(item:item)
                NavigationLink {StorePlans(item:item)} label:{Label("Тариф и продление",systemImage:"calendar")}
                NavigationLink {StoreDevices(item:item)} label:{Label("Мои устройства",systemImage:"iphone.and.arrow.forward")}
                if item.active {
                    Button {tab = 1} label:{Label("Открыть серверы",systemImage:"server.rack")}
                }
            }
            if shop.plans.isEmpty || shop.multiple {
                NavigationLink {StorePlans(item:nil)} label:{Label("Купить подписку",systemImage:"plus.circle")}
            }
        }
    }
    private var actions:some View {
        Section {
            NavigationLink {StoreTopUp()} label:{Label("Пополнить баланс",systemImage:"plus.circle")}
            NavigationLink {StoreHistory()} label:{Label("История операций",systemImage:"creditcard")}
            NavigationLink {StorePromo()} label:{Label("Активировать промокод",systemImage:"gift")}
            NavigationLink {StoreInvite()} label:{Label("Пригласить друзей",systemImage:"person.2")}
            NavigationLink {StoreTickets()} label:{Label("Поддержка",systemImage:"bubble.left.and.bubble.right")}
        }
    }
}
private struct AccountSummary:View {
    let user:Cabinet.User
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            HStack(spacing:12) {
                Text(String(user.name.prefix(1)).uppercased()).font(.title.bold())
                    .frame(width:52,height:52).background(.white.opacity(0.18),in:Circle())
                VStack(alignment:.leading,spacing:4) {
                    Text(user.name).font(.headline)
                    if let handle = user.username,!handle.isEmpty { Text("@"+handle).font(.subheadline) }
                    else if let id = user.telegramId {Text("Telegram · "+String(id)).font(.caption)}
                }
            }
            VStack(alignment:.leading,spacing:4) {
                Text("Баланс").font(.subheadline)
                Text(shopMoney(user.balanceKopeks)).font(.largeTitle.bold()).monospacedDigit().minimumScaleFactor(0.6)
            }
        }
        .padding(6).frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(.white)
        .listRowBackground(ZStack {
            GlassPanel(radius:18,emphasized:true)
            StarMap().opacity(0.40).offset(x:80,y:8)
        }.clipped())
    }
}
private struct MembershipRow:View {
    let item:Cabinet.Membership
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text(item.title).font(.headline)
            Label(item.active ? "Активна" : (item.isExpired == true ? "Срок истёк" : "Неактивна"),systemImage:item.active ? "checkmark.circle.fill":"pause.circle")
                .foregroundColor(item.active ? .green:.orange)
            LabeledContent("Действует до",value:shopDate(item.endDate))
            if let days = item.daysLeft,days >= 0 {LabeledContent("Осталось дней",value:String(days))}
            if let limit = item.deviceLimit {LabeledContent("Лимит устройств",value:limit == 0 ? "Без лимита" : String(limit))}
            if let used = item.trafficUsedGb,let maxGB = item.trafficLimitGb {
                LabeledContent("Трафик",value:String(format:"%.2f",used)+" / "+(maxGB > 0 ? String(format:"%.0f",maxGB) : "∞")+" ГБ")
                if maxGB > 0 {ProgressView(value:min(1,max(0,used/maxGB)))}
            }
        }.font(.subheadline).padding(.vertical,5)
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
