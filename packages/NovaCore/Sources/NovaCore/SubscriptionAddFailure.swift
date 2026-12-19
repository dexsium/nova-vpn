import Foundation

/// Only display local text. Network errors can include the private subscription URL.
public struct SubscriptionAddFailure: Equatable, Sendable {
    public let reason: String
    public let suggestion: String?

    public init(_ reason: String, suggestion: String? = nil) {
        self.reason = reason
        self.suggestion = suggestion
    }

    public static let providerNotice = SubscriptionAddFailure(
        "Поставщик подписки не предоставил список серверов.",
        suggestion: "Запросите у него универсальную ссылку на список серверов VLESS."
    )

    public static let unreadableFile = SubscriptionAddFailure(
        "Не удалось прочитать файл подписки.",
        suggestion: "Проверьте доступ к файлу и его размер. Максимальный размер — 5 МБ."
    )

    public init(error: Error) {
        if case ImportError.appNotSupported = error {
            self = .providerNotice
        } else if let reason = (error as? ImportError)?.errorDescription {
            self.init(reason)
        } else if let network = error as? URLError {
            self.init(network.code == .timedOut
                      ? "Поставщик подписки не ответил вовремя."
                      : "Не удалось загрузить подписку.",
                      suggestion: "Проверьте подключение к интернету и повторите попытку.")
        } else {
            self.init("Не удалось прочитать данные подписки.",
                      suggestion: "Проверьте ссылку или выберите другой файл.")
        }
    }
}
