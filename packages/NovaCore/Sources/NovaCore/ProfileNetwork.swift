import Foundation

extension Cabinet {
    public enum ProfileNetwork {
        // Only retry a login challenge if no connection could be established.
        // Never replay a refresh, a consumed Telegram ticket, a purchase or an upload.
        public static func mayRetry(_ path:String,verb:String,after code:URLError.Code) -> Bool {
            let read = verb == "GET" && path == "auth/me"
            let start = verb == "POST" && path == "auth/deeplink/request"
            switch code {
            case .dnsLookupFailed,.cannotFindHost,.cannotConnectToHost,.notConnectedToInternet:
                return read || start
            case .networkConnectionLost,.timedOut: return read
            default: return false
            }
        }

        public static func message(_ code:URLError.Code) -> String {
            switch code {
            case .notConnectedToInternet: return "Нет подключения к интернету. Проверьте сеть и повторите."
            case .dataNotAllowed: return "Для Nova недоступны мобильные данные. Проверьте настройки iPhone."
            case .dnsLookupFailed,.cannotFindHost: return "Не удалось определить адрес магазина. Проверьте подключение и повторите."
            case .cannotConnectToHost: return "Соединение с магазином не установлено. Проверьте сеть и повторите."
            case .networkConnectionLost: return "Соединение с магазином прервалось. Повторите запрос."
            case .timedOut: return "Магазин не ответил вовремя. Повторите запрос."
            case .secureConnectionFailed,.serverCertificateUntrusted,.serverCertificateHasUnknownRoot,
                 .serverCertificateHasBadDate,.serverCertificateNotYetValid:
                return "Не удалось установить защищённое соединение с магазином. Проверьте дату и время iPhone."
            case .cancelled: return "Запрос к магазину прерван. Повторите попытку."
            default: return "Не удалось связаться с магазином. Код сети \(code.rawValue)."
            }
        }
    }
}

extension Cabinet {
    public enum PushStatus: Equatable {
        case idle, waiting, delayed, received, registering, registered
        case apple(Int, signing:Bool)
        case service(Int), network(Int), failed

        public static func appleError(_ error:NSError) -> Self {
            let signing = (error.domain == NSCocoaErrorDomain && error.code == 3000)
                || error.localizedDescription.lowercased().contains("aps-environment")
            return .apple(error.code,signing:signing)
        }

        public var title:String {
            switch self {
            case .idle: return "Не подключены"
            case .waiting: return "Запрос к iOS…"
            case .delayed: return "Нет ответа iOS"
            case .received: return "Токен получен"
            case .registering: return "Регистрация…"
            case .registered: return "Push подключены"
            case .apple(let code,_): return "Ошибка iOS \(code)"
            case .service(let code): return "Кабинет · HTTP \(code)"
            case .network(let code): return "Сеть · \(code)"
            case .failed: return "Нет подтверждения"
            }
        }

        public var detail:String? {
            switch self {
            case .apple(_,true):
                return "iOS не нашла право aps-environment. Переподпишите основное приложение профилем NovaVPN-Push-AdHoc, сохранив aps-environment = production."
            case .apple(_,false),.delayed:
                return "iPhone не выдал токен push. Проверьте соединение и повторите регистрацию."
            case .network,.service,.failed:
                return "iOS выдала токен, но кабинет не подтвердил регистрацию. Nova продолжает проверять ответы в приложении."
            default: return nil
            }
        }
        public var busy:Bool { self == .waiting || self == .registering }
    }
}
