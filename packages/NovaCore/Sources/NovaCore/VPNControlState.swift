#if canImport(NetworkExtension)
import NetworkExtension

/// Keep the OS tunnel state separate from the result of an internet probe.
public enum VPNControlState: Equatable {
    case loading, choose, off, preparing, connecting, reconnecting, switching, on, stopping, unknown

    public init(status: NEVPNStatus, loaded: Bool, selected: Bool, starting: Bool, switching: Bool) {
        if switching { self = .switching; return }
        switch status {
        case .connected: self = .on
        case .connecting: self = .connecting
        case .reasserting: self = .reconnecting
        case .disconnecting: self = .stopping
        case .invalid, .disconnected:
            if !loaded { self = .loading }
            else if starting { self = .preparing }
            else { self = selected ? .off : .choose }
        @unknown default: self = .unknown
        }
    }

    public var title: String {
        switch self {
        case .choose, .off: return "VPN выключен"
        case .on: return "VPN включён"
        case .loading: return "Проверяем статус VPN…"
        case .preparing: return "Подготовка VPN…"
        case .connecting: return "Подключение…"
        case .reconnecting: return "Переподключение…"
        case .switching: return "Смена сервера…"
        case .stopping: return "Отключение…"
        case .unknown: return "Статус VPN неизвестен"
        }
    }

    public var action: String? {
        switch self {
        case .choose: return "Выбрать сервер"
        case .off: return "Включить VPN"
        case .on: return "Отключить VPN"
        case .connecting, .reconnecting: return "Отменить"
        default: return nil
        }
    }
}
#endif
