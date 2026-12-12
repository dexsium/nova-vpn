public struct ReconnectWindow {
    private var failures:[Double] = []
    public init() {}
    public mutating func record(_ now:Double) -> Bool {
        failures.removeAll {now - $0 > 300}
        failures.append(now)
        guard failures.count >= 3 else {return false}
        failures.removeAll()
        return true
    }
}
