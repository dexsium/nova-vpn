/// Estimate of the carrier's allowlist, independent of Nova's routing rules and VPN reachability.
public enum CellularListStatus: Equatable, Sendable {
    case checking, restricted, unrestricted, unavailable

    public init(results: [String: Bool]) {
        guard let yandex = results["yandex.ru"], let vk = results["vk.com"],
              let google = results["google.com"], let github = results["github.com"] else {
            self = .checking
            return
        }
        if google || github {
            self = .unrestricted
        } else if yandex || vk {
            self = .restricted
        } else {
            self = .unavailable
        }
    }

    public var label: String {
        switch self {
        case .checking: return "БС …"
        case .restricted: return "БС ON"
        case .unrestricted: return "БС OFF"
        case .unavailable: return "БС —"
        }
    }

    public var explanation: String {
        switch self {
        case .checking: return "Проверяем доступность четырёх сайтов через сотовую сеть."
        case .restricted: return "Похоже, оператор включил белый список. Яндекс или VK доступны, а Google и GitHub не ответили."
        case .unrestricted: return "Признаков белого списка нет. Через мобильную сеть доступен Google или GitHub."
        case .unavailable: return "Ни один из четырёх сайтов не ответил. Определить режим оператора пока нельзя."
        }
    }
}
