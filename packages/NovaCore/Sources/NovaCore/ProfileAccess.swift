import Foundation

/// A biometric reply is valid only for the foreground attempt that requested it.
public struct ProfileAccess {
    public private(set) var enabled:Bool
    public private(set) var locked:Bool
    private var ticket:UUID?
    private var attempted = false
    private var confirmed:UUID?

    public enum Screen: Equatable {case locked, signIn, account}
    public func screen(authorized:Bool) -> Screen {
        if locked {return .locked}
        return authorized ? .account : .signIn
    }

    // LocalAuthentication can reply while iOS still covers the scene.
    // Keep the ticket outstanding so a second prompt cannot start in that gap.
    public mutating func confirmUnlock(_ id:UUID,active:Bool) -> Bool {
        guard locked, ticket == id else {return false}
        if active {return finish(id,authenticated:true)}
        confirmed = id
        return false
    }

    public mutating func resumeUnlock() -> Bool {
        guard locked, let confirmed else {return false}
        return finish(confirmed,authenticated:true)
    }

    public var wantsAutomaticUnlock:Bool {locked && !attempted && !verifying}
    public mutating func leaveProfile() {
        if locked {
            ticket = nil
            confirmed = nil
            attempted = false
        }
    }
    public var verifying:Bool {ticket != nil}

    public init(enabled:Bool) {
        self.enabled = enabled
        locked = enabled
    }

    public mutating func begin() -> UUID? {
        guard ticket == nil else {return nil}
        let id = UUID()
        if locked {attempted = true}
        ticket = id
        return id
    }

    @discardableResult public mutating func finish(_ id:UUID,authenticated:Bool) -> Bool {
        guard id == ticket else {return false}
        ticket = nil
        confirmed = nil
        guard authenticated else {return false}
        if locked {locked = false} else {enabled.toggle()}
        return true
    }

    public mutating func background() {
        ticket = nil
        confirmed = nil
        attempted = false
        locked = enabled
    }
}
