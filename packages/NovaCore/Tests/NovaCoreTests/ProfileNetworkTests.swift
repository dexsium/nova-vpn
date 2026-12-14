import Foundation
import XCTest
import NovaCore

final class ProfileNetworkTests:XCTestCase {
    func testReadCanRecoverButAnIssuedLoginIsNeverReplayed() {
        for code:URLError.Code in [.timedOut,.networkConnectionLost] {
            XCTAssertTrue(Cabinet.ProfileNetwork.mayRetry("auth/me",verb:"GET",after:code))
            XCTAssertFalse(Cabinet.ProfileNetwork.mayRetry("auth/deeplink/request",verb:"POST",after:code))
        }
        for code:URLError.Code in [.cannotFindHost,.dnsLookupFailed,.cannotConnectToHost,.notConnectedToInternet] {
            XCTAssertTrue(Cabinet.ProfileNetwork.mayRetry("auth/deeplink/request",verb:"POST",after:code))
            XCTAssertTrue(Cabinet.ProfileNetwork.mayRetry("auth/me",verb:"GET",after:code))
            for path in ["auth/refresh","auth/logout","auth/deeplink/poll","media/upload","subscription/renew","push/ios/register"] {
                XCTAssertFalse(Cabinet.ProfileNetwork.mayRetry(path,verb:"POST",after:code))
            }
        }
        for code:URLError.Code in [.secureConnectionFailed,.serverCertificateUntrusted,.cancelled,.dataNotAllowed] {
            XCTAssertFalse(Cabinet.ProfileNetwork.mayRetry("auth/me",verb:"GET",after:code))
            XCTAssertFalse(Cabinet.ProfileNetwork.mayRetry("auth/deeplink/request",verb:"POST",after:code))
        }
    }

    func testAPNsErrorsDoNotExposeUserInfo() {
        let missing = NSError(domain:NSCocoaErrorDomain,code:3000)
        XCTAssertEqual(Cabinet.PushStatus.appleError(missing),.apple(3000,signing:true))
        let other = NSError(domain:"Test",code:77,userInfo:[NSLocalizedDescriptionKey:"private detail"])
        let failure = Cabinet.PushStatus.appleError(other)
        XCTAssertEqual(failure,.apple(77,signing:false))
        XCTAssertFalse((failure.title + (failure.detail ?? "")).contains("private detail"))
        XCTAssertNotEqual(failure.title,Cabinet.PushStatus.service(77).title)
        XCTAssertTrue(Cabinet.PushStatus.waiting.busy)
        XCTAssertFalse(Cabinet.PushStatus.delayed.busy)
        XCTAssertFalse(Cabinet.PushStatus.network(-1001).busy)
    }
}
