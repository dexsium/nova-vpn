import SwiftUI
import NovaCore
import UserNotifications
import BackgroundTasks
import CryptoKit

struct ReminderPlan:Equatable {
    var dates:[String:Date] = [:]
    var keepCabinet = false
    var hasAccount = false

    @MainActor init(_ model:Model,_ shop:Shop) {
        let library = model.library
        let owned = Set(library.shopRecords?.values.map{$0} ?? [])
        hasAccount = shop.authorized
        keepCabinet = shop.locked || (shop.authorized && shop.lastUpdate == nil)
        var covered = Set<UUID>()
        if let user = shop.profile,!keepCabinet {
            for plan in shop.plans {
                let key = plan.libraryKey(userID:user.id)
                let bound = library.shopRecords?[key]
                let link = shop.link(for:plan)
                let record = library.records.first{$0.id == bound || (link != nil && $0.source == link)}
                if let record {covered.insert(record.id)}
                guard plan.active else {continue}
                if let end = RenewalReminder.parse(plan.endDate) ?? SubscriptionTraffic(header:record?.usage).expiry {
                    dates["shop." + NovaAlerts.digest(key)] = end
                }
            }
        }
        for item in library.records where !item.revoked && !covered.contains(item.id) && !owned.contains(item.id) {
            if let date = SubscriptionTraffic(header:item.usage).expiry {
                dates["local." + item.id.uuidString] = date
            }
        }
    }
}

@MainActor final class NovaAlerts:NSObject,ObservableObject,UNUserNotificationCenterDelegate {
    static let shared = NovaAlerts()
    static let refreshID = "io.github.dexsium.novavpn.support"
    private let center = UNUserNotificationCenter.current()
    enum Target:Equatable {case expiry, support(String,Int)}
    @Published var target:Target?
    @Published private(set) var token:String?
    @Published private(set) var incoming = UUID()
    @Published var status = Cabinet.PushStatus.idle
    var remoteReady:Bool {status == .registered}
    private var acceptingToken = false
    private var lastRegistration = Date.distantPast
    private var waitForApple:Task<Void,Never>?

    func requestToken(force:Bool = false) {
        guard permission == .authorized || permission == .provisional || permission == .ephemeral,
              UIApplication.shared.applicationState == .active,
              force || Date().timeIntervalSince(lastRegistration) >= 30 else {return}
        lastRegistration = Date()
        acceptingToken = true
        waitForApple?.cancel()
        if token == nil {
            status = .waiting
            waitForApple = Task {
                do {try await Task.sleep(nanoseconds:15_000_000_000)}
                catch {return}
                if status == .waiting {status = .delayed}
            }
        }
        UIApplication.shared.registerForRemoteNotifications()
    }

    func receivedToken(_ data:Data) {
        guard acceptingToken,!data.isEmpty else {return}
        waitForApple?.cancel()
        let value = data.map{String(format:"%02x",$0)}.joined()
        if token != value {
            status = .received
            token = value
        }
    }
    func registrationFailed(_ error:Error) {
        guard acceptingToken else {return}
        waitForApple?.cancel()
        token = nil
        status = .appleError(error as NSError)
    }
    private func stopRegistration() {
        waitForApple?.cancel()
        acceptingToken = false
        lastRegistration = .distantPast
        token = nil
        status = .idle
    }
    func endSession() {
        stopRegistration()
        target = nil
        UIApplication.shared.unregisterForRemoteNotifications()
        Task {
            let delivered = await center.deliveredNotifications()
            center.removeDeliveredNotifications(withIdentifiers:delivered.filter {
                $0.request.trigger is UNPushNotificationTrigger
            }.map{ $0.request.identifier })
        }
    }
    @Published private(set) var permission:UNAuthorizationStatus = .notDetermined
    private var permissionRequest:Task<Void,Never>?
    private var revision = 0

