import UIKit
import NovaCore
import UserNotifications

final class PushDelegate:NSObject,UIApplicationDelegate {
    func application(_ application:UIApplication,didRegisterForRemoteNotificationsWithDeviceToken token:Data) {
        NovaAlerts.shared.receivedToken(token)
    }
    func application(_ application:UIApplication,didFailToRegisterForRemoteNotificationsWithError error:Error) {
        NovaAlerts.shared.registrationFailed(error)
    }
}

extension Shop {
    func registerPush(force:Bool = false) async {
        let alerts = NovaAlerts.shared
        guard authorized,!locked,!changing,!pushBusy,let user = profile else {return}
        guard let token = alerts.token else {
            alerts.requestToken(force:force)
            return
        }
        let owner = NovaAlerts.digest(String(user.id))
        if !force,pushOwner == owner,pushToken == token,alerts.remoteReady,Date() < refreshPushAfter {return}
        if !force,alerts.status != .received,Date() < retryPushAfter {return}
        pushBusy = true
        defer {pushBusy = false}
        alerts.status = .registering
        do {
            let response = try await call("push/ios/register",Cabinet.PushReceipt.self,verb:"POST",data:["token":token])
            guard response.success else {throw ShopFailure.invalid}
            guard profile?.id == user.id,authorized,!locked,alerts.token == token else {
                if alerts.status == .registering {alerts.status = .received}
                return
            }
            pushOwner = owner
            pushToken = token
            retryPushAfter = .distantPast
            refreshPushAfter = Date(timeIntervalSinceNow:86400)
            alerts.status = .registered
        } catch {
            guard alerts.token == token,alerts.status == .registering else {return}
            guard !Task.isCancelled,profile?.id == user.id,authorized,!locked else {
                alerts.status = .received
                return
            }
            let delay:TimeInterval
            if case ShopFailure.server(let code) = error {
                alerts.status = .service(code)
                delay = code == 429 ? 60 : 30
            } else if let network = error as? URLError {
                alerts.status = .network(network.code.rawValue)
                delay = 10
            } else {
                alerts.status = .failed
                delay = 30
            }
            retryPushAfter = Date(timeIntervalSinceNow:delay)
        }
    }

    func unregisterPush() async {
        let alerts = NovaAlerts.shared
        if let token = alerts.token ?? pushToken {
            _ = try? await call("push/ios/unregister",Cabinet.PushReceipt.self,verb:"POST",data:["token":token])
        }
    }
}
