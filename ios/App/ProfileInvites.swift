import SwiftUI
import NovaCore

struct StoreInvite:View {
    @EnvironmentObject private var shop:Shop
    @State private var summary:Cabinet.Referral?
    @State private var terms:Cabinet.ReferralTerms?
    @State private var roster = Cabinet.ReferralList()
    @State private var loading = false
    @State private var loadingPage = false
    @State private var listError:String?
    @State private var summaryError:String?
    @State private var termsError:String?

    var body:some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:16) {
                Text("Пригласить друзей").font(.title.bold()).accessibilityAddTraits(.isHeader)
                if let summary {
                    ReferralEarnings(summary:summary,terms:terms)
                    if terms?.isEnabled != false {invitation(summary)}
                }
                if let summaryError {retry(summaryError)}
                if let terms {ProgramTerms(terms:terms,summary:summary)}
                if let termsError {retry(termsError)}
                if loading {ProgressView("Обновляем данные…").frame(maxWidth:.infinity)}
                HStack {
                    Text("Приглашённые").font(.headline)
                    Spacer()
                    if let count = roster.total ?? summary?.totalReferrals {
                        Text(String(count)).font(.headline.monospacedDigit()).foregroundStyle(Color.profileAccent)
                    }
                }.accessibilityElement(children:.combine).padding(.top,3)
                if roster.page > 0 && roster.items.isEmpty {
                    StoreNotice(text:"По вашей ссылке пока никто не зарегистрировался.")
                }
                ForEach(roster.items) {person in
                    InviteeRow(person:person)
                }
                if loadingPage {
                    ProgressView().frame(maxWidth:.infinity)
                } else if let listError {
                    StoreNotice(text:listError)
                    Button("Повторить загрузку списка") {
                        Task {await fetchPage(roster.page+1)}
                    }.foregroundStyle(Color.profileAccent).disabled(loading)
                } else if roster.hasMore {
                    Button {Task {await fetchPage(roster.page+1)}} label:{
                        Label("Показать ещё",systemImage:"chevron.down")
                            .frame(maxWidth:.infinity,minHeight:44).background(GlassPanel())
                    }.foregroundStyle(Color.profileAccent).disabled(loading)
                }
            }.padding(.horizontal,18).padding(.top,5).padding(.bottom,20)
                .frame(maxWidth:510,alignment:.leading).frame(maxWidth:.infinity)
        }
        .rewardPage()
        .task {if summary == nil || roster.page == 0 {await refresh()}}
        .refreshable {await refresh()}
    }

    private func retry(_ message:String) -> some View {
        VStack(alignment:.leading) {
            StoreNotice(text:message)
            Button("Повторить") {Task {await refresh()}}
                .foregroundStyle(Color.profileAccent).frame(minHeight:40).disabled(loading || loadingPage)
        }
    }

    @ViewBuilder private func invitation(_ info:Cabinet.Referral) -> some View {
        if let url = Cabinet.secureURL(info.botReferralLink) ?? Cabinet.secureURL(info.referralLink) {
            ShareLink(item:url) {
                Label("Поделиться приглашением",systemImage:"square.and.arrow.up")
                    .font(.subheadline.bold()).foregroundStyle(Color.profileNight)
                    .frame(maxWidth:.infinity,minHeight:46)
                    .background(Color.profileAccent,in:RoundedRectangle(cornerRadius:13))
            }
        }
        if let code = info.referralCode,!code.isEmpty {
            LabeledContent("Код приглашения") {Text(verbatim:code).textSelection(.enabled).privacySensitive()}
                .font(.subheadline)
        }
    }

    @MainActor private func refresh() async {
        guard !loading,!loadingPage,shop.authorized,!shop.locked else {return}
        loading = true
        defer {loading = false}
        summaryError = nil
        termsError = nil
        do {
            summary = try await shop.call("referral",Cabinet.Referral.self)
        } catch {if !Task.isCancelled {summaryError = "Сводка недоступна. " + Shop.message(error)}}
        guard !Task.isCancelled,shop.authorized,!shop.locked else {return}
        do {
            terms = try await shop.call("referral/terms",Cabinet.ReferralTerms.self)
        } catch {
            if !Task.isCancelled {
                terms = nil
                termsError = "Не удалось получить условия программы. " + Shop.message(error)
            }
        }
        guard !Task.isCancelled,shop.authorized,!shop.locked else {return}
        await fetchPage(1)
    }

    @MainActor private func fetchPage(_ page:Int) async {
        guard !loadingPage else {return}
        loadingPage = true
        listError = nil
        defer {loadingPage = false}
        do {
            let response = try await shop.call("referral/list?page=\(page)&per_page=20",Cabinet.ReferralPage.self)
            try Task.checkCancellation()
            guard response.page == page else {throw ShopFailure.invalid}
            roster.receive(response)
        } catch {
            if !Task.isCancelled {listError = "Не удалось получить список приглашённых. " + Shop.message(error)}
        }
    }
}

private struct ReferralEarnings:View {
    let summary:Cabinet.Referral
    let terms:Cabinet.ReferralTerms?

