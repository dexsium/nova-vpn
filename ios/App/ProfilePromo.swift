import SwiftUI
import NovaCore

struct StorePromo:View {
    @EnvironmentObject private var shop:Shop
    @EnvironmentObject private var m:Model
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var editing:Bool
    @State private var code = ""
    @State private var target:Int?
    @State private var choices:[Cabinet.Membership]?
    @State private var note:String?
    @State private var success = false
    @State private var sending = false
    private var input:String {code.trimmingCharacters(in:.whitespacesAndNewlines)}
    private var ready:Bool {
        !input.isEmpty && input.unicodeScalars.count <= 50 && !shop.changing && !sending &&
        (choices == nil || choices?.contains(where:{$0.id == target}) == true)
    }

    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text("Активация промокода").font(.title.bold()).accessibilityAddTraits(.isHeader)
                    .padding(.leading,4).padding(.bottom,5)
                HStack(spacing:12) {
                    VStack(alignment:.leading,spacing:9) {
                        Text("Промокод").font(.headline.weight(.medium))
                        TextField("",text:$code,prompt:Text("Введите код").foregroundColor(Color.novaMuted))
                            .accessibilityLabel("Промокод")
                            .textInputAutocapitalization(.never).autocorrectionDisabled().focused($editing)
                            .submitLabel(.done).onSubmit {editing = false}
                            .font(.body).privacySensitive().disabled(sending)
                            .frame(minHeight:30)
                        Rectangle().fill(editing ? Color.profileAccent:Color.novaMuted).frame(height:0.75)
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,17)
                    if !typeSize.isAccessibilitySize {
                        PromoGift().frame(width:103,height:107)
                    }
                }
                .padding(.leading,19).padding(.trailing,10).frame(minHeight:118)
                .background {
                    ZStack {
                        LinearGradient(colors:[Color(red:0.085,green:0.16,blue:0.33),Color.profileNight,
                                               Color(red:0.07,green:0.12,blue:0.27)],
                                       startPoint:.topLeading,endPoint:.bottomTrailing)
                        RadialGradient(colors:[Color.profileAccent.opacity(0.35),.clear],center:UnitPoint(x:0.75,y:0.97),startRadius:0,endRadius:96)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius:15,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:15,style:.continuous).strokeBorder(Color.profileAccent.opacity(0.55),lineWidth:0.7))
                .contentShape(Rectangle()).onTapGesture {if !sending {editing = true}}
                if input.unicodeScalars.count > 50 {
                    Text("В промокоде может быть до 50 символов.").font(.footnote).foregroundStyle(.orange)
                }
                if let choices,!choices.isEmpty {
                    HStack {
                        Text("Подписка")
                        Spacer()
                        Picker("Подписка",selection:$target) {
                            Text("Выберите").tag(nil as Int?)
                            ForEach(choices) {plan in Text(plan.title).tag(Optional(plan.id))}
                        }.labelsHidden().disabled(sending)
                    }.padding(12).background(GlassPanel())
                }
                Button {
                    editing = false
                    Task {await activate()}
                } label:{
                    HStack(spacing:8) {
                        if sending {ProgressView().tint(Color.novaMuted)}
                        Text(sending ? "Активация…" : "Активировать").font(.headline.weight(.medium))
                    }.frame(maxWidth:.infinity,minHeight:46)
                        .foregroundStyle(ready ? Color.profileNight : Color.novaMuted)
                        .background(ready ? Color.profileAccent : Color(red:0.14,green:0.18,blue:0.30),
                                    in:RoundedRectangle(cornerRadius:12,style:.continuous))
                }.buttonStyle(.plain).disabled(!ready)
                if let note {
                    Label(note,systemImage:success ? "checkmark.circle.fill":"info.circle")
                        .foregroundStyle(success ? Color.novaMint:Color.orange).font(.subheadline)
                        .fixedSize(horizontal:false,vertical:true)
                }
            }.padding(.horizontal,16).padding(.top,5).padding(.bottom,20)
                .frame(maxWidth:510,alignment:.leading).frame(maxWidth:.infinity)
        }
        .onChange(of:code) {value in
            if !sending {
                choices = nil
                target = nil
                if !value.isEmpty || !success {note = nil; success = false}
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .rewardPage()
    }

    @MainActor private func activate() async {
        guard ready else {return}
        sending = true
        defer {sending = false}
        success = false
        note = nil
        var body:[String:Any] = ["code":input]
        if let target {body["subscription_id"] = target}
        do {
            try await shop.runChange {
                let result = try await shop.call("promocode/activate",Cabinet.PromoResponse.self,verb:"POST",data:body)
                if result.error == "select_subscription" {
                    choices = result.eligibleSubscriptions ?? shop.plans
                    target = nil
                    note = choices?.isEmpty == true ? "Нет подходящих подписок." : "Выберите подписку для промокода."
                    return
                }
                guard result.success else {throw ShopFailure.notice(result.message ?? "Промокод не принят.")}
                code = ""
                target = nil
                choices = nil
                success = true
                note = [result.bonusDescription,result.message].compactMap{$0}.first(where:{!$0.isEmpty}) ?? "Промокод активирован."
                await shop.reload(m,forceImport:true)
            }
        } catch {note = Shop.message(error)}
    }
}

