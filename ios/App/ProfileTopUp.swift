import SwiftUI
import NovaCore

struct StoreTopUp:View {
    @EnvironmentObject private var shop:Shop
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var version = UUID()

    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                balance
                Text("Способ оплаты").font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.novaMuted).padding(.top,23).padding(.bottom,9)
                    .padding(.leading,9).accessibilityAddTraits(.isHeader)
                StorePage("balance/payment-methods",[Cabinet.PaymentMethod].self) { methods in
                    let available = methods.filter(\.canTopUp)
                    if available.isEmpty {
                        StoreNotice(text:"Сейчас нет доступных способов оплаты.")
                    }
                    ForEach(available) { method in
                        NavigationLink {InvoiceForm(method:method)} label:{
                            HStack(spacing:13) {
                                PaymentArtwork(method:method,compact:true)
                                    .frame(width:39,height:39)
                                    .background(LinearGradient(colors:[Color(red:0.16,green:0.20,blue:0.31),.profileSurface],
                                                               startPoint:.topLeading,endPoint:.bottomTrailing),
                                                in:RoundedRectangle(cornerRadius:10,style:.continuous))
                                VStack(alignment:.leading,spacing:4) {
                                    Text(method.displayTitle).font(.subheadline.bold())
                                    Text("От "+shopMoney(method.minimumRubles*100)).font(.footnote)
                                        .foregroundStyle(Color.novaMuted)
                                }
                                Spacer(minLength:0)
                                Image(systemName:"chevron.right").font(.subheadline.weight(.medium))
                                    .foregroundStyle(Color.novaMuted.opacity(0.75))
                            }.frame(minHeight:58).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Rectangle().fill(.white.opacity(0.24)).frame(height:0.5)
                    }
                }.id(version).padding(.horizontal,9)
            }
            .padding(.horizontal,12).padding(.top,8).padding(.bottom,18)
            .frame(maxWidth:510,alignment:.leading).frame(maxWidth:.infinity)
        }
        .background(Color.profileNight.ignoresSafeArea()).foregroundStyle(.white).tint(Color.profileAccent)
        .navigationTitle("Пополнить баланс").navigationBarTitleDisplayMode(.large)
        .toolbar(.visible,for:.navigationBar)
        .toolbarBackground(Color.profileNight,for:.navigationBar)
        .toolbarBackground(.visible,for:.navigationBar)
        .refreshable {version = UUID()}
    }

    private var balance:some View {
        HStack(spacing:8) {
            VStack(alignment:.leading,spacing:5) {
                Text("Текущий баланс").font(.subheadline).foregroundStyle(.white.opacity(0.8))
                if let profile = shop.profile {
                    Text(shopMoney(profile.balanceKopeks))
                        .font(.largeTitle.bold()).monospacedDigit().minimumScaleFactor(0.55)
                        .lineLimit(1).privacySensitive()
                } else {
                    Text("—").font(.largeTitle.bold())
                }
            }.layoutPriority(1)
            Spacer(minLength:0)
            if !typeSize.isAccessibilitySize {BalanceWallet()}
        }
        .padding(.horizontal,22).padding(.vertical,15)
        .frame(maxWidth:.infinity,minHeight:110,alignment:.leading)
        .paymentPanel()
    }
}

private struct InvoiceForm:View {
    let method:Cabinet.PaymentMethod
    @EnvironmentObject private var shop:Shop
    @EnvironmentObject private var m:Model
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var amount = ""
    @State private var email = ""
    @State private var option:String
    @State private var pending:Cabinet.TopUpRequest?
    @State private var payment:Cabinet.Payment?
    @State private var submitting = false
    @State private var info:String?
    @FocusState private var focus:Field?
    private enum Field:Hashable {case amount,email}

    init(method:Cabinet.PaymentMethod) {
        self.method = method
        _option = State(initialValue:method.defaultOptionID)
    }

