import SwiftUI
import UIKit
import NovaCore

struct ProfileSubscription:View {
    @EnvironmentObject private var m:Model
    @EnvironmentObject private var shop:Shop
    @Environment(\.dynamicTypeSize) private var size
    let item:Cabinet.Membership
    @Binding var tab:Int
    @State private var showURL = true
    @State private var copied = false

    private var record:Subscription? {
        if let url = shop.link(for:item),let exact = m.library.records.first(where:{$0.source == url}) {return exact}
        guard let user = shop.profile,let id = m.library.shopRecords?[item.libraryKey(userID:user.id)] else {return nil}
        return m.library.records.first {$0.id == id}
    }

    private var status:String {
        if item.isExpired == true {return "Срок истёк"}
        if item.isLimited == true {return "Лимит исчерпан"}
        if item.isDailyPaused == true {return "На паузе"}
        return item.active ? "Активна" : "Неактивна"
    }

    private var traffic:String {
        let usage = SubscriptionTraffic(header:record?.usage,membership:item)
        let used = item.trafficUsedGb ?? usage.usedGB
        let limit = item.trafficLimitGb ?? usage.limitGB
        let ru = Locale(identifier:"ru_RU")
        var parts:[String] = []
        if let used,used.isFinite,used >= 0 {
            parts.append(used.formatted(.number.locale(ru).precision(.fractionLength(2))))
        }
        if let limit,limit.isFinite,limit >= 0 {
            if used == nil && limit == 0 {return "Без лимита"}
            let cap = limit == 0 ? "∞" : limit.formatted(.number.locale(ru).precision(.fractionLength(0...2)))
            parts.append((used == nil ? "До " : "") + cap)
        }
        return parts.isEmpty ? "—" : parts.joined(separator:" / ")+" ГБ"
    }

    private var metrics:some View {
        let days = item.daysLeft.flatMap {$0 >= 0 ? $0.formatted(.number.locale(Locale(identifier:"ru_RU"))) : nil}
        let devices = item.deviceLimit.flatMap {$0 < 0 ? nil : ($0 == 0 ? "Без лимита" : String($0))}
        return VStack(spacing:0) {
            pair(("Действует до",shopDate(item.endDate)),("Осталось дней",days ?? "—"))
            Divider()
            pair(("Устройства",devices ?? "—"),("Трафик",traffic))
        }
    }