    private var commission:String {
        guard let terms else {return summary.commissionPercent.map {"\($0)%"} ?? "—"}
        if terms.isEnabled == false {return "Отключена"}
        if let rate = terms.rate(summary:summary) {return "\(rate)%"}
        return terms.usesLevels ? "По уровням" : "—"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Text("Общий заработок").font(.subheadline).foregroundStyle(.white.opacity(0.82))
            Text(summary.totalEarningsKopeks.map(shopMoney) ?? "—")
                .font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.55).monospacedDigit()
            if let days = summary.totalEarningsDays,days > 0 {
                Text("Начислено дней · \(days)").foregroundStyle(Color.novaMint)
            }
            Divider()
            LabeledContent("Комиссия",value:commission)
            if let total = summary.totalReferrals {LabeledContent("Приглашено",value:String(total))}
            if let active = summary.activeReferrals {LabeledContent("С активной подпиской",value:String(active))}
        }.font(.subheadline.weight(.medium)).padding(18)
            .background(ProfileWaves()).clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(Color.profileAccent.opacity(0.4),lineWidth:0.6))
            .privacySensitive()
    }
}

private struct ProgramTerms:View {
    let terms:Cabinet.ReferralTerms
    let summary:Cabinet.Referral?
    var body:some View {
        DisclosureGroup {
            VStack(alignment:.leading,spacing:12) {
                if terms.isEnabled == false {
                    Text("Программа сейчас отключена.")
                } else if terms.usesLevels {
                    if let level = terms.tierCurrentLevel {LabeledContent("Ваш уровень",value:String(level))}
                    if let next = terms.tierNextLevel,let remaining = terms.tierNextRemaining {
                        Text("До уровня \(next) осталось приглашений · \(remaining)")
                    }
                    if let rate = terms.personalPercent {LabeledContent("Ваша ставка",value:"\(rate)%")}
                    if let lines = terms.levelDescriptions,!lines.isEmpty {
                        ForEach(lines.indices,id:\.self) {i in Text(verbatim:lines[i])}
                    } else {Text("Вознаграждение зависит от уровня. Магазин не передал описание уровней.")}
                    if let bonus = terms.refereeBonusDescription,!bonus.isEmpty {Text(verbatim:bonus)}
                } else {
                    if let rate = terms.rate(summary:summary) {LabeledContent("Комиссия",value:"\(rate)%")}
                    if let rate = terms.firstPaymentCommissionPercent {LabeledContent("Первый платёж",value:"\(rate)%")}
                    if let min = terms.minimumTopupKopeks {LabeledContent("Минимум пополнения",value:shopMoney(min))}
                    if let bonus = terms.firstTopupBonusKopeks,bonus > 0 {LabeledContent("Бонус другу за первое пополнение",value:shopMoney(bonus))}
                    if let bonus = terms.inviterBonusKopeks,bonus > 0 {LabeledContent("Бонус за приглашение",value:shopMoney(bonus))}
                    if let limit = terms.maxCommissionPayments {
                        LabeledContent("Платежей с комиссией на друга",value:limit == 0 ? "Без лимита":String(limit))
                    }
                    let tiers = terms.recurringTiers
                    if !tiers.isEmpty {
                        Text("Повторные платежи").font(.subheadline.bold())
                        ForEach(tiers.indices,id:\.self) {i in
                            LabeledContent("Платящих друзей от \(tiers[i].minimum)",value:"\(tiers[i].percent)%")
                        }
                    }
                }
            }.font(.subheadline).frame(maxWidth:.infinity,alignment:.leading).padding(.top,13)
        } label:{
            Label("Условия программы",systemImage:"doc.text").font(.headline)
        }.padding(15).background(GlassPanel(radius:14))
    }
}

private struct InviteeRow:View {
    let person:Cabinet.Invitee
    private var tint:Color {
        guard let paid = person.hasPaid else {return .novaMuted}
        return paid ? .novaMint : .orange
    }
    private var identity:some View {
        VStack(alignment:.leading,spacing:4) {
            Text(verbatim:person.displayName).font(.subheadline.bold()).fixedSize(horizontal:false,vertical:true)
            if let handle = person.handle,handle != person.displayName {
                Text(verbatim:handle).font(.caption).foregroundStyle(Color.novaMuted)
            }
            if let raw = person.createdAt {Text(shopDate(raw)).font(.caption).foregroundStyle(Color.novaMuted)}
        }
    }
    private var status:some View {
        HStack(spacing:5) {
            Circle().frame(width:6,height:6)
            Text(person.paymentStatus).font(.caption.weight(.medium))
        }.foregroundStyle(tint).padding(.horizontal,9).padding(.vertical,6)
            .background(tint.opacity(0.11),in:Capsule())
    }
    var body:some View {
        VStack(spacing:12) {
            ViewThatFits(in:.horizontal) {
                HStack(spacing:8) {identity;Spacer(minLength:4);status.fixedSize()}
                VStack(alignment:.leading,spacing:7) {identity;status}.frame(maxWidth:.infinity,alignment:.leading)
            }
            Divider()
        }.accessibilityElement(children:.combine).privacySensitive()
    }
}