    private var request:Cabinet.TopUpRequest? {
        Cabinet.TopUpRequest(method:method,amount:amount,option:option,email:email)
    }
    private var heading:String {
        method.usesStars ? "Пополнение через\nTelegram Stars" : "Пополнение через " + method.displayTitle
    }
    private var limits:String {
        "От " + shopMoney(method.minimumRubles*100) + " до " + shopMoney(method.maximumRubles*100)
    }

    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:15) {
                Text(heading).font(.title.bold()).accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal:false,vertical:true).padding(.horizontal,7)
                amountPanel
                if let payment {
                    checkout(payment)
                } else {
                    entry
                }
                if let info {
                    Label(info,systemImage:"exclamationmark.circle").font(.footnote)
                        .foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
                }
            }
            .padding(.horizontal,13).padding(.top,5).padding(.bottom,20)
            .frame(maxWidth:510,alignment:.leading).frame(maxWidth:.infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .background {
            ZStack {
                Color.profileNight
                RadialGradient(colors:[Color.blue.opacity(0.1),.clear],center:.topTrailing,startRadius:10,endRadius:410)
            }.ignoresSafeArea()
        }
        .foregroundStyle(.white).tint(Color.profileAccent)
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible,for:.navigationBar)
        .toolbarBackground(.hidden,for:.navigationBar)
        .toolbar {
            ToolbarItemGroup(placement:.keyboard) {
                Spacer()
                Button("Готово") {focus = nil}
            }
        }
        .alert(item:$pending) { invoice in
            let detail = invoice.optionName.flatMap { name in
                name == method.displayTitle ? nil : method.displayTitle+" · "+name
            } ?? method.displayTitle
            return Alert(title:Text("Создать счёт на "+shopMoney(invoice.kopeks)+"?"),
                         message:Text(detail),
                         primaryButton:.default(Text("Создать счёт")) {Task {await submit(invoice)}},
                         secondaryButton:.cancel(Text("Отмена")))
        }
    }

    private var amountPanel:some View {
        HStack(alignment:method.usesStars ? .center:.top,spacing:10) {
            VStack(alignment:.leading,spacing:6) {
                Text("Сумма в рублях").font(.subheadline)
                if payment == nil {
                    HStack(spacing:6) {
                        Text(verbatim:amount.isEmpty ? "0 " : amount+" ")
                            .lineLimit(1).hidden().accessibilityHidden(true)
                            .overlay {
                                TextField("",text:$amount,prompt:Text("0").foregroundColor(.white.opacity(0.45)))
                                    .keyboardType(.numberPad).focused($focus,equals:.amount)
                                    .accessibilityLabel("Сумма в рублях")
                                    .disabled(submitting).tint(.white)
                            }
                        Text("₽").foregroundStyle(.white.opacity(amount.isEmpty ? 0.45:1)).fixedSize()
                        Spacer(minLength:0)
                    }
                    .font(.title.bold()).monospacedDigit().frame(minHeight:39)
                    .contentShape(Rectangle()).onTapGesture {if !submitting {focus = .amount}}
                    Rectangle().fill(Color.profileAccent.opacity(0.75)).frame(maxWidth:197).frame(height:0.65)
                    Text(limits).font(.caption).foregroundStyle(Color.white.opacity(0.78))
                        .fixedSize(horizontal:false,vertical:true)
                } else if let value = request?.kopeks {
                    Text(shopMoney(value)).font(.title.bold()).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                }
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            if !typeSize.isAccessibilitySize {
                PaymentArtwork(method:method).padding(.top,method.usesStars ? 0:2)
            }
        }
        .padding(.leading,21).padding(.trailing,17).padding(.vertical,14)
        .frame(maxWidth:.infinity,minHeight:116)
        .paymentPanel(bright:true)
    }

    @ViewBuilder private var entry:some View {
        if !amount.isEmpty && method.kopeks(for:amount) == nil {
            Text("Введите сумму в целых рублях в указанном диапазоне.")
                .font(.footnote).foregroundStyle(.orange)
        }
        if !method.usesStars {
            if !method.paymentOptions.isEmpty || method.isSBP {
                optionField
            }
            HStack(spacing:14) {
                Image(systemName:"envelope").font(.title3).foregroundStyle(Color.novaMuted)
                VStack(alignment:.leading,spacing:2) {
                    Text("Email для чека").font(.subheadline)
                    TextField("",text:$email,prompt:Text("Необязательно").foregroundColor(Color.novaMuted))
                        .font(.footnote).textContentType(.emailAddress).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
                        .focused($focus,equals:.email).accessibilityLabel("Email для чека, необязательно")
                }
                Spacer(minLength:0)
            }.paymentField()
                .contentShape(Rectangle()).onTapGesture {if !submitting {focus = .email}}
                .disabled(submitting)
            if !method.acceptsReceiptEmail(email) {
                Text("Проверьте адрес электронной почты или оставьте поле пустым.")
                    .font(.footnote).foregroundStyle(.orange)
            }
        }
        let ready = request != nil && !submitting && !shop.changing && !shop.locked
        Button {
            focus = nil
            pending = request
        } label:{
            HStack(spacing:8) {
                if submitting {ProgressView().tint(Color.novaMuted)}
                Text(submitting ? "Создаём счёт…" : "Создать счёт")
            }.paymentAction(enabled:ready)
        }.buttonStyle(.plain).disabled(!ready).padding(.top,3)
    }

    private var optionField:some View {
        HStack(spacing:8) {
            Text("Способ").font(.subheadline)
            Spacer(minLength:6)
            if method.paymentOptions.isEmpty {
                Text(method.displayTitle).font(.subheadline).foregroundStyle(Color.profileAccent)
            } else {
                Menu {
                    Picker("Способ",selection:$option) {
                        if option.isEmpty {Text("Выберите").tag("")}
                        ForEach(method.paymentOptions) {choice in
                            Text(choice.name).tag(choice.id)
                        }
                    }
                } label:{
                    HStack(spacing:6) {
                        Text(method.paymentOptions.first(where:{$0.id == option})?.name ?? "Выберите")
                            .font(.subheadline).multilineTextAlignment(.trailing)
                        Image(systemName:"chevron.down").font(.caption.bold())
                    }.foregroundStyle(Color.profileAccent).frame(minHeight:44)
                }.disabled(submitting).accessibilityLabel("Способ оплаты")
            }
        }.paymentField()
    }

    @ViewBuilder private func checkout(_ payment:Cabinet.Payment) -> some View {
        Label("Счёт создан",systemImage:"checkmark.circle.fill")
            .font(.headline).foregroundStyle(Color.novaMint)
        if let url = payment.link {
            Button {
                info = nil
                shop.paymentOpened()
                openURL(url) {opened in
                    if !opened {info = "Не удалось открыть ссылку. Попробуйте ещё раз."}
                }
            } label:{
                Text("Перейти к оплате").paymentAction(enabled:true)
            }.buttonStyle(.plain)
        } else if let payload = payment.qrPayload,!payload.isEmpty {
            Text("Данные для оплаты").font(.caption).foregroundStyle(Color.novaMuted)
            Text(verbatim:payload).textSelection(.enabled).privacySensitive().paymentField()
        } else {
            StoreNotice(text:"Ссылка для оплаты недоступна. Проверьте историю операций.")
        }
        StoreNotice(text:"После оплаты проверьте зачисление на баланс.")
        HStack {
            if let user = shop.profile {
                Text(shopMoney(user.balanceKopeks)).font(.headline.monospacedDigit()).privacySensitive()
            }
            Spacer()
            Button {
                Task {await shop.reload(m)}
            } label:{
                if shop.loading {ProgressView()}
                else {Label("Обновить баланс",systemImage:"arrow.clockwise").font(.subheadline)}
            }.disabled(shop.loading)
        }.paymentField()
        if let note = shop.note {StoreNotice(text:note)}
    }

    @MainActor private func submit(_ invoice:Cabinet.TopUpRequest) async {
        guard !submitting,!shop.changing,!shop.locked,payment == nil else {return}
        submitting = true
        defer {submitting = false}
        info = nil
        do {
            try await shop.runChange {
                payment = try await shop.call(invoice.path,Cabinet.Payment.self,verb:"POST",data:invoice.body)
            }
        } catch {info = Shop.message(error)}
    }
}

private extension View {
    func paymentPanel(bright:Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius:16,style:.continuous)
        return background {
            ProfileWaves()
                .saturation(bright ? 1.4:1)
                .overlay(Color.blue.opacity(bright ? 0.13:0).blendMode(.screen))
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.profileAccent.opacity(bright ? 0.75:0.45),lineWidth:0.65))
    }

    func paymentField() -> some View {
        let shape = RoundedRectangle(cornerRadius:13,style:.continuous)
        return padding(.horizontal,15).padding(.vertical,4).frame(maxWidth:.infinity,minHeight:50)
            .background(Color.profileSurface.opacity(0.52),in:shape)
            .overlay(shape.strokeBorder(Color.novaMuted.opacity(0.48),lineWidth:0.65))
    }

    func paymentAction(enabled:Bool) -> some View {
        font(.headline).foregroundStyle(enabled ? Color.profileNight : Color.novaMuted.opacity(0.72))
            .frame(maxWidth:.infinity,minHeight:46)
            .background(enabled ? Color.profileAccent : Color(red:0.135,green:0.18,blue:0.30),
                        in:RoundedRectangle(cornerRadius:12,style:.continuous))
            .contentShape(Rectangle())
    }
}
