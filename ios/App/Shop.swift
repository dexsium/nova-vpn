import SwiftUI
import Foundation
import Security
import LocalAuthentication
import NovaCore
import BackgroundTasks

private enum StoreKey {
    static var query:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:(Bundle.main.bundleIdentifier ?? "NovaVPN") + ".cabinet",
         kSecAttrAccount as String:"telegram"]
    }
    private static var pendingQuery: [String:Any] {
        var item = query
        item[kSecAttrAccount as String] = "telegram.pending"
        return item
    }
    static func read() throws -> Cabinet.Tokens? { try fetch(query) }
    static func readPending() throws -> Cabinet.PendingLogin? { try fetch(pendingQuery) }
    private static func fetch<T:Decodable>(_ attributes:[String:Any]) throws -> T? {
        var q = attributes
        q[kSecReturnData as String] = true
        var item:CFTypeRef?
        let code = SecItemCopyMatching(q as CFDictionary,&item)
        if code == errSecItemNotFound {return nil}
        guard code == errSecSuccess, let d = item as? Data else {throw ShopFailure.key}
        return try JSONDecoder().decode(T.self,from:d)
    }
    static func put(_ tokens:Cabinet.Tokens) throws { try store(tokens,query) }
    static func putPending(_ ticket:Cabinet.PendingLogin) throws { try store(ticket,pendingQuery) }
    private static func store<T:Encodable>(_ tokens:T,_ query:[String:Any]) throws {
        var fields:[String:Any] = [kSecValueData as String:try JSONEncoder().encode(tokens),
                                   kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let code = SecItemUpdate(query as CFDictionary,fields as CFDictionary)
        if code == errSecSuccess {return}
        fields.merge(query){_,new in new}
        guard code == errSecItemNotFound, SecItemAdd(fields as CFDictionary,nil) == errSecSuccess else {throw ShopFailure.key}
    }
    static func clearPending() throws { try erase(pendingQuery) }
    static func clear() throws { try erase(query) }
    private static func erase(_ query:[String:Any]) throws {
        let code = SecItemDelete(query as CFDictionary)
        guard code == errSecSuccess || code == errSecItemNotFound else {throw ShopFailure.key}
    }
}

enum ShopFailure:LocalizedError {
    case key,session,invalid,server(Int),notice(String)
    var errorDescription:String? {
        switch self {
        case .key: return "Сеанс не сохранён. Проверьте доступ к связке ключей iPhone."
        case .session: return "Войдите через Telegram ещё раз."
        case .invalid: return "Магазин вернул неожиданный ответ. Обновите данные."
        case .server(403):return "Магазин ограничил доступ к этому действию."
        case .server(409):return "Условия изменились. Обновите страницу перед повтором."
        case .server(410):return "Срок входа истёк. Запросите новую ссылку."
        case .server(429):return "Слишком много запросов. Повторите через минуту."
        case .server(let code):return "Магазин отклонил запрос (HTTP \(code))."
        case .notice(let message):return message
        }
    }
}

