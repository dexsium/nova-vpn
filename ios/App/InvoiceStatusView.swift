import SwiftUI
import NovaCore

// Keep the invoice only for the current signed-in session. An external
// banking app can cause Face ID to unmount the entire profile stack.
@MainActor final class TopUpSession: ObservableObject {
    typealias Status = Cabinet.PaymentReference.State
    let owner: Int
    let method: Cabinet.PaymentMethod
    let payment: Cabinet.Payment
    let amount: Int
    private let reference: Cabinet.PaymentReference?
    private var localID: Int?
    @Published private(set) var status: Status = .pending
    @Published private(set) var checking = false
    @Published private(set) var balance: Int?
    @Published var note: String?
    @Published var opened = false
    var canTrack: Bool { reference != nil }

    init(owner: Int, method: Cabinet.PaymentMethod, payment: Cabinet.Payment, requested: Int) {
        self.owner = owner
        self.method = method
        self.payment = payment
        amount = payment.amountKopeks ?? requested
        let ref = Cabinet.PaymentReference(payment: payment, owner: owner, method: method.id, requested: requested)
        reference = ref
        localID = ref?.directID
    }

    private func lookup(_ ref: Cabinet.PaymentReference, shop: Shop) async throws -> Status {
        if localID == nil {
            // Platega can return an external transaction ID. Pin the local
            // ID while the invoice is still pending, before going to the bank.
            let page = try await shop.call("balance/pending-payments?per_page=50", Cabinet.PendingPayments.self)
            try Task.checkCancellation()
            if let row = page.items.first(where: ref.matches) {
                localID = row.id
                return ref.state(row, expectedID: row.id) ?? .pending
            }
        }
        let id: Int
        if let localID { id = localID }
        else {
            // A completed invoice may have left the pending list. Latest
            // supplies only a candidate ID, never proof of payment.
            let candidate = try await shop.call(ref.latestPath, Cabinet.PaymentRecord.self)
            try Task.checkCancellation()
            guard candidate.id > 0, candidate.method == ref.method,
                  candidate.amountKopeks == ref.kopeks else { throw ShopFailure.invalid }
            id = candidate.id
        }
        let row = try await shop.call(ref.path(id), Cabinet.PaymentRecord.self)
        try Task.checkCancellation()
        guard let value = ref.state(row, expectedID: id) else { throw ShopFailure.invalid }
        localID = id
        return value
    }

    private var run = UUID()
    func check(_ shop: Shop) async {
        guard status == .pending || (status == .paid && balance == nil) else { return }
        let token = UUID()
        run = token
        checking = true
        note = nil
        defer { if token == run { checking = false } }
        func valid() -> Bool {
            token == run && !Task.isCancelled && shop.checkout === self &&
            shop.authorized && !shop.locked && shop.profile?.id == owner
        }
        guard valid() else { return }
        if let reference, status == .pending {
            // Read only. Retrying a POST here could create a second bill.
            for delay in [0, 2, 3, 5, 7, 10, 15, 20] {
                if delay > 0 {
                    do { try await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000) }
                    catch { return }
                }
                guard valid() else { return }
                do {
                    let result = try await lookup(reference, shop: shop)
                    guard valid() else { return }
                    note = nil
                    status = result
                    if status != .pending { break }
                } catch {
                    guard valid() else { return }
                    if case ShopFailure.server(let code) = error, [401,403,429].contains(code) {
                        note = Shop.message(error)
                        return
                    }
                    note = "Пока нет подтверждения от магазина. Повторяем проверку…"
                }
            }
            guard valid() else { return }
            if status == .pending {
                note = "Оплата пока не подтверждена. Проверьте статус позже, не оплачивая повторно."
                return
            }
        }
        guard valid(), status == .paid || reference == nil else { return }
        if reference == nil { balance = nil }
        do {
            let value = try await shop.refreshBalance(for: self)
            if valid() { balance = value }
        } catch {
            if valid() { note = "Не удалось обновить баланс. Попробуйте ещё раз." }
        }
    }
}

struct InvoiceStatusView: View {
    @ObservedObject var bill: TopUpSession
    @EnvironmentObject private var shop: Shop
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @Binding var routes: [ProfileRoute]
    let selected: Bool
    @State private var retry = UUID()
    @State private var linkError = false