    nonisolated static func digest(_ value:String) -> String {
        SHA256.hash(data:Data(value.utf8)).prefix(12).map{String(format:"%02x",$0)}.joined()
    }
    func start() {center.delegate = self}
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,
            willPresent notification:UNNotification) async -> UNNotificationPresentationOptions {
        if notification.request.trigger is UNPushNotificationTrigger {
            await MainActor.run {self.incoming = UUID()}
        }
        return [.banner,.list,.sound]
    }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,
            didReceive response:UNNotificationResponse) async {
        let request = response.notification.request
        let payload = request.content.userInfo
        if request.trigger is UNPushNotificationTrigger,
           let owner = payload["nova_owner"] as? String,let ticket = payload["nova_ticket"] as? Int,ticket > 0 {
            await MainActor.run {
                self.incoming = UUID()
                self.target = .support(owner,ticket)
            }
            return
        }
        let id = request.identifier
        await MainActor.run {
            if id.hasPrefix("expiry.") {self.target = .expiry}
            let parts = id.split(separator:".")
            if parts.count == 3,parts[0] == "support",let ticket = Int(parts[2]) {
                self.target = .support(String(parts[1]),ticket)
            }
        }
    }

    func sync(_ plan:ReminderPlan) async {
        revision += 1
        let token = revision
        var state = await center.notificationSettings().authorizationStatus
        if state == .notDetermined, !plan.dates.isEmpty || plan.hasAccount {
            if permissionRequest == nil {
                permissionRequest = Task {
                    _ = try? await center.requestAuthorization(options:[.alert,.sound])
                    permissionRequest = nil
                }
            }
            await permissionRequest?.value
            state = await center.notificationSettings().authorizationStatus
        }
        guard token == revision,!Task.isCancelled else {return}
        permission = state
        guard state == .authorized || state == .provisional || state == .ephemeral else {
            stopRegistration()
            return
        }
        if plan.hasAccount {requestToken()}
        let pending = await center.pendingNotificationRequests()
        guard token == revision,!Task.isCancelled else {return}
        let managed = pending.filter{$0.identifier.hasPrefix("expiry.") &&
            !(plan.keepCabinet && $0.identifier.hasPrefix("expiry.shop."))}
        let reserve = pending.count - managed.count
        let wanted = RenewalReminder.scheduled(plan.dates,now:Date(),calendar:.current).prefix(max(0,60-reserve))
        let keys = Set(wanted.map(\.id))
        let stale = managed.map(\.identifier).filter{!keys.contains($0)}
        center.removePendingNotificationRequests(withIdentifiers:stale)
        center.removeDeliveredNotifications(withIdentifiers:stale)
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT:0)!
        for reminder in wanted {
            guard token == revision,!Task.isCancelled else {return}
            if let previous = managed.first(where:{$0.identifier == reminder.id}),
               let trigger = previous.trigger as? UNCalendarNotificationTrigger,
               let fire = trigger.nextTriggerDate(),abs(fire.timeIntervalSince(reminder.fire)) < 1 {continue}
            let info = UNMutableNotificationContent()
            info.title = "Nova VPN · Срок подписки"
            info.body = reminder.text
            info.sound = .default
            let parts = calendar.dateComponents([.timeZone,.year,.month,.day,.hour,.minute,.second],from:reminder.fire)
            let when = UNCalendarNotificationTrigger(dateMatching:parts,repeats:false)
            try? await center.add(UNNotificationRequest(identifier:reminder.id,content:info,trigger:when))
        }
    }
    func notify(_ tickets:Set<Int>,events:[Cabinet.TicketEvent],owner:String) async {
        for ticket in tickets.sorted().prefix(3) {
            guard !Task.isCancelled else {return}
            let info = UNMutableNotificationContent()
            info.title = "Поддержка Nova VPN"
            info.body = events.contains(where:{$0.ticketId == ticket && $0.isReply})
                ? "Поддержка ответила на ваше обращение." : "В вашем обращении есть обновление."
            info.sound = .default
            try? await center.add(UNNotificationRequest(identifier:"support.\(owner).\(ticket)",content:info,trigger:nil))
        }
    }
    func clearSupport(_ tickets:Set<Int>,owner:String) {
        let ids = tickets.map{"support.\(owner).\($0)"}
        center.removeDeliveredNotifications(withIdentifiers:ids)
        center.removePendingNotificationRequests(withIdentifiers:ids)
        guard !tickets.isEmpty else {return}
        Task {
            let delivered = await center.deliveredNotifications()
            center.removeDeliveredNotifications(withIdentifiers:delivered.filter {
                let info = $0.request.content.userInfo
                return info["nova_owner"] as? String == owner && tickets.contains(info["nova_ticket"] as? Int ?? -1)
            }.map{$0.request.identifier})
        }
    }
    func scheduleCheck() {
        let request = BGAppRefreshTaskRequest(identifier:Self.refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow:15*60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