    private func metric(_ value:(String,String)) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(value.0).font(.caption).foregroundStyle(Color.novaMuted)
            Text(value.1).font(.subheadline.weight(.medium)).monospacedDigit()
                .minimumScaleFactor(0.82).fixedSize(horizontal:false,vertical:true)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,10)
            .accessibilityElement(children:.combine)
    }

    @ViewBuilder private func pair(_ first:(String,String),_ second:(String,String)) -> some View {
        if size.isAccessibilitySize {
            VStack(spacing:0) {metric(first); metric(second)}
        } else {
            HStack(spacing:0) {
                metric(first).padding(.trailing,10)
                metric(second).padding(.leading,10)
            }.overlay {Rectangle().fill(Color.white.opacity(0.13)).frame(width:0.6)}
        }
    }

    private var planActions:some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing:8)) : AnyLayout(HStackLayout(spacing:6))
        return layout {
            NavigationLink(value:ProfileRoute.plans(item.id)) {
                outline("Тариф и продление","calendar")
            }
            NavigationLink(value:ProfileRoute.devices(item.id)) {
                outline("Мои устройства","iphone.and.arrow.forward")
            }
        }
    }

    private func outline(_ title:String,_ symbol:String) -> some View {
        HStack(spacing:6) {
            Image(systemName:symbol).font(.body).foregroundStyle(Color.profileAccent)
            Text(title).font(.caption.weight(.medium)).minimumScaleFactor(0.84).multilineTextAlignment(.center)
        }.padding(.horizontal,4).frame(maxWidth:.infinity,minHeight:44)
            .overlay(RoundedRectangle(cornerRadius:11,style:.continuous).strokeBorder(Color.novaMuted.opacity(0.52),lineWidth:0.8))
            .contentShape(Rectangle())
    }

    private func linkView(_ url:URL) -> some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:0) {
                Text("Ссылка подписки").font(.footnote.weight(.medium)).foregroundStyle(Color.novaMuted)
                Spacer(minLength:0)
                Button {showURL.toggle()} label:{
                    Image(systemName:showURL ? "eye.slash":"eye").frame(width:44,height:44)
                }.accessibilityLabel(showURL ? "Скрыть ссылку" : "Показать ссылку")
                Button {
                    UIPasteboard.general.setItems([["public.utf8-plain-text":url.absoluteString]],
                        options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(120)])
                    copied = true
                } label:{
                    Image(systemName:copied ? "checkmark":"doc.on.doc").frame(width:44,height:44)
                }.accessibilityLabel(copied ? "Ссылка скопирована" : "Скопировать ссылку")
            }.foregroundStyle(Color.profileAccent)
            if showURL {
                Text(verbatim:url.absoluteString)
                    .font(.footnote.monospaced()).fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:.infinity,alignment:.leading).privacySensitive()
                    .padding(11).background(Color.profileNight.opacity(0.75),in:RoundedRectangle(cornerRadius:10))
            }
            if copied {
                Text("Скопировано на этот iPhone на 2 минуты").foregroundStyle(Color.novaMint)
                    .font(.caption).padding(.top,5)
                    .task {
                        try? await Task.sleep(nanoseconds:2_000_000_000)
                        if !Task.isCancelled {copied = false}
                    }
            }
        }
    }

    @ViewBuilder private var connection:some View {
        if shop.canShowLink(for:item) {
            if let url = shop.link(for:item) {
                linkView(url)
            } else if shop.loading {
                ProgressView("Получаем ссылку…").font(.footnote)
            } else {
                Text("Магазин не предоставил ссылку. Повторите запрос или обратитесь в поддержку.")
                    .foregroundStyle(Color.novaMuted).font(.footnote)
            }
            Button {Task {await shop.addToVPN(item,model:m)}} label:{
                HStack(spacing:8) {
                    if shop.addingPlan == item.id {ProgressView().tint(Color.profileNight)}
                    else {Image(systemName:"plus.circle")}
                    Text(shop.addingPlan == item.id ? "Добавляем…" : "Добавить в VPN")
                }.font(.subheadline.bold()).foregroundStyle(Color.profileNight)
                    .frame(maxWidth:.infinity,minHeight:44)
                    .background(Color.profileAccent,in:RoundedRectangle(cornerRadius:12,style:.continuous))
            }.disabled(shop.loading || shop.changing || m.busy || m.restoring || m.sourcePrompt != nil)
        } else if item.active {
            Text("Магазин скрыл ссылку подписки.").font(.footnote).foregroundStyle(Color.novaMuted)
        }
        if item.active || record != nil {
            Divider()
            Button {
                if let record {m.revealSubscription = record.id}
                else {tab = 1}
            } label:{
                HStack {
                    Text("Открыть серверы").font(.subheadline.weight(.medium))
                    Spacer()
                    Image(systemName:"chevron.right").font(.caption.bold())
                }.foregroundStyle(Color.profileAccent).frame(minHeight:40).contentShape(Rectangle())
            }
        }
    }

    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            VStack(alignment:.leading,spacing:4) {
                Text("Подписка").font(.footnote).foregroundStyle(Color.novaMuted)
                HStack(alignment:.firstTextBaseline,spacing:6) {
                    Text(item.title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Spacer(minLength:0)
                    HStack(spacing:5) {
                        Circle().frame(width:8,height:8)
                        Text(status).font(.caption.weight(.medium))
                    }.foregroundStyle(item.active ? Color.green : Color.orange)
                }
            }
            metrics
            planActions
            connection
        }.padding(.horizontal,16).padding(.top,16).padding(.bottom,item.active || record != nil ? 5:16)
            .background(LinearGradient(colors:[.profileSurface,Color(red:0.065,green:0.08,blue:0.12)],
                                       startPoint:.topLeading,endPoint:.bottomTrailing),
                        in:RoundedRectangle(cornerRadius:16,style:.continuous))
    }
}
