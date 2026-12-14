import SwiftUI
import NovaCore

struct StoreTopUp:View {
    @EnvironmentObject private var shop:Shop
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var version = UUID()

    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                NovaPageHeading("Пополнить баланс").padding(.bottom,16)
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
                        NavigationLink(value:ProfileRoute.invoice(method)) {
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
        .novaPageNavigation("Пополнить баланс")
        .toolbar(.visible,for:.navigationBar)
        .toolbarBackground(.automatic,for:.navigationBar)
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

struct InvoiceForm:View {
    let method:Cabinet.PaymentMethod
    @EnvironmentObject private var shop:Shop
    @Binding var routes:[ProfileRoute]
    let selected:Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var amount = ""
    @State private var email = ""
    @State private var option:String
    @State private var pending:Cabinet.TopUpRequest?
    @State private var submitting = false
    @State private var info:String?
    @FocusState private var focus:Field?
    private enum Field:Hashable {case amount,email}

    init(method:Cabinet.PaymentMethod,routes:Binding<[ProfileRoute]>,selected:Bool) {
        self.method = method
        self._routes = routes
        self.selected = selected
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
                    .fixedSize(horizontal:false,vertical:true)
                if let bill = shop.checkout, bill.owner == shop.profile?.id, bill.method == method {
                    InvoiceStatusView(bill:bill,routes:$routes,selected:selected)
                } else {
                    amountPanel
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
        .toolbarBackground(.automatic,for:.navigationBar)
        .toolbar {
            ToolbarItemGroup(placement:.keyboard) {
                Spacer()
                Button("Готово") {focus = nil}
            }
        }
        .navigationBarBackButtonHidden(submitting)
        .fullScreenCover(item:$pending) { invoice in
            InvoiceConfirmation(invoice:invoice,method:method,cancel:{pending = nil}) {
                guard pending?.id == invoice.id, !submitting, !shop.changing, phase == .active else {return}
                pending = nil
                Task {await submit(invoice)}
            }
        }
        .onChange(of:phase) {if $0 == .background {pending = nil}}
    }

    private var amountPanel:some View {
        HStack(alignment:method.usesStars ? .center:.top,spacing:10) {
            VStack(alignment:.leading,spacing:6) {
                Text("Сумма в рублях").font(.subheadline)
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
        let ready = request != nil && !submitting && !shop.changing && !shop.locked && shop.profile != nil && shop.checkout == nil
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

    @MainActor private func submit(_ invoice:Cabinet.TopUpRequest) async {
        guard !submitting,!shop.changing,!shop.locked,shop.checkout == nil,
              let owner = shop.profile?.id else {return}
        submitting = true
        defer {submitting = false}
        info = nil
        do {
            try await shop.runChange {
                let payment = try await shop.call(invoice.path,Cabinet.Payment.self,verb:"POST",data:invoice.body)
                guard shop.profile?.id == owner, !shop.locked else {return}
                shop.checkout = TopUpSession(owner:owner,method:method,payment:payment,requested:invoice.kopeks)
            }
        } catch {info = Shop.message(error)}
    }
}

extension View {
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

private struct InvoiceConfirmation: View {
    let invoice: Cabinet.TopUpRequest
    let method: Cabinet.PaymentMethod
    let cancel, confirm: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    private var methodName: String {
        let raw = invoice.optionName ?? method.displayTitle
        let clean = raw.drop(while: { !$0.isLetter && !$0.isNumber })
        return clean.isEmpty ? method.displayTitle : String(clean)
    }

    var body: some View {
        if #available(iOS 16.4, *) {
            dialog.presentationBackground(.clear)
        } else {
            dialog.background(Color.profileNight.ignoresSafeArea())
        }
    }

    private var dialog: some View {
        ZStack {
            Color.black.opacity(0.65).ignoresSafeArea().onTapGesture(perform: cancel)
            ViewThatFits(in: .vertical) {
                panel.fixedSize(horizontal: false, vertical: true)
                ScrollView(showsIndicators: false) { panel }
            }.padding(.horizontal, 35).frame(maxWidth: 490)
        }
        .foregroundStyle(.white).buttonStyle(.plain)
        .interactiveDismissDisabled()
        .accessibilityAction(.escape, cancel)
    }

    private var layout: AnyLayout {
        size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 7))
    }

    private func row(_ label: String, _ value: String) -> some View {
        layout {
            Text(label).font(.subheadline).foregroundStyle(Color.novaMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: value).font(.headline).monospacedDigit()
                .multilineTextAlignment(.trailing).minimumScaleFactor(0.8).layoutPriority(1)
        }
        .padding(.horizontal, 13).padding(.vertical, 7).frame(minHeight: 36)
        .accessibilityElement(children: .combine)
    }

    private var panel: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                PaymentArtwork(method: method, compact: true).scaleEffect(1.18).frame(width: 35)
                Text("Создать счёт?").font(.title2.bold()).minimumScaleFactor(0.84)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }.padding(.horizontal, 10)
            VStack(spacing: 0) {
                row("Сумма", shopMoney(invoice.kopeks))
                Rectangle().fill(Color.profileAccent.opacity(0.26)).frame(height: 0.6)
                row("Способ оплаты", methodName)
            }
            .background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.profileAccent.opacity(0.33), lineWidth: 0.7))
            .padding(.horizontal, 4)
            layout {
                Button(action: cancel) {
                    Text("Отмена").foregroundStyle(Color.novaMuted).frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle()).overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.profileAccent, lineWidth: 0.85))
                }
                Button(action: confirm) {
                    Text("Создать счёт").frame(maxWidth: .infinity, minHeight: 44)
                        .background(LinearGradient(colors: [Color.novaViolet, Color(red: 0.30, green: 0.38, blue: 0.94)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 13))
                        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.white.opacity(0.55), lineWidth: 0.7))
                }
            }.font(.headline).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 14).padding(.vertical, 19)
        .background(PlanGlass(highlight: true, radius: 23))
        .overlay(RoundedRectangle(cornerRadius: 23).strokeBorder(Color.profileAccent, lineWidth: 0.9))
        .shadow(color: .black.opacity(0.38), radius: 20, y: 10)
    }
}
