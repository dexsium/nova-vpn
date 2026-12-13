import SwiftUI
import Foundation
import Security
import LocalAuthentication
import NovaCore

private enum StoreKey {
    static var query:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:(Bundle.main.bundleIdentifier ?? "NovaVPN") + ".cabinet",
         kSecAttrAccount as String:"telegram"]
    }
    static func read() throws -> Cabinet.Tokens? {
        var q = query
        q[kSecReturnData as String] = true
        var item:CFTypeRef?
        let code = SecItemCopyMatching(q as CFDictionary,&item)
        if code == errSecItemNotFound {return nil}
        guard code == errSecSuccess, let d = item as? Data else {throw ShopFailure.key}
        return try JSONDecoder().decode(Cabinet.Tokens.self,from:d)
    }
    static func put(_ tokens:Cabinet.Tokens) throws {
        var fields:[String:Any] = [kSecValueData as String:try JSONEncoder().encode(tokens),
                                   kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let code = SecItemUpdate(query as CFDictionary,fields as CFDictionary)
        if code == errSecSuccess {return}
        fields.merge(query){_,new in new}
        guard code == errSecItemNotFound, SecItemAdd(fields as CFDictionary,nil) == errSecSuccess else {throw ShopFailure.key}
    }
    static func clear() throws {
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
    @Published private(set) var authorized = false
    @Published private(set) var loading = false
    @Published private(set) var waiting = false
    @Published private(set) var locked = false
    @Published private(set) var protected = UserDefaults.standard.bool(forKey:"Nova.Shop.protected")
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
    private var verifying = false
    private var lastImport:Date?
    private var foreground = true
    private var showOnReturn = false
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
        if error is URLError {return "Не удалось связаться с магазином. Сохранённые серверы доступны без входа."}
        if error is LAError {return "Подтвердите личность на iPhone."}
        return ShopFailure.invalid.localizedDescription
    }
    private func request(_ path:String, verb:String = "GET", data:[String:Any]? = nil,
                         bearer:String? = nil) async throws -> (Int,Data) {
        guard let url = URL(string:Cabinet.home.absoluteString+"/api/cabinet/"+path),
              url.scheme == "https",url.host == Cabinet.home.host, url.path.hasPrefix("/api/cabinet/")
        else {throw ShopFailure.invalid}
        var r = URLRequest(url:url)
        r.httpMethod = verb
        r.setValue("application/json",forHTTPHeaderField:"Accept")
        r.setValue("NovaVPN/1.12.0 (iOS)",forHTTPHeaderField:"User-Agent")
        if let bearer {r.setValue("Bearer "+bearer,forHTTPHeaderField:"Authorization")}
        if let data {
            r.setValue("application/json",forHTTPHeaderField:"Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject:data)
        }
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
            try StoreKey.put(pair)
            tokens = pair
            return pair
        }
        renewal = work
        return try await work.value
    }
    func call<T:Decodable>(_ path:String,_ type:T.Type,verb:String = "GET",data:[String:Any]? = nil) async throws -> T {
        guard let current = tokens,!locked else {throw ShopFailure.session}
        let gen = generation
        var response = try await request(path,verb:verb,data:data,bearer:current.accessToken)
        guard gen == generation, !locked else {throw CancellationError()}
        if response.0 == 401 {
            let pair = try await refresh(current)
            guard gen == generation, !locked else {throw CancellationError()}
            response = try await request(path,verb:verb,data:data,bearer:pair.accessToken)
        }
        guard gen == generation, !locked else {throw CancellationError()}
        return try Cabinet.decode(type,Self.check(response))
    }
    func runChange(_ action:() async throws -> Void) async throws {
        guard !changing, !locked else {throw ShopFailure.notice("Дождитесь завершения операции.")}
        changing = true
        defer { changing = false }
        do {try await action()}
        catch is URLError {throw ShopFailure.notice("Ответ не получен. Перед повтором проверьте историю операций и состояние подписки.")}
    }
    func start(_ m:Model) async {
        guard !started else {return}
        started = true
        if protected {locked = true;return}
        await restore(m)
    }
    private func restore(_ m:Model) async {
        do {
            tokens = try StoreKey.read()
            authorized = tokens != nil
            if authorized {await reload(m,forceImport:true)}
        } catch {note = Self.message(error)}
    }
    func login(_ m:Model) {
        guard !waiting,!authorized,!locked else {return}
        waiting = true
        note = nil
        let gen = generation
        loginTask = Task {
            defer {if gen == generation {waiting = false;loginTask = nil}}
            do {
                let r = try await request("auth/deeplink/request",verb:"POST")
                let ticket = try Cabinet.decode(Cabinet.Challenge.self,Self.check(r))
                try Task.checkCancellation()
                guard let url = ticket.link else {throw ShopFailure.invalid}
                let until = Date().addingTimeInterval(Double(min(ticket.expiresIn,300)))
                guard await UIApplication.shared.open(url) else {throw ShopFailure.notice("Не удалось открыть Telegram.")}
                while Date() < until {
                    try await Task.sleep(nanoseconds:2_000_000_000)
                    if !foreground {continue}
                    let response = try await request("auth/deeplink/poll",verb:"POST",data:["token":ticket.token])
                    if response.0 == 202 {continue}
                    let pair = try Cabinet.decode(Cabinet.Tokens.self,Self.check(response))
                    do {
                        guard gen == generation, !Task.isCancelled else {throw CancellationError()}
                        try StoreKey.put(pair)
                    } catch {
                        _ = try? await request("auth/logout",verb:"POST",data:["refresh_token":pair.refreshToken])
                        throw error
                    }
                    tokens = pair
                    authorized = true
                    waiting = false
                    await reload(m,forceImport:true)
                    return
                }
                throw ShopFailure.server(410)
            } catch {
                if !Task.isCancelled && gen == generation {note = Self.message(error)}
            }
        }
    }
    func cancelLogin() {
        loginTask?.cancel()
        loginTask = nil
        generation = UUID()
        waiting = false
    }
    func reload(_ m:Model,forceImport:Bool = false) async {
        guard authorized,!locked,!loading else {return}
        loading = true
        defer {loading = false}
        note = nil
        do {
            let user = try await call("auth/me",Cabinet.User.self)
            profile = user
            let list:Cabinet.Memberships
            do {list = try await call("subscriptions",Cabinet.Memberships.self)}
            catch ShopFailure.server(404) {list = try await call("subscription",Cabinet.Memberships.self)}
            plans = list.subscriptions
            multiple = list.multi
            lastUpdate = Date()
            var missing = false
            for item in plans where item.active {
                let key = "\(user.id)/\(item.id)"
                if !forceImport,let lastImport,Date().timeIntervalSince(lastImport) < 900,
                   let url = item.link, m.library.records.contains(where:{$0.source == url && !$0.revoked}) {continue}
                if !m.idle || m.busy || m.restoring || m.sourcePrompt != nil {
                    importNote = "Обновление серверов отложено. Отключите VPN и обновите профиль."
                    return
                }
                var link = item.link
                if link == nil && item.hideSubscriptionLink != true {
                    let source = try await call("subscription/connection-link?subscription_id=\(item.id)",Cabinet.Connection.self)
                    link = source.link
                }
                guard let url = link else {missing = true;continue}
                guard !locked, authorized, !Task.isCancelled else {return}
                await m.load(url.absoluteString,shopKey:key)
                if m.sourcePrompt != nil {importNote = nil;return}
                if !m.library.records.contains(where:{$0.source == url && !$0.revoked}) {missing = true}
            }
            importNote = missing ? "Не все ссылки доступны для импорта. Обновите профиль или обратитесь в поддержку." : nil
            if !missing {lastImport = Date()}
        } catch {
            if !(error is CancellationError) {note = Self.message(error)}
        }
    }
    func scene(_ phase:ScenePhase,model:Model) async {
        foreground = phase == .active
        if phase == .background && protected {
            locked = true
            profile = nil
            plans = []
        }
        guard foreground,authorized,!locked,!waiting,!changing else {return}
        if showOnReturn || lastUpdate.map({Date().timeIntervalSince($0)>60}) != false {
            showOnReturn = false
            await reload(model)
        }
    }
    func paymentOpened() {showOnReturn = true}
    func biometric(_ m:Model,toggle:Bool) async {
        guard !verifying else {return}
        verifying = true
        defer {verifying = false}
        do {
            let context = LAContext()
            let policy:LAPolicy = toggle && !protected ? .deviceOwnerAuthenticationWithBiometrics : .deviceOwnerAuthentication
            guard try await context.evaluatePolicy(policy,localizedReason:"Доступ к профилю Nova VPN") else {return}
            if toggle {
                protected.toggle()
                UserDefaults.standard.set(protected,forKey:"Nova.Shop.protected")
            } else {
                locked = false
                await restore(m)
            }
        } catch {note = Self.message(error)}
    }
    private func reset() {
        renewal?.cancel()
        renewal = nil
        tokens = nil
        generation = UUID()
        profile = nil
        plans = []
        authorized = false
        note = nil
        importNote = nil
        lastUpdate = nil
        lastImport = nil
        protected = false
        locked = false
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
            try StoreKey.clear()
            reset()
            if let old {
                let response = try? await request("auth/logout",verb:"POST",data:["refresh_token":old.refreshToken])
                if response?.0 != 200 {note = "На iPhone выполнен выход. Магазин не подтвердил отзыв сеанса."}
            }
        } catch {note = Self.message(error)}
    }
}
