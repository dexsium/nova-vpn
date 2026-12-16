/// Estimate of the carrier's allowlist, independent of Nova's routing rules and VPN reachability.
public struct CellularListReport: Equatable, Sendable {
    public let yandexOrVK: Bool?
    public let googleOrGitHub: Bool?

    public init(results: [String: Bool]) {
        guard let yandex = results["yandex.ru"], let vk = results["vk.com"],
              let google = results["google.com"], let github = results["github.com"] else {
            yandexOrVK = nil
            googleOrGitHub = nil
            return
        }
        yandexOrVK = yandex || vk
        googleOrGitHub = google || github
    }

    public var status: CellularListStatus {
        guard let yandexOrVK, let googleOrGitHub else { return .checking }
        if googleOrGitHub { return .unrestricted }
        return yandexOrVK ? .restricted : .unavailable
    }
}

public enum CellularListStatus: Equatable, Sendable {
    case checking, restricted, unrestricted, unavailable

    public init(results: [String: Bool]) {
        self = CellularListReport(results: results).status
    }

    public var label: String { "БС " + value }

    public var value: String {
        switch self {
        case .checking: return "…"
        case .restricted: return "ON"
        case .unrestricted: return "OFF"
        case .unavailable: return "—"
        }
    }

    public var explanation: String {
        switch self {
        case .checking: return "Проверяем доступность четырёх сайтов через сотовую сеть."
        case .restricted: return "Похоже, оператор включил белый список."
        case .unrestricted: return "Признаков белого списка у оператора нет."
        case .unavailable: return "Определить режим оператора пока не удалось."
        }
    }
}