@MainActor final class Shop:ObservableObject {
    @Published private(set) var profile:Cabinet.User?
    @Published private(set) var plans:[Cabinet.Membership] = []
    @Published private var connectionLinks:[Int:Cabinet.Connection] = [:]
    @Published private(set) var addingPlan:Int?
    @Published private(set) var authorized = false
    @Published private(set) var loading = false
    @Published private(set) var loginStage: Cabinet.LoginStage = .idle
    var waiting: Bool { loginStage.inProgress }
    @Published private var protection = ProfileAccess(enabled:UserDefaults.standard.bool(forKey:"Nova.Shop.protected"))
    var locked:Bool {protection.locked}
    var profileScreen:ProfileAccess.Screen {protection.screen(authorized:authorized)}
    var protected:Bool {protection.enabled}
    var verifying:Bool {protection.verifying}
    @Published private(set) var multiple = false
    @Published var note:String?
    @Published var importNote:String?
    @Published private(set) var lastUpdate:Date?
    @Published private(set) var changing = false
    private var tokens:Cabinet.Tokens?
    private var renewal:Task<Cabinet.Tokens,Error>?
    private var generation = UUID()
    private var loginTask:Task<Void,Never>?
    private var started = false
    private var authContext:LAContext?
    private var pendingUnlockReload = false
    private var lastImport:Date?
    private var foreground = true
    private var showOnReturn = false
    @Published var checkout:TopUpSession?
    private let session:URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 35
        return URLSession(configuration:config)
    }()
    static func message(_ error:Error) -> String {
        if let failure = error as? ShopFailure {return failure.localizedDescription}
        if let network = error as? URLError {return Cabinet.ProfileNetwork.message(network.code)}
        if error is LAError {return "Подтвердите личность на iPhone."}
        return ShopFailure.invalid.localizedDescription
    }
    private func request(_ path:String, verb:String = "GET", data:[String:Any]? = nil,
                         bearer:String? = nil,upload:Cabinet.TicketBody? = nil) async throws -> (Int,Data) {
        guard let url = URL(string:Cabinet.home.absoluteString+"/api/cabinet/"+path),
              url.scheme == "https",url.host == Cabinet.home.host, url.path.hasPrefix("/api/cabinet/")
        else {throw ShopFailure.invalid}
        var r = URLRequest(url:url)
        r.httpMethod = verb
        r.setValue("application/json",forHTTPHeaderField:"Accept")
        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "iOS"
        r.setValue("NovaVPN/\(version) (iOS)",forHTTPHeaderField:"User-Agent")
        if let bearer {r.setValue("Bearer "+bearer,forHTTPHeaderField:"Authorization")}
        if let upload {
            guard path == "media/upload",verb == "POST",data == nil,bearer != nil else {throw ShopFailure.invalid}
            r.setValue("multipart/form-data; boundary=\(upload.boundary)",forHTTPHeaderField:"Content-Type")
            r.httpBody = upload.bytes
        } else if let data {
            r.setValue("application/json",forHTTPHeaderField:"Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject:data)
        }
        let gen = generation
        do {
            return try await send(r,using:upload == nil ? session : mediaSession)
        } catch let error as URLError {
            guard Cabinet.ProfileNetwork.mayRetry(path,verb:verb,after:error.code) else {throw error}
            try await Task.sleep(nanoseconds:1_000_000_000)
            guard generation == gen,!locked,foreground else {throw error}
            try Task.checkCancellation()
            // A network change can leave the old session with a stale pooled connection.
            let fresh = URLSession(configuration:session.configuration)
            defer {fresh.finishTasksAndInvalidate()}
            return try await send(r,using:fresh)
        }
    }

    private func send(_ r:URLRequest,using session:URLSession) async throws -> (Int,Data) {
        let (bytes,response) = try await session.bytes(for:r,delegate:NoRedirect())
        guard let http = response as? HTTPURLResponse,http.url?.host == Cabinet.home.host,
              http.expectedContentLength < 4_194_304 else {throw ShopFailure.invalid}
        var body = Data()
        for try await byte in bytes {
            guard body.count < 4_194_304 else {throw ShopFailure.invalid}
            body.append(byte)
        }
        return (http.statusCode,body)
    }
    private static func check(_ response:(Int,Data)) throws -> Data {
        guard (200...299).contains(response.0) else {
            if [400,402,409,422].contains(response.0),
               let json = try? JSONSerialization.jsonObject(with:response.1) as? [String:Any],
               let msg = json["detail"] as? String ?? (json["detail"] as? [String:Any])?["message"] as? String,
               msg.count < 240, msg.range(of:"[А-Яа-я]",options:.regularExpression) != nil,
               !msg.contains("://") {throw ShopFailure.notice(msg)}
            throw ShopFailure.server(response.0)
        }
        return response.1
    }
    private func refresh(_ old:Cabinet.Tokens) async throws -> Cabinet.Tokens {
        if let renewal {return try await renewal.value}
        if let tokens,tokens.accessToken != old.accessToken {return tokens}
        let gen = generation
        let work = Task<Cabinet.Tokens,Error> {
            defer {if gen == generation {renewal = nil}}
            let response = try await request("auth/refresh",verb:"POST",data:["refresh_token":old.refreshToken])
            guard gen == generation else {throw CancellationError()}
            if response.0 == 401 {
                try StoreKey.clear()
                reset()
                throw ShopFailure.session
            }
            let pair = try Cabinet.decode(Cabinet.Tokens.self,Self.check(response))
            do {try StoreKey.put(pair);sessionWarning = nil}
            catch {sessionWarning = "Сеанс обновлён только в памяти. При перезапуске может потребоваться вход."}
            tokens = pair
            return pair
        }
        renewal = work
        return try await work.value
    }
    private let mediaSession:URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 180
        return URLSession(configuration:config)
    }()

    func ticketFile(_ media:Cabinet.TicketMedia) async throws -> URL {
        guard authorized,!locked,let url = media.downloadURL else {throw ShopFailure.invalid}
        let gen = generation
        let (file,response) = try await mediaSession.download(for:URLRequest(url:url),delegate:NoRedirect())
        guard gen == generation,authorized,!locked,!Task.isCancelled,
              let http = response as? HTTPURLResponse,http.statusCode == 200,http.url == url else {
            try? FileManager.default.removeItem(at:file)
            throw ShopFailure.invalid
        }
        return file
    }

    func call<T:Decodable>(_ path:String,_ type:T.Type,verb:String = "GET",data:[String:Any]? = nil,
                           upload:Cabinet.TicketBody? = nil) async throws -> T {
        guard let current = tokens,!locked else {throw ShopFailure.session}
        let gen = generation
        var response = try await request(path,verb:verb,data:data,bearer:current.accessToken,upload:upload)
        guard gen == generation, !locked else {throw CancellationError()}
        if response.0 == 401 {
            let pair = try await refresh(current)
            guard gen == generation, !locked else {throw CancellationError()}
            response = try await request(path,verb:verb,data:data,bearer:pair.accessToken,upload:upload)
        }
        guard gen == generation, !locked else {throw CancellationError()}
        return try Cabinet.decode(type,Self.check(response))
    }
    func runChange(uncertain:String? = nil,_ action:() async throws -> Void) async throws {
        guard !changing, !locked else {throw ShopFailure.notice("Дождитесь завершения операции.")}
        changing = true
        defer { changing = false }
        do {try await action()}
        catch is URLError {throw ShopFailure.notice(uncertain ?? "Ответ не получен. Перед повтором проверьте историю операций и состояние подписки.")}
    }
    @Published private(set) var profileRequest = UUID()
    @Published private(set) var checkingLogin = false
    @Published private(set) var loginStatus = ""
    @Published private(set) var sessionWarning: String?
    private var nextPoll = Date.distantPast
    private var pollTask: Task<Void,Never>?
    private var limitedUntil = Date.distantPast

    func start(_ m:Model) async {
        guard !started else {return}
        started = true
        if locked {return}
        await restore(m)
    }
    private func restore(_ m:Model,afterUnlock:Bool = false) async {
        guard !waiting, !locked else {return}
        do {
            if tokens == nil {tokens = try StoreKey.read()}
            authorized = tokens != nil
            if authorized {
                try? StoreKey.clearPending()
                if afterUnlock && loading {pendingUnlockReload = true;return}
                await reload(m,forceImport:!afterUnlock)
            } else if let saved = try StoreKey.readPending() {
                guard saved.isValid() else {endLogin(ShopFailure.server(410));return}
                loginStage = .pending(saved)
                loginStatus = "Проверяем подтверждение…"
                profileRequest = UUID()
                checkLogin(m,now:true)
            }
        } catch {
            if afterUnlock && protected {protection.background()}
            note = Self.message(error)
        }
    }
    func login(_ m:Model) {
        guard !authorized, !locked, loginStage.canStart else {return}
        // Retire the existing request before creating a new one. Its late reply
        // must never sign the user into the wrong Telegram account.
        if waiting {cancelLogin()}
        loginStage = .opening
        loginStatus = "Открываем Telegram…"
        note = nil
        let gen = generation
        loginTask = Task {
            defer {if gen == generation {loginTask = nil}}
            do {
                let r = try await request("auth/deeplink/request",verb:"POST")
                let ticket = try Cabinet.decode(Cabinet.Challenge.self,Self.check(r))
                try Task.checkCancellation()
                guard gen == generation, let url = ticket.link else {throw ShopFailure.invalid}
                let state = try Cabinet.PendingLogin(ticket)
                do {try StoreKey.putPending(state)}
                catch {note = "Ожидание входа хранится только в памяти. Не выгружайте Nova до подтверждения."}
                loginStage = .pending(state)
                nextPoll = Date().addingTimeInterval(2)
                limitedUntil = .distantPast
                loginStatus = "Подтвердите вход в боте и вернитесь сюда."
                let opened = await UIApplication.shared.open(url)
                guard gen == generation,!Task.isCancelled else {return}
                if !opened {throw ShopFailure.notice("Не удалось открыть Telegram.")}
            } catch {
                if !Task.isCancelled && gen == generation {endLogin(error)}
            }
        }
    }

    func checkLogin(_ m:Model,now:Bool = false) {
        guard let pending = loginStage.ticket, foreground, !locked, !authorized, pollTask == nil,
              UIApplication.shared.applicationState == .active else {return}
        guard pending.isValid() else {endLogin(ShopFailure.server(410));return}
        guard Date() >= limitedUntil, now || Date() >= nextPoll else {return}
        let gen = generation
        checkingLogin = true
        if now {loginStatus = "Проверяем подтверждение…"}
        pollTask = Task {
            // The server hands out this session once. Finish saving it if the
            // app moves to the background between receiving and storing it.
            let background = UIApplication.shared.beginBackgroundTask(withName:"Nova Telegram",expirationHandler:nil)
            defer {
                if background != .invalid {UIApplication.shared.endBackgroundTask(background)}
                if gen == generation {pollTask = nil;checkingLogin = false}
            }
            do {
                let reply = try await request("auth/deeplink/poll",verb:"POST",data:["token":pending.token])
                let result = try Cabinet.LoginReply.parse(status:reply.0,data:reply.1)
                guard gen == generation, !Task.isCancelled else {
                    if case .success(let value) = result {
                        _ = try? await request("auth/logout",verb:"POST",data:["refresh_token":value.tokens.refreshToken])
                    }
                    return
                }
                switch result {
                case .pending:
                    loginStatus = "Подтверждения пока нет. Продолжаем проверку."
                    nextPoll = Date().addingTimeInterval(2)
                case .throttled:
                    limitedUntil = Date().addingTimeInterval(60)
                    loginStatus = "Магазин просит немного подождать. Повторим через минуту."
                case .retry: retryLater()
                case .expired: endLogin(ShopFailure.server(410))
                case .rejected(let status): endLogin(ShopFailure.server(status))
                case .success(let value):
                    do {try StoreKey.put(value.tokens);sessionWarning = nil}
                    catch {sessionWarning = "Не удалось записать сеанс в связку ключей. Вход действует до закрытия приложения."}
                    tokens = value.tokens
                    authorized = true
                    profile = value.profile
                    loginStage = .idle
                    loginStatus = ""
                    try? StoreKey.clearPending()
                    checkingLogin = false
                    note = nil
                    profileRequest = UUID()
                    if foreground && !locked {
                        Task {await reload(m,forceImport:true)}
                    } else {showOnReturn = true}
                }
            } catch {
                guard !Task.isCancelled,gen == generation else {return}
                if error is URLError || error is CancellationError {retryLater()}
                else {endLogin(error)}
            }
        }
    }
    private func retryLater() {
        loginStatus = "Связь с магазином прервалась. Повторим проверку автоматически."
        nextPoll = Date().addingTimeInterval(4)
    }
    private func endLogin(_ error:Error? = nil) {
        loginStage = .idle
        try? StoreKey.clearPending()
        checkingLogin = false
        loginStatus = ""
        if let error {note = Self.message(error)}
    }
    func cancelLogin() {
        guard waiting else {return}
        generation = UUID()
        loginTask?.cancel()
        loginTask = nil
        // Keep a sent request alive only to revoke a session that the server
        // may already have issued. The generation check protects the new attempt.
        pollTask = nil
        nextPoll = .distantPast
        limitedUntil = .distantPast
        note = nil
        endLogin()
    }
    func canShowLink(for item:Cabinet.Membership) -> Bool {
        authorized && !locked && profile != nil && item.allowsLink && connectionLinks[item.id]?.hideLink != true
    }

    func link(for item:Cabinet.Membership) -> URL? {
        guard authorized, !locked, profile != nil,
              let current = plans.first(where:{$0.id == item.id}) else {return nil}
        return current.resolvedLink(connectionLinks[current.id])
    }

    private func resolve(_ item:Cabinet.Membership) async throws -> URL? {
        guard canShowLink(for:item) else {return nil}
        if let url = link(for:item) {return url}
        let source = try await call("subscription/connection-link?subscription_id=\(item.id)",Cabinet.Connection.self)
        guard authorized, !locked, !Task.isCancelled else {throw CancellationError()}
        connectionLinks[item.id] = source
        return link(for:item)
    }

    private func finishLoading(_ m:Model) {
        loading = false
        guard pendingUnlockReload else {return}
        pendingUnlockReload = false
        if authorized && !locked {Task {await reload(m)}}
    }

    func addToVPN(_ item:Cabinet.Membership, model m:Model) async {
        guard authorized, !locked, !loading, !changing, let user = profile,
              let current = plans.first(where:{$0.id == item.id}), current.allowsLink else {return}
        loading = true
        addingPlan = current.id
        defer {addingPlan = nil; finishLoading(m)}
        do {
            guard let url = try await resolve(current) else {
                m.message = "Магазин не предоставил ссылку для этой подписки."
                return
            }
            guard authorized, !locked, profile?.id == user.id, !Task.isCancelled else {return}
            if let existing = m.library.records.first(where:{
                $0.source == url && !$0.revoked && $0.snapshot.serviceError == nil && !$0.snapshot.nodes.isEmpty &&
                    !m.access.needsRegistration(url,record:$0)
            }) {
                m.revealSubscription = existing.id
                return
            }
            guard !m.busy, !m.restoring, m.sourcePrompt == nil else {
                m.message = "Дождитесь завершения обновления и повторите добавление."
                return
            }
            let key = current.libraryKey(userID:user.id)
            guard m.canRefresh else {
                m.message = "Дождитесь завершения переключения VPN."
                return
            }
            let restore = m.library.records.contains {
                $0.source == url && $0.snapshot.nodes.isEmpty && $0.deletedServerCount > 0
            }
            await m.load(url.absoluteString,shopKey:key,reveal:true,restoreDeleted:restore)
        } catch {
            if !(error is CancellationError) {m.message = Self.message(error)}
        }
    }

    func reload(_ m:Model,forceImport:Bool = false) async {
        guard authorized,!locked,!loading else {return}
        loading = true
        defer {finishLoading(m)}
        note = nil
        do {
            let user = try await call("auth/me",Cabinet.User.self)
            if let checkout, checkout.owner != user.id {self.checkout = nil}
            if profile?.id != user.id {plans = []; connectionLinks = [:]}
            profile = user
            selectInbox(NovaAlerts.digest(String(user.id)))
            let list:Cabinet.Memberships
            do {list = try await call("subscriptions",Cabinet.Memberships.self)}
            catch ShopFailure.server(404) {list = try await call("subscription",Cabinet.Memberships.self)}
            connectionLinks = [:]
            plans = list.subscriptions
            multiple = list.multi
            lastUpdate = Date()
            var missing = false
            var deferred = false
            importNote = nil
            for item in plans where item.allowsLink {
                if m.library.suppressedShopImports?.contains(item.libraryKey(userID:user.id)) == true {continue}
                let url:URL
                do {
                    guard let resolved = try await resolve(item) else {
                        if canShowLink(for:item) {missing = true}
                        continue
                    }
                    url = resolved
                } catch {
                    guard authorized, !locked, !(error is CancellationError) else {return}
                    missing = true
                    continue
                }
                guard authorized, !locked, !Task.isCancelled else {return}
                if m.library.suppressedSubscriptionSources?.contains(url.absoluteString) == true {continue}
                if !forceImport,let lastImport,Date().timeIntervalSince(lastImport) < 900,
                   m.library.records.contains(where:{
                       $0.source == url && !$0.revoked && !m.access.needsRegistration(url,record:$0)
                   }) {continue}
                if !m.canRefresh {
                    deferred = true
                    continue
                }
                if m.library.suppressedShopImports?.contains(item.libraryKey(userID:user.id)) == true {continue}
                if m.library.suppressedSubscriptionSources?.contains(url.absoluteString) == true {continue}
                await m.load(url.absoluteString,shopKey:item.libraryKey(userID:user.id))
                guard authorized, !locked, !Task.isCancelled else {return}
                if m.sourcePrompt != nil {return}
                if !m.library.records.contains(where:{$0.source == url && !$0.revoked}) {missing = true}
            }
            if deferred {
                importNote = "Обновление серверов отложено. Повторите после завершения текущей операции."
                return
            }
            importNote = missing ? "Не все ссылки доступны для импорта. Обновите профиль или обратитесь в поддержку." : nil
            if !missing {lastImport = Date()}
        } catch {
            if !(error is CancellationError) {note = Self.message(error)}
        }
    }
    func scene(_ phase:ScenePhase,model:Model) {
        foreground = phase == .active
        if phase == .background {
            authContext?.invalidate()
            authContext = nil
            protection.background()
            if authorized && !protected {NovaAlerts.shared.scheduleCheck()}
            pendingUnlockReload = false
        }
        if phase == .background && locked {
            lastUpdate = nil
            note = nil
            profile = nil
            connectionLinks = [:]
            plans = []
        }
        if foreground && locked && protection.resumeUnlock() {
            Task {await restore(model,afterUnlock:true)}
            return
        }
        if foreground && waiting {checkLogin(model,now:true);return}
        guard foreground,authorized,!locked,!waiting,!changing else {return}
        // The invoice checks its own status on return and fetches the
        // new balance after confirmation. Avoid a concurrent stale reload.
        if checkout != nil && profile != nil {return}
        if showOnReturn || lastUpdate.map({Date().timeIntervalSince($0)>60}) != false {
            showOnReturn = false
            Task {await reload(model)}
        }
    }
    func refreshBalance(for bill:TopUpSession) async throws -> Int {
        let user = try await call("auth/me",Cabinet.User.self)
        try Task.checkCancellation()
        guard checkout === bill, user.id == bill.owner, profile?.id == user.id,
              authorized, !locked else {throw CancellationError()}
        profile = user
        return user.balanceKopeks
    }
    func leaveProfile() {
        guard locked else {return}
        authContext?.invalidate()
        authContext = nil
        protection.leaveProfile()
    }

    func unlockIfNeeded(_ m:Model) async {
        guard foreground,protection.wantsAutomaticUnlock else {return}
        await biometric(m,toggle:false)
    }

    func biometric(_ m:Model,toggle:Bool) async {
        guard (toggle ? (authorized && !locked) : locked), let ticket = protection.begin() else {return}
        note = nil
        let context = LAContext()
        authContext = context
        let policy:LAPolicy = toggle && !protected ? .deviceOwnerAuthenticationWithBiometrics : .deviceOwnerAuthentication
        do {
            let passed = try await context.evaluatePolicy(policy,localizedReason:"Доступ к профилю Nova VPN")
            guard authContext === context else {return}
            authContext = nil
            guard passed else {
                protection.finish(ticket,authenticated:false)
                note = "Не удалось подтвердить вход. Повторите попытку."
                return
            }
            if toggle {
                guard protection.finish(ticket,authenticated:true) else {return}
                UserDefaults.standard.set(protected,forKey:"Nova.Shop.protected")
            } else if protection.confirmUnlock(ticket,active:foreground) {
                await restore(m,afterUnlock:true)
            }
        } catch {
            guard authContext === context else {return}
            authContext = nil
            protection.finish(ticket,authenticated:false)
            note = Self.message(error)
        }
    }
    @Published private(set) var inbox = SupportInbox()
    private var inboxOwner:String?
    private var pollingSupport = false
    var pushOwner:String?
    var pushToken:String?
    var pushBusy = false
    var retryPushAfter = Date.distantPast
    var refreshPushAfter = Date.distantPast
    private var reading = Set<Int>()

    private func persistInbox(_ owner:String) {
        if let data = try? JSONEncoder().encode(inbox) {
            UserDefaults.standard.set(data,forKey:"Nova.inbox."+owner)
        }
    }

    private func selectInbox(_ owner:String) {
        guard owner != inboxOwner else {return}
        if let old = inboxOwner {NovaAlerts.shared.clearSupport(Set(inbox.unread.keys),owner:old)}
        inboxOwner = owner
        inbox = UserDefaults.standard.data(forKey:"Nova.inbox."+owner)
            .flatMap{try? JSONDecoder().decode(SupportInbox.self,from:$0)} ?? SupportInbox()
    }

    func pollSupport(background:Bool = false) async {
        guard !pollingSupport,reading.isEmpty,!locked,!waiting,!changing else {return}
        pollingSupport = true
        defer {pollingSupport = false}
        let gen = generation
        do {
            if background {
                guard !protected,UIApplication.shared.isProtectedDataAvailable else {return}
                if tokens == nil {tokens = try StoreKey.read()}
            }
            guard tokens != nil,background || (foreground && authorized) else {return}
            let user:Int
            if let profile { user = profile.id }
            else if background {user = try await call("auth/me",Cabinet.User.self).id}
            else {return}
            let owner = NovaAlerts.digest(String(user))
            var events = [Cabinet.TicketEvent]()
            repeat {
                let page = try await call("tickets/notifications?unread_only=true&limit=100&offset=\(events.count)",Cabinet.TicketEvents.self)
                events.append(contentsOf:page.items)
                if page.items.isEmpty || events.count >= page.unreadCount {break}
            } while events.count < 1000 && !Task.isCancelled
            guard gen == generation,!locked,!Task.isCancelled,reading.isEmpty,background || foreground else {return}
            selectInbox(owner)
            let previous = Set(inbox.unread.keys)
            var next = inbox
            let fresh = next.update(events)
            if next != inbox {
                inbox = next
                persistInbox(owner)
                NovaAlerts.shared.clearSupport(previous.subtracting(next.unread.keys),owner:owner)
            }
            if !fresh.isEmpty && !NovaAlerts.shared.remoteReady {
                await NovaAlerts.shared.notify(fresh,events:events,owner:owner)
                if gen != generation {NovaAlerts.shared.clearSupport(fresh,owner:owner)}
            }
        } catch {
            // A temporary connection failure must not clear unread replies or interrupt the VPN.
        }
    }

    func acknowledge(ticket:Int,events:[Int]) async {
        guard !events.isEmpty,!locked,let owner = inboxOwner,reading.insert(ticket).inserted else {return}
        defer {reading.remove(ticket)}
        for id in events {
            guard !Task.isCancelled,owner == inboxOwner,!locked else {return}
            guard let reply = try? await call("tickets/notifications/\(id)/read",Cabinet.TicketRead.self,verb:"POST"),
                  reply.success,owner == inboxOwner else {continue}
            inbox.acknowledge([id],ticket:ticket)
            persistInbox(owner)
        }
        if inbox.unread[ticket] == nil {NovaAlerts.shared.clearSupport([ticket],owner:owner)}
    }

    func refreshSupportInBackground() async {
        guard !protected else {return}
        await pollSupport(background:true)
        if tokens != nil && !protected {NovaAlerts.shared.scheduleCheck()}
    }

    private func reset() {
        checkout = nil
        if let owner = inboxOwner {
            NovaAlerts.shared.clearSupport(Set(inbox.unread.keys),owner:owner)
            UserDefaults.standard.removeObject(forKey:"Nova.inbox."+owner)
        }
        inboxOwner = nil
        inbox = SupportInbox()
        pushOwner = nil
        pushToken = nil
        retryPushAfter = .distantPast
        refreshPushAfter = .distantPast
        NovaAlerts.shared.endSession()
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier:NovaAlerts.refreshID)
        renewal?.cancel()
        renewal = nil
        tokens = nil
        sessionWarning = nil
        loginStage = .idle
        try? StoreKey.clearPending()
        generation = UUID()
        profile = nil
        connectionLinks = [:]
        plans = []
        authorized = false
        note = nil
        importNote = nil
        lastUpdate = nil
        lastImport = nil
        authContext?.invalidate()
        authContext = nil
        protection = ProfileAccess(enabled:false)
        pendingUnlockReload = false
        UserDefaults.standard.removeObject(forKey:"Nova.Shop.protected")
    }
    func logout(_ m:Model) async {
        guard !loading,!changing,!m.busy,m.idle else {note = "Отключите VPN и дождитесь завершения операций.";return}
        let old = tokens
        loading = true
        defer {loading = false}
        do {
            for id in Set(m.library.shopRecords?.values.map{$0} ?? []) {
                if let item = m.library.records.first(where:{$0.id == id}) {
                    await m.remove(item)
                    guard !m.library.records.contains(where:{$0.id == id}) else {throw ShopFailure.notice("Не удалось удалить профиль VPN.")}
                }
            }
            await unregisterPush()
            try StoreKey.clear()
            reset()
            if let old {
                let response = try? await request("auth/logout",verb:"POST",data:["refresh_token":old.refreshToken])
                if response?.0 != 200 {note = "На iPhone выполнен выход. Магазин не подтвердил отзыв сеанса."}
            }
        } catch {note = Self.message(error)}
    }
}
