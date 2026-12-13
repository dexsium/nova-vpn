import Foundation

/// A biometric reply is valid only for the foreground attempt that requested it.
public struct ProfileAccess {
    public private(set) var enabled:Bool
    public private(set) var locked:Bool
    private var ticket:UUID?
    public var verifying:Bool {ticket != nil}

    public init(enabled:Bool) {
        self.enabled = enabled
        locked = enabled
    }

    public mutating func begin() -> UUID? {
        guard ticket == nil else {return nil}
        let id = UUID()
        ticket = id
        return id
    }

    @discardableResult public mutating func finish(_ id:UUID,authenticated:Bool) -> Bool {
        guard id == ticket else {return false}
        ticket = nil
        guard authenticated else {return false}
        if locked {locked = false} else {enabled.toggle()}
        return true
    }

    public mutating func background() {
        ticket = nil
        locked = enabled
    }
}
