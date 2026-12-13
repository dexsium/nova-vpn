import SwiftUI
import NovaCore

struct StoreHistory:View {
    @EnvironmentObject private var shop:Shop
    @State private var history = TransactionHistory()
    @State private var loading:Int?
    @State private var failure:(page:Int,message:String)?

    var body:some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:0) {
                Text("История операций").font(.title.bold())
                    .accessibilityAddTraits(.isHeader).padding(.bottom,6)
                if let failure,failure.page == 1 {retry(failure.message,page:1)}
                if history.page > 0 && history.months.isEmpty {
                    Label("Операций пока нет",systemImage:"creditcard")
                        .font(.subheadline).foregroundStyle(Color.novaMuted)
                        .frame(maxWidth:.infinity).padding(.vertical,36)
                }
                ForEach(history.months) {month in
                    Text(month.title).font(.headline.weight(.medium))
                        .foregroundStyle(Color(red:0.66,green:0.71,blue:0.91))
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top,13).padding(.bottom,5)
                    ForEach(month.rows) {row in
                        LedgerRow(row:row)
                        if row.id != month.rows.last?.id {
                            rule.opacity(0.64).padding(.leading,53)
                        } else if month.id != history.months.last?.id {
                            rule.padding(.top,5)
                        }
                    }
                }
                if let failure,failure.page > 1 {
                    retry(failure.message,page:failure.page)
                } else if loading != nil && (history.page == 0 || loading != 1) {
                    ProgressView("Загрузка операций…").font(.subheadline)
                        .frame(maxWidth:.infinity).padding(.vertical,24)
                } else if history.hasMore {
                    Button {Task {await fetch(history.page + 1)}} label:{
                        Label("Показать ещё",systemImage:"chevron.down")
                            .font(.subheadline.weight(.medium)).frame(maxWidth:.infinity,minHeight:46)
                            .background(Color.profileAccent.opacity(0.1),in:RoundedRectangle(cornerRadius:13))
                    }.buttonStyle(.plain).foregroundStyle(Color.profileAccent)
                        .disabled(loading != nil).padding(.top,16)
                }
            }
            .padding(.horizontal,20).padding(.top,5).padding(.bottom,20)
            .frame(maxWidth:540,alignment:.leading).frame(maxWidth:.infinity)
        }
        .background {
            ZStack {
                Color(red:0.018,green:0.034,blue:0.105)
                RadialGradient(colors:[Color.blue.opacity(0.055),.clear],center:.center,startRadius:20,endRadius:410)
            }.ignoresSafeArea()
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible,for:.navigationBar)
        .toolbarBackground(Color(red:0.018,green:0.034,blue:0.105),for:.navigationBar)
        .toolbarBackground(.visible,for:.navigationBar)
        .foregroundStyle(.white).tint(Color.profileAccent)
        .task {if history.page == 0 {await fetch(1)}}
        .refreshable {await fetch(1)}
    }

    private var rule:some View {
        Rectangle().fill(Color.profileAccent.opacity(0.52)).frame(height:0.5)
    }

    private func retry(_ message:String,page:Int) -> some View {
        VStack(alignment:.leading,spacing:2) {
            Label(message,systemImage:"exclamationmark.circle").font(.footnote).foregroundStyle(.orange)
            Button("Повторить") {Task {await fetch(page)}}
                .foregroundStyle(Color.profileAccent).frame(minHeight:44)
        }.padding(.top,14)
    }

    @MainActor private func fetch(_ page:Int) async {
        guard loading == nil,shop.authorized,!shop.locked else {return}
        loading = page
        failure = nil
        defer {loading = nil}
        do {
            let response = try await shop.call("balance/transactions?page=\(page)",Cabinet.Transactions.self)
            try Task.checkCancellation()
            history.receive(response,page:page)
        } catch {
            if !Task.isCancelled {failure = (page,Shop.message(error))}
        }
    }
}

private struct LedgerRow:View {
    let row:TransactionHistory.Row
    @Environment(\.dynamicTypeSize) private var size

    private var tint:Color {
        if row.incomplete || row.kopeks == 0 {return Color(red:0.75,green:0.77,blue:0.84)}
        return row.kopeks > 0 ? .novaMint : Color(red:1,green:0.64,blue:0.70)
    }

    private var amount:some View {
        Text(verbatim:row.amount).font(.subheadline.bold()).monospacedDigit()
            .foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.78)
    }

    private var labels:some View {
        VStack(alignment:.leading,spacing:3) {
            Text(verbatim:row.title).font(.subheadline.weight(.semibold))
            if !row.detail.isEmpty {
                Text(verbatim:row.detail).font(.caption).foregroundStyle(Color.white.opacity(0.74))
            }
        }.fixedSize(horizontal:false,vertical:true)
    }

    var body:some View {
        HStack(spacing:13) {
            icon
            if size.isAccessibilitySize {
                VStack(alignment:.leading,spacing:6) {labels; amount}
            } else {
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:7) {
                        labels.frame(minWidth:112,maxWidth:.infinity,alignment:.leading)
                        amount.fixedSize()
                    }
                    VStack(alignment:.leading,spacing:5) {labels; amount}
                }
            }
        }
        .frame(maxWidth:.infinity,alignment:.leading)
        .padding(.vertical,6)
        .accessibilityElement(children:.combine).privacySensitive()
    }

    private var icon:some View {
        Group {
            switch row.kind {
            case .commission:CommissionCoins()
            case .topUp:Image(systemName:"square.grid.2x2")
            case .bonus:Image(systemName:"gift")
            case .planChange:Image(systemName:"gearshape")
            case .plan:Image(systemName:"tag")
            case .refund:Image(systemName:"arrow.uturn.backward.circle")
            case .other:Image(systemName:"creditcard")
            }
        }
        .font(.system(size:20,weight:.regular))
        .foregroundStyle(Color(red:0.72,green:0.79,blue:1))
        .shadow(color:.blue.opacity(0.27),radius:3)
        .frame(width:39,height:39)
        .background(LinearGradient(colors:[Color(red:0.11,green:0.17,blue:0.33),
                                           Color(red:0.075,green:0.10,blue:0.20)],
                                   startPoint:.topLeading,endPoint:.bottomTrailing),
                    in:RoundedRectangle(cornerRadius:10,style:.continuous))
        .accessibilityHidden(true)
    }
}

private struct CommissionCoins:View {
    var body:some View {
        Canvas { context,_ in
            func stack(x:CGFloat,y:CGFloat,layers:Int) {
                let top = CGRect(x:x,y:y,width:12,height:5)
                let ink = GraphicsContext.Shading.color(Color(red:0.72,green:0.79,blue:1))
                for i in (0...layers).reversed() {
                    let rect = top.offsetBy(dx:0,dy:CGFloat(i)*2.8)
                    let oval = Path(ellipseIn:rect)
                    context.fill(oval,with:.color(Color(red:0.10,green:0.14,blue:0.28)))
                    context.stroke(oval,with:ink,lineWidth:1.15)
                }
            }
            stack(x:9,y:2,layers:2)
            stack(x:1,y:9,layers:2)
        }.frame(width:22,height:22)
    }
}
