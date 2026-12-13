import SwiftUI
import NovaCore
import PhotosUI

struct TicketComposer:View {
    @EnvironmentObject private var shop:Shop
    let ticketID:Int?
    let finished:(Int?) async -> Void
    private enum Field {case topic,text}
    @FocusState private var focus:Field?
    @State private var title = ""
    @State private var text = ""
    @State private var selection:[PhotosPickerItem] = []
    @State private var files:[SupportFile] = []
    @State private var receipts:[UUID:Cabinet.TicketUpload] = [:]
    @State private var preparing = false
    @State private var sending = false
    @State private var sendingLabel = ""
    @State private var note:String?
    @State private var action:Task<Void,Never>?

    private var draft:Cabinet.TicketDraft? {
        Cabinet.TicketDraft(title:ticketID == nil ? title:nil,message:text,count:files.count)
    }
    private var ready:Bool {
        !preparing && !sending && !shop.changing && shop.authorized && !shop.locked && draft != nil && selection.isEmpty
    }
    private var topicLength:Int {title.trimmingCharacters(in:.whitespacesAndNewlines).unicodeScalars.count}

    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Group {
                if ticketID == nil {
                    VStack(alignment:.leading,spacing:4) {
                        Text("Тема").font(.subheadline.bold())
                        TextField("",text:$title,prompt:Text("Кратко опишите вопрос").foregroundColor(Color.novaMuted))
                            .accessibilityLabel("Тема").focused($focus,equals:.topic)
                            .submitLabel(.next).onSubmit {focus = .text}
                        if !title.isEmpty && !(3...255).contains(topicLength) {
                            Text("От 3 до 255 символов").font(.caption).foregroundStyle(.orange)
                        }
                    }.ticketField()
                }
                VStack(alignment:.leading,spacing:6) {
                    Text(ticketID == nil ? "Сообщение":"Ваш ответ").font(.subheadline.bold())
                    TextField("",text:$text,prompt:Text(ticketID == nil ? "Расскажите, что произошло":"Напишите ответ")
                        .foregroundColor(Color.novaMuted),axis:.vertical)
                        .accessibilityLabel("Сообщение").focused($focus,equals:.text)
                        .lineLimit(ticketID == nil ? 5...12 : 2...12)
                        .frame(maxWidth:.infinity,minHeight:ticketID == nil ? 104:52,alignment:.topLeading)
                    if text.unicodeScalars.count > 4000 {
                        Text("Не более 4000 символов").font(.caption).foregroundStyle(.orange)
                    }
                }.ticketField()
                if files.count < Cabinet.TicketDraft.maxFiles {picker}
                ForEach(Array(files.enumerated()),id:\.element.id) { index,file in
                    attachment(file,number:index+1)
                }
            }
            .font(.subheadline)
            .disabled(preparing || sending)
            Label("Не отправляйте пароли, коды и ссылки на подписки.",systemImage:"lock")
                .font(.footnote).foregroundStyle(Color.novaMuted).fixedSize(horizontal:false,vertical:true)
                .padding(.horizontal,6)
            if let note {
                Label(note,systemImage:"exclamationmark.circle").font(.subheadline)
                    .foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            }
            Button {
                guard ready,let draft else {return}
                focus = nil
                sending = true
                action = Task {await send(draft)}
            } label:{
                HStack(spacing:10) {
                    if sending {ProgressView().tint(.white);Text(sendingLabel)}
                    else {Label("Отправить",systemImage:"paperplane")}
                }
                .font(.headline).frame(maxWidth:.infinity,minHeight:46)
                .foregroundStyle(ready ? Color.profileNight : Color.novaMuted)
                .background(ready ? Color.profileAccent : Color(red:0.14,green:0.18,blue:0.30),
                            in:RoundedRectangle(cornerRadius:12,style:.continuous))
            }.disabled(!ready).buttonStyle(.plain).padding(.top,5)
        }
        .toolbar {
            ToolbarItemGroup(placement:.keyboard) {
                Spacer()
                Button("Готово") {focus = nil}
            }
        }
        .task(id:selection) {await prepare(selection)}
        .onDisappear {action?.cancel()}
    }

    private var picker:some View {
        PhotosPicker(selection:$selection,maxSelectionCount:Cabinet.TicketDraft.maxFiles-files.count,
                     selectionBehavior:.ordered,matching:.any(of:[.images,.videos]),preferredItemEncoding:.compatible) {
            HStack(spacing:14) {
                Image(systemName:"photo.on.rectangle.angled").font(.title).foregroundStyle(Color.profileAccent)
                VStack(alignment:.leading,spacing:2) {
                    Text(preparing ? "Подготовка файлов…":"Прикрепить из медиатеки").font(.body)
                    Text("Фото и видео до 10 МБ").font(.footnote).foregroundStyle(Color.novaMuted)
                }
                Spacer(minLength:0)
                if preparing {ProgressView()} else {Image(systemName:"plus").font(.title3).foregroundStyle(Color.profileAccent)}
            }.ticketField().contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func attachment(_ file:SupportFile,number:Int) -> some View {
        HStack(spacing:10) {
            if file.format == .jpg,let image = UIImage(contentsOfFile:file.url.path) {
                Image(uiImage:image).resizable().scaledToFill().frame(width:44,height:44)
                    .clipShape(RoundedRectangle(cornerRadius:8))
            } else {
                Image(systemName:"video").foregroundStyle(Color.profileAccent).frame(width:44,height:44)
            }
            Text((file.format == .jpg ? "Фото ":"Видео ") + String(number))
            Text(ByteCountFormatter.string(fromByteCount:Int64(file.size),countStyle:.file))
                .font(.caption).foregroundStyle(Color.novaMuted)
            Spacer()
            Button {
                files.removeAll {$0.id == file.id}
                receipts[file.id] = nil
            } label:{
                Image(systemName:"xmark.circle.fill").frame(width:44,height:44)
            }.accessibilityLabel("Убрать вложение \(number)")
        }
    }

    private func prepare(_ items:[PhotosPickerItem]) async {
        guard !items.isEmpty,!sending else {return}
        preparing = true
        focus = nil
        note = nil
        defer {preparing = false;selection = []}
        for item in items {
            guard files.count < Cabinet.TicketDraft.maxFiles,!Task.isCancelled else {return}
            do {
                guard let file = try await item.loadTransferable(type:SupportFile.self) else {
                    throw ShopFailure.notice("Выберите другое фото или видео.")
                }
                guard !Task.isCancelled,!shop.locked else {return}
                files.append(file)
            } catch let error as ShopFailure {note = Shop.message(error)}
            catch {note = "Не удалось добавить файл. Выберите фото или видео до 10 МБ."}
        }
    }

    private func send(_ draft:Cabinet.TicketDraft) async {
        defer {sending = false;action = nil}
        sendingLabel = "Отправляем…"
        note = nil
        var created:Int?
        do {
            try await shop.runChange(uncertain:"Ответ сервера не получен. Перед повтором обновите список обращений и проверьте переписку.") {
                // A failed final POST should not upload the same files again on retry.
                for (i,file) in files.enumerated() where receipts[file.id] == nil {
                    try Task.checkCancellation()
                    sendingLabel = "Вложение \(i+1) из \(files.count)"
                    let body = try await file.multipart()
                    try Task.checkCancellation()
                    let receipt = try await shop.call("media/upload",Cabinet.TicketUpload.self,verb:"POST",upload:body)
                    guard receipt.mediaType == file.format.kind else {throw ShopFailure.invalid}
                    receipts[file.id] = receipt
                }
                try Task.checkCancellation()
                guard let data = draft.payload(files.compactMap({receipts[$0.id]})) else {throw ShopFailure.invalid}
                sendingLabel = "Отправляем…"
                if let ticketID {
                    _ = try await shop.call("tickets/\(ticketID)/messages",Cabinet.Reply.self,verb:"POST",data:data)
                } else {
                    let result = try await shop.call("tickets",Cabinet.Ticket.self,verb:"POST",data:data)
                    created = result.id
                }
            }
            title = ""
            text = ""
            files = []
            receipts = [:]
            if !Task.isCancelled {await finished(created)}
        } catch ShopFailure.server(409) {
            note = "У вас уже есть открытое обращение. Вернитесь в поддержку и продолжите переписку в нём."
        } catch ShopFailure.server(413) {
            note = "Вложение слишком большое. Уберите его или выберите файл меньшего размера."
        } catch ShopFailure.server(400) {
            note = "Отправка отклонена. Проверьте вложения и обновите статус обращения."
        } catch {if !Task.isCancelled {note = Shop.message(error)}}
    }
}

private extension View {
    func ticketField() -> some View {
        padding(.horizontal,17).padding(.vertical,10)
            .frame(maxWidth:.infinity,minHeight:58,alignment:.leading)
            .background(GlassPanel(radius:13,emphasized:true))
            .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(Color.novaIce.opacity(0.35),lineWidth:0.6))
    }
}
