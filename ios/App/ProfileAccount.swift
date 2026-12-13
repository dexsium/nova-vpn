import SwiftUI
import NovaCore

extension Color {
    static let profileNight = Color(red:0.036,green:0.053,blue:0.09)
    static let profileAccent = Color(red:0.54,green:0.67,blue:1)
    static let profileSurface = Color(red:0.083,green:0.103,blue:0.145)
}

struct ProfileHeading:View {
    let title:String
    var body:some View {
        Text(title).font(.headline).foregroundStyle(Color.novaMuted)
            .padding(.bottom,5).accessibilityAddTraits(.isHeader)
    }
}

struct ProfileLine:View {
    let title:String
    let icon:String
    var date:Date? = nil
    var chevron = true
    var destructive = false

    var body:some View {
        let coral = Color(red:1,green:0.44,blue:0.39)
        HStack(spacing:16) {
            Image(systemName:icon).font(.title3).frame(width:26)
                .foregroundStyle(destructive ? coral : Color.profileAccent)
            VStack(alignment:.leading,spacing:4) {
                Text(title).font(.subheadline).foregroundStyle(destructive ? coral : Color.white)
                if let date {
                    Text("Обновлено в \(date.formatted(date:.omitted,time:.shortened))")
                        .font(.caption).foregroundStyle(Color.novaMuted)
                }
            }
            Spacer(minLength:0)
            if chevron {
                Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(Color.novaMuted.opacity(0.7))
            }
        }.frame(minHeight:44).contentShape(Rectangle())
    }
}

struct AccountSummary:View {
    let user:Cabinet.User
    @Environment(\.dynamicTypeSize) private var size

    private var amount:some View {
        VStack(alignment:.leading,spacing:5) {
            Text("Баланс").font(.subheadline)
            Text(shopMoney(user.balanceKopeks)).font(.largeTitle.bold()).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.58)
        }
    }

    private var topUp:some View {
        NavigationLink { StoreTopUp() } label:{
            Label("Пополнить",systemImage:"plus").font(.footnote.weight(.semibold))
                .foregroundStyle(Color.profileNight)
                .padding(.horizontal,13).frame(minHeight:34)
                .background(LinearGradient(colors:[Color(red:0.64,green:0.74,blue:1),.profileAccent],
                                           startPoint:.topLeading,endPoint:.bottomTrailing),in:Capsule())
                .frame(minHeight:44).contentShape(Rectangle())
        }.fixedSize(horizontal:!size.isAccessibilitySize,vertical:false)
    }

    var body:some View {
        VStack(spacing:17) {
            HStack(spacing:13) {
                Text(String(user.name.prefix(1)).uppercased()).font(.title2.bold())
                    .foregroundStyle(Color.profileAccent).frame(width:44,height:44)
                    .background(LinearGradient(colors:[.profileAccent,Color(red:0.10,green:0.17,blue:0.34),.profileNight],
                                               startPoint:.topLeading,endPoint:.bottomTrailing),
                                in:RoundedRectangle(cornerRadius:13,style:.continuous))
                VStack(alignment:.leading,spacing:3) {
                    Text(user.name).font(.title3.bold())
                    if let handle = user.username,!handle.isEmpty {
                        Text("@"+handle).font(.subheadline).foregroundStyle(Color.novaMuted)
                    } else if let id = user.telegramId {
                        Text("Telegram · "+String(id)).font(.caption).foregroundStyle(Color.novaMuted)
                    }
                }
                Spacer(minLength:0)
            }.padding(.horizontal,11)
            Group {
                if size.isAccessibilitySize {
                    VStack(alignment:.leading,spacing:10) {amount; topUp}
                } else {
                    HStack(alignment:.bottom,spacing:8) {amount; Spacer(minLength:0); topUp}
                }
            }
            .padding(.horizontal,18).padding(.bottom,17).padding(.top,22)
            .frame(maxWidth:.infinity,minHeight:120,alignment:.bottomLeading)
            .background(BalanceWaves())
            .clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(Color.profileAccent.opacity(0.38),lineWidth:0.65))
        }
    }
}

private struct BalanceWaves:View {
    var body:some View {
        ZStack {
            LinearGradient(colors:[Color(red:0.10,green:0.19,blue:0.39),Color(red:0.034,green:0.073,blue:0.17),
                                   Color(red:0.085,green:0.15,blue:0.33)],startPoint:.topLeading,endPoint:.bottomTrailing)
            Canvas { context,size in
                let w = size.width, h = size.height
                func point(_ x:CGFloat,_ y:CGFloat) -> CGPoint {CGPoint(x:w*x,y:h*y)}
                for index in 0..<3 {
                    let k = CGFloat(index)
                    let top = point(0.83 + k*0.075,-0.05)
                    let bottom = point(0.48 - k*0.08,1.15)
                    var edge = Path()
                    edge.move(to:bottom)
                    edge.addCurve(to:top,control1:point(0.62,0.31 + k*0.15),control2:point(0.65 + k*0.09,0.85 - k*0.22))
                    var band = edge
                    band.addLine(to:point(1.05,-0.05))
                    band.addLine(to:point(1.05,1.15))
                    band.closeSubpath()
                    context.drawLayer { halo in
                        halo.addFilter(.blur(radius:11))
                        halo.stroke(edge,with:.color(Color.blue.opacity(0.85)),lineWidth:21)
                    }
                    context.drawLayer { halo in
                        halo.addFilter(.blur(radius:3.5))
                        halo.stroke(edge,with:.color(Color.profileAccent),lineWidth:6)
                    }
                    let shadow = Gradient(colors:[Color(red:0.015,green:0.034,blue:0.09),
                                                  Color(red:0.07,green:0.13,blue:0.27)])
                    context.fill(band,with:.linearGradient(shadow,startPoint:top,endPoint:point(0.91,1)))
                    let light = Gradient(colors:[.white,.profileAccent,.blue.opacity(0.08),.profileAccent,.white])
                    context.stroke(edge,with:.linearGradient(light,startPoint:top,endPoint:bottom),lineWidth:0.85)
                }
                for i in 0..<180 {
                    var path = Path()
                    let y = CGFloat(i)/90 - 0.9
                    path.move(to:point(0,y))
                    path.addLine(to:point(1,y+0.88))
                    context.stroke(path,with:.color(.white.opacity(i%3 == 0 ? 0.035 : 0.014)),lineWidth:0.45)
                }
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}
