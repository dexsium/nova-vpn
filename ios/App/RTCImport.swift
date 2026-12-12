import SwiftUI
import NovaCore

struct RTCImport:View {
    let onAdd:(String) -> Void
    @State private var service = RTCService.dion
    @State private var room = ""
    @State private var key = ""
    @State private var visible = false
    @State private var problem = false

    var body:some View {
        Form {
            Section {
                Picker("Сервис",selection:$service) {
                    ForEach(RTCService.allCases,id:\.rawValue) {item in Text(item.name).tag(item)}
                }.onChange(of:service) {_ in room = "";key = "";problem = false}
                TextField("HTTPS-ссылка комнаты",text:$room,axis:.vertical)
                    .keyboardType(.URL).lineLimit(1...4).privacySensitive()
                HStack {
                    if visible {TextField("Ключ комнаты",text:$key).privacySensitive()}
                    else {SecureField("Ключ комнаты",text:$key)}
                    Button {visible.toggle()} label:{
                        Label(visible ? "Скрыть ключ" : "Показать ключ",systemImage:visible ? "eye.slash" : "eye")
                            .labelStyle(.iconOnly)
                    }.buttonStyle(.borderless)
                }
                PasteButton(payloadType:String.self) {strings in key = strings.first ?? ""}
                    .accessibilityLabel("Вставить ключ")
                if problem {Text("Проверьте ссылку выбранного сервиса и ключ из 64 шестнадцатеричных символов.").foregroundStyle(.orange)}
            } header:{Text("Комната olcRTC")} footer:{
                Text("Нужна ваша комната с работающим сервером olcRTC и ключ от этого сервера. Сервис видит ваш IP и участие в комнате. Сама ссылка на встречу не даёт выхода в интернет.")
            }.autocorrectionDisabled().textInputAutocapitalization(.never)
            Section {
                Button("Сохранить профиль") {
                    do {
                        let profile = try service.profile(room:room,key:key)
                        room = ""
                        key = ""
                        onAdd(profile)
                    } catch {problem = true}
                }.disabled(room.isEmpty || key.isEmpty)
            } footer:{
                Text("Готовую ссылку olcrtc:// можно добавить через «Подписки» или отсканировать как QR-код. Подключение запускается с экрана VPN.")
            }
        }.navigationTitle("olcRTC").navigationBarTitleDisplayMode(.inline)
    }
}
