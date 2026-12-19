import Foundation

extension RouteStatus.Event {
    var moment: Date { Date(timeIntervalSince1970: Double(time ?? 0) / 1000) }
    var network: String {
        switch link {
        case "wifi": return "Wi-Fi"
        case "cellular": return "Сотовая сеть"
        case "ethernet": return "Ethernet"
        case "offline": return "Нет сети"
        default: return "Сеть неизвестна"
        }
    }
    var routeLabel: String {
        if reason == "xray-profile" || reason == "xray-dns" {return "Xray"}
        switch route {
        case "vpn": return "VPN"
        case "direct": return "Напрямую"
        default: return "Остановлено"
        }
    }
    var why: String {
        switch reason {
        case "domain": return "Домен из списка"
        case "ip": return "IP из списка"
        case "all": return "Весь трафик"
        case "xray-profile": return "Правила подписки"
        case "xray-dns": return "DNS подписки"
        case "default": return "Вне списка"
        case "network-dns": return "DNS сети"
        case "nova-dns": return "DNS Nova"
        default: return "Маршрут не выбран"
        }
    }
    var operation: String {
        var parts = [transport]
        if let request, !request.isEmpty {
            if transport.hasPrefix("DNS/") { parts.append(request) }
            else if request == "TLS" || request == "QUIC" { parts.append(request) }
            else { parts.append("HTTP " + request) }
        }
        if let port, port > 0 { parts.append("порт \(port)") }
        if let family { parts.append(family) }
        return parts.joined(separator: " · ")
    }
    var addressLabel: String? {
        guard let address, !address.isEmpty else { return nil }
        return (transport.hasPrefix("DNS/") ? "DNS-сервер " : "IP назначения ") + address
    }
    var serviceLabel: String? {
        let discovery = transport.hasPrefix("DNS/") ? " · только запрос DNS" : ""
        switch service {
        case "courier": return "APNs · courier" + discovery
        case "init": return "APNs · служебный init" + discovery
        case "sender": return "APNs · отправка провайдером" + discovery
        case "push": return "Apple Push · назначение не уточнено" + discovery
        case "candidate": return "Предположительно APNs · сеть Apple и TCP 5223"
        default: break
        }
        if transport.hasPrefix("DNS/") { return "DNS" }
        if request == "QUIC" { return "QUIC" }
        if request == "TLS" { return "TLS" }
        if let request, !request.isEmpty { return "HTTP" }
        switch port {
        case 53: return "Предположительно DNS"
        case 80: return "Предположительно HTTP"
        case 123 where transport == "UDP": return "Предположительно NTP"
        case 443 where transport == "UDP": return "Предположительно QUIC"
        case 443 where transport == "TCP": return "Предположительно HTTPS"
        case 853 where transport == "TCP": return "Предположительно DNS поверх TLS"
        case 853 where transport == "UDP": return "Предположительно DNS поверх QUIC"
        default: return nil
        }
    }
    var step: String {
        switch stage {
        case "capacity": return "Приём соединения"
        case "inspect": return "Определение назначения"
        case "dial": return "Открытие соединения"
        case "send": return "Отправка запроса"
        case "read": return replySeen == true ? "Чтение ответа" : "Ожидание ответа"
        case "upload": return route == "vpn" ? "От приложения к ядру VPN" : "От приложения к серверу"
        case "download": return route == "vpn" ? "От ядра VPN к приложению" : "От сервера к приложению"
        case "relay": return "Передача данных"
        case "deliver": return "Возврат ответа приложению"
        case "dns": return "Ответ DNS"
        case "observed": return "Начало запроса"
        case "reply": return "Первые данные"
        default: return "Маршрутизация"
        }
    }
    var result: String {
        guard failed, let replySeen else { return outcome }
        let evidence = replySeen ? "Получены данные до ошибки" : "Данные ответа пока не получены"
        return outcome + " · " + evidence
    }
    private var outcome: String {
        if stage == "reply" { return service == nil ? "Получены первые данные" : "Получены данные, доставка уведомления не подтверждена" }
        if stage == "capacity" { return "Достигнут лимит одновременных соединений" }
        if stage == "inspect" { return "Не удалось прочитать начало запроса" }
        switch detail {
        case "timeout": return "Истекло время ожидания"
        case "route": return "Нет доступного маршрута к адресу"
        case "interface": return "Сетевой интерфейс или адрес недоступен"
        case "refused": return "Соединение отклонено"
        case "reset": return "Соединение сброшено"
        case "denied": return "Система запретила сетевой доступ"
        case "closed": return "Соединение закрыто"
        case "aborted": return "Соединение прервано"
        case "cancelled": return "Операция отменена"
        case "endpoint-closed": return "Локальный сокет закрыт"
        case "pipe": return "Канал передачи закрыт"
        case "nxdomain": return "NXDOMAIN · DNS не нашёл домен"
        case "servfail": return "SERVFAIL · DNS не смог обработать запрос"
        case "refused-dns": return "REFUSED · DNS отклонил запрос"
        case "malformed": return "Некорректный формат ответа DNS"
        case "mismatch": return "Ответ DNS не соответствует запросу"
        case "empty": return "DNS ответил без записей этого типа"
        case "truncated": return "Сокращённый ответ DNS, возможен повтор по TCP"
        default: break
        }
        if let detail, detail.hasPrefix("rcode-") { return "Код ошибки DNS " + String(detail.dropFirst(6)) }
        if failed { return "Ошибка, точная причина неизвестна" }
        if stage == "dns" { return "DNS вернул ответ" }
        if stage == "observed" { return "Запрос получен от приложения" }
        if route == "vpn" { return "Передано ядру VPN, доставка не подтверждена" }
        return transport == "TCP" ? "TCP-соединение установлено" : "UDP-сокет открыт, ответ не подтверждён"
    }
    var identity: String { "№\(flow ?? 0)" }
    var site: String? { host.flatMap { $0.isEmpty ? nil : $0 } }
    var mode: String { "Правила v\(version ?? 0) · список " + (enabled == true ? "включён" : "выключен") }
}

enum RouteReportText {
    static func make(_ entries: [RouteStatus.Event], version: String, context: String = "") -> String {
        guard !entries.isEmpty || !context.isEmpty else { return "" }
        let stamp = ISO8601DateFormatter()
        stamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let header = "Nova VPN · \(version) · Маршрутизация · UTC · записей \(entries.count)" +
            " · с именами сайтов и IP"
        let rows = entries.reversed().map { event -> String in
            var fields = [stamp.string(from: event.moment), event.identity, event.network,
                          event.mode, event.routeLabel, event.why]
            if event.bound == true { fields.append("Привязка к интерфейсу") }
            fields.append(event.site ?? "Домен неизвестен")
            if let address = event.addressLabel { fields.append(address) }
            if let service = event.serviceLabel { fields.append(service) }
            fields.append(contentsOf: [event.operation, event.step, event.failed ? "Ошибка" : "Событие",
                                       event.result, "\(event.ms ?? 0) мс"])
            return fields.joined(separator: " · ")
        }
        return ([header, context].filter { !$0.isEmpty } + rows).joined(separator: "\n")
    }
}
