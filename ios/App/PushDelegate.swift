import UIKit
import NovaCore
import UserNotifications

final class PushDelegate:NSObject,UIApplicationDelegate {
    func application(_ application:UIApplication,didRegisterForRemoteNotificationsWithDeviceToken token:Data) {
        NovaAlerts.shared.receivedToken(token)
    }
    func application(_ application:UIApplication,didFailToRegisterForRemoteNotificationsWithError error:Error) {
        NovaAlerts.shared.registrationFailed()
    }
}

extension Shop {
    func registerPush() async {
        let alerts = NovaAlerts.shared
        guard authorized,!locked,!changing,!pushBusy,let user = profile,let token = alerts.token else {return}
        let owner = NovaAlerts.digest(String(user.id))
        if pushOwner == owner,pushToken == token,Date() < refreshPushAfter {return}
        guard Date() >= retryPushAfter else {return}
        pushBusy = true
        defer {pushBusy = false}
        do {
            let response = try await call("push/ios/register",Cabinet.PushReceipt.self,verb:"POST",data:["token":token])
            guard profile?.id == user.id,authorized,!locked,alerts.token == token,response.success else {return}
            pushOwner = owner
            pushToken = token
            refreshPushAfter = Date(timeIntervalSinceNow:86400)
            alerts.remoteReady = true
        } catch {
            if !Task.isCancelled {
                retryPushAfter = Date(timeIntervalSinceNow:300)
                alerts.remoteReady = false
            }
        }
    }

    func unregisterPush() async {
        let alerts = NovaAlerts.shared
        if let token = alerts.token ?? pushToken {
            _ = try? await call("push/ios/unregister",Cabinet.PushReceipt.self,verb:"POST",data:["token":token])
        }
    }
}
