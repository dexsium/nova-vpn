import SwiftUI
import NovaCore
import Control

struct LinkImport:View {
    let onAdd:(String) -> Void
    @EnvironmentObject private var m:Model
    @State private var gateway = ""
    @State private var relay = ""
    @State private var user = ""
    @State private var password = ""
    @State private var running = false
    @State private var notice = ""
    @State private var run = UUID()

    private var profile:String? {
        try? NovaLink.enroll(gateway,relay:relay,user:user,password:password)
    }
    var body:some View {
        Form {
            Section {
                SecureField("Код шлюза novalink://…",text:$gateway)
                PasteButton(payloadType:String.self) { values in gateway = values.first ?? "" }
            } header:{Text("Шлюз Nova Link")} footer:{
                Text("Код выдаёт ваш сервер Nova Link. Ссылка комнаты DION для этого подключения не подходит.")
            }
            Section {
                TextField("Адрес TURN с портом",text:$relay).keyboardType(.URL)
                Button("Проверить адрес без ключей"){checkRelay()}.disabled(relay.isEmpty || !m.idle)
                TextField("Имя пользователя TURN",text:$user)
                SecureField("Пароль TURN",text:$password)
            } header:{Text("Ретранслятор TURN с TLS")} footer:{
                Text("Используйте доверенный сервис с поддержкой передачи UDP. Ретранслятор видит IP устройства и адрес шлюза. Шлюз видит сетевые назначения.")
            }
            Section {
                Button("Проверить канал") { test() }.disabled(profile == nil || !m.idle)
                if running {ProgressView("Проверяем TURN и шлюз…")}
                if !notice.isEmpty {Text(notice).font(.footnote)}
                Button("Добавить в подписки") { if let profile { onAdd(profile) } }.disabled(profile == nil)
            } footer:{
                Text("Для проверки выключите Nova VPN. После добавления включите VPN и запустите «Проверить по этапам» для проверки выхода в интернет.")
            }
        }.disabled(running).textInputAutocapitalization(.never).autocorrectionDisabled()
            .navigationTitle("Nova Link").navigationBarTitleDisplayMode(.inline)
            .onChange(of:profile){_ in notice = ""}
            .onChange(of:relay){_ in notice = ""}
            .onDisappear {run = UUID();running = false}
    }
    private func checkRelay() {
        guard !running,m.idle else {return}
        let address = relay.trimmingCharacters(in:.whitespacesAndNewlines)
        let path = m.path
        let id = UUID()
        run = id
        running = true
        notice = ""
        Task { @MainActor in
            let reply:String? = await Task.detached {ControlCheckRelay(address)}.value
            guard run == id else {return}
            running = false
            guard m.path == path,m.idle else {notice = "Сеть изменилась. Повторите проверку.";return}
            switch reply {
            case "ok": notice = "TCP, TLS и STUN работают. Доступ к ретрансляции ещё не проверен."
            case "tcp": notice = "Нет соединения TCP. Проверьте адрес, порт и сеть."
            case "tls": notice = "TCP установлен. Не удалось подтвердить TLS."
            case "binding": notice = "TLS подтверждён. Нет корректного ответа STUN. Сервис может не поддерживать эту проверку."
            default: notice = "Укажите адрес TURN и номер порта через двоеточие."
            }
            m.log("nova.link",notice,network:path,attempt:id,state:reply == "ok" ? "ok" : "failed",duration:0)
        }
    }
    private func test() {
        guard let profile,!running,m.idle else {return}
        let id = UUID()
        run = id
        running = true
        notice = ""
        let path = m.path
        Task { @MainActor in
            defer {if run == id {running = false}}
            do {
                let sub = try await Subscription.load(profile)
                guard let node = sub.snapshot.nodes.first,run == id,m.idle else {return}
                let data = try sub.snapshot.configuration(for:node)
                let reply:String? = await Task.detached {ControlCheckLink(data)}.value
                guard run == id else {return}
                guard m.path == path,m.idle else {notice = "Сеть изменилась. Повторите проверку.";return}
                switch reply {
                case "ok": notice = "TURN и шлюз ответили. Ключ подтверждён."
                case "tls": notice = "Не удалось подключиться к TURN по TLS. Проверьте сеть, адрес и сертификат."
                case "allocation": notice = "TLS установлен. TURN не выделил канал. Проверьте доступ и лимиты."
                case "gateway": notice = "TURN выделил канал. Шлюз не ответил по QUIC или его сертификат не прошёл проверку."
                case "auth": notice = "Ключ шлюза не подтверждён."
                case "timeout": notice = "Истекло время проверки канала."
                default: notice = "Проверьте код шлюза и настройки TURN."
                }
                m.log("nova.link",notice,target:JournalTarget(sub,node),network:path,attempt:id,state:reply == "ok" ? "ok" : "failed",duration:0)
            } catch {notice = "Проверьте код шлюза и настройки TURN."}
        }
    }
}