    private var active: Bool {
        selected && phase == .active && !shop.locked && shop.profile?.id == bill.owner
    }

    var body: some View {
        VStack(spacing: 17) {
            switch bill.status {
            case .pending: pending
            case .paid: result("Оплачено", paid: true)
            case .cancelled: result("Оплата отменена")
            case .expired: result("Срок счёта истёк")
            case .failed: result("Оплата не прошла")
            case .refunded: result("Платёж возвращён")
            case .test: result("Тестовый счёт")
            }
            if let note = bill.note { StoreNotice(text: note) }
            if bill.status == .pending || (bill.status == .paid && bill.balance == nil) {
                Button { retry = UUID() } label: {
                    Label(bill.canTrack && bill.status == .pending ? "Проверить оплату" : "Обновить баланс",
                          systemImage: "arrow.clockwise").frame(minHeight: 44)
                }.disabled(bill.checking)
            }
            if bill.status != .pending || !bill.canTrack {
                Button { routes.removeAll() } label: {
                    Text("Вернуться в профиль").paymentAction(enabled: true)
                }
            }
            Button("История операций") { routes = [.history] }.frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.profileAccent)
        .task(id: active ? retry : nil) {
            guard active else { return }
            await bill.check(shop)
        }
    }

    @ViewBuilder private var pending: some View {
        HStack {
            PaymentArtwork(method: bill.method)
            VStack(alignment: .leading, spacing: 5) {
                Text(bill.opened && bill.canTrack ? "Ожидаем подтверждения" : "Счёт создан").font(.headline)
                Text(shopMoney(bill.amount)).font(.title.bold()).monospacedDigit()
            }
            Spacer()
        }.padding(20).paymentPanel(bright: true).foregroundStyle(.white)
        if let url = bill.payment.link {
            if !bill.opened || !bill.canTrack || !bill.checking {
                Button {
                    linkError = false
                    bill.opened = true
                    openURL(url) { opened in
                        if !opened {
                            bill.opened = false
                            linkError = true
                        }
                    }
                } label: {
                    if bill.opened {
                        Text("Открыть этот счёт повторно").frame(minHeight: 44)
                    } else {
                        Text("Перейти к оплате").paymentAction(enabled: true)
                    }
                }
            }
            if linkError { StoreNotice(text: "Не удалось открыть ссылку. Попробуйте ещё раз.") }
        } else if let value = bill.payment.qrPayload, !value.isEmpty {
            Text(verbatim: value).textSelection(.enabled).privacySensitive().paymentField()
        } else { StoreNotice(text: "Ссылка для оплаты недоступна. Проверьте историю операций.") }
        if bill.checking {
            HStack {
                ProgressView()
                Text(bill.canTrack ? "Проверяем оплату…" : "Обновляем баланс…")
            }.font(.subheadline).foregroundStyle(Color.novaMuted)
        }
        if !bill.canTrack {
            StoreNotice(text: "Магазин не передал номер для проверки счёта. Зачисление можно проверить в истории операций.")
            balance
        }
    }

    private func result(_ title: String, paid: Bool = false) -> some View {
        VStack(spacing: 14) {
            Image(systemName: paid ? "checkmark.circle.fill" : "info.circle.fill")
                .font(.system(size: 50)).foregroundStyle(paid ? Color.novaMint : Color.profileAccent)
            Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
            Text(shopMoney(bill.amount)).font(.largeTitle.bold()).monospacedDigit()
                .minimumScaleFactor(0.65).lineLimit(1)
            Text(bill.method.displayTitle).font(.subheadline).foregroundStyle(Color.novaMuted)
            if paid {
                if bill.checking && bill.balance == nil { ProgressView("Обновляем баланс…") }
                balance
            }
        }
        .foregroundStyle(.white).padding(20).frame(maxWidth: .infinity)
        .background(PlanGlass(highlight: true, radius: 22))
    }

    @ViewBuilder private var balance: some View {
        if let balance = bill.balance {
            LabeledContent("Баланс", value: shopMoney(balance)).font(.headline)
                .foregroundStyle(.white).privacySensitive().paymentField()
        }
    }
}