extension View {
    func rewardPage() -> some View {
        background {
            ZStack {
                Color(red:0.014,green:0.031,blue:0.105)
                RadialGradient(colors:[Color.blue.opacity(0.10),.clear],center:.topTrailing,startRadius:10,endRadius:375)
            }.ignoresSafeArea()
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible,for:.navigationBar)
        .toolbarBackground(.automatic,for:.navigationBar)
        .foregroundStyle(.white).tint(Color.profileAccent)
    }
}

private struct PromoGift:View {
    var body:some View {
        Canvas { context,size in
            context.scaleBy(x:size.width/100,y:size.height/105)
            let ink = Color(red:0.018,green:0.037,blue:0.14)
            let navy = Color(red:0.06,green:0.13,blue:0.36)
            let blue = Color(red:0.24,green:0.40,blue:0.77)
            let steel = Color(red:0.32,green:0.43,blue:0.66)
            let ice = Color(red:0.78,green:0.85,blue:1)
            func paint(_ path:Path,_ colors:[Color],vertical:Bool = false) {
                let box = path.boundingRect
                let end = vertical ? CGPoint(x:box.minX,y:box.maxY) : CGPoint(x:box.maxX,y:box.minY)
                context.fill(path,with:.linearGradient(Gradient(colors:colors),startPoint:box.origin,endPoint:end))
                context.stroke(path,with:.color(.white.opacity(0.13)),lineWidth:0.45)
            }
            func tile(_ coords:[(Int,Int)],_ colors:[Color],vertical:Bool = false) {
                var path = Path()
                path.addLines(coords.map {CGPoint(x:CGFloat($0.0),y:CGFloat($0.1))})
                path.closeSubpath()
                paint(path,colors,vertical:vertical)
            }
            tile([(8,44),(58,57),(58,99),(8,86)],[ink,navy,blue,navy,ink],vertical:true)
            tile([(58,57),(94,40),(94,82),(58,99)],[ink,navy,ink])
            tile([(5,42),(40,27),(96,38),(58,55)],[blue,ice,blue,navy,ink])
            tile([(5,42),(58,55),(58,70),(5,57)],[blue,navy,navy,ink],vertical:true)
            tile([(58,55),(96,38),(96,53),(58,70)],[navy,ink])
            tile([(23,47),(37,50),(37,94),(23,90)],[steel,ice,steel,steel])
            tile([(23,47),(58,31),(70,33),(37,50)],[steel,.white,steel])
            tile([(24,34),(34,30),(81,45),(81,88),(70,93),(70,50)],[ice,steel,navy])
            for side:CGFloat in [-1,1] {
                func point(_ x:CGFloat,_ y:CGFloat) -> CGPoint {CGPoint(x:49+side*x,y:y+(side>0 ? 3:0))}
                var loop = Path()
                loop.move(to:point(0,35))
                loop.addCurve(to:point(31,13),control1:point(10,17),control2:point(16,-1))
                loop.addCurve(to:point(0,35),control1:point(42,27),control2:point(21,37))
                paint(loop,[steel,ice,.white,steel,navy,ice])
                var fold = Path()
                fold.move(to:point(4,32))
                fold.addCurve(to:point(30,18),control1:point(16,26),control2:point(21,8))
                fold.addCurve(to:point(4,32),control1:point(31,27),control2:point(16,32))
                paint(fold,[navy,ink,steel],vertical:true)
            }
            paint(Path(roundedRect:CGRect(x:43,y:30,width:13,height:10),cornerRadius:4),[steel,.white,steel,navy],vertical:true)
        }.shadow(color:.black.opacity(0.74),radius:6,y:6).accessibilityHidden(true)
    }
}
