import SwiftUI

extension Color {
    static let serverMint = Color(red:0.53,green:0.96,blue:0.88)
    static let serverLilac = Color(red:0.69,green:0.72,blue:0.99)
    static let serverRule = Color(red:0.47,green:0.56,blue:0.82).opacity(0.66)
    static let serverSecondary = Color(red:0.81,green:0.84,blue:0.92)
}

struct ServerSky: View {
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment:.topTrailing) {
                Color(red:0.018,green:0.046,blue:0.116)
                RadialGradient(colors:[Color(red:0.055,green:0.14,blue:0.41),
                                       Color(red:0.033,green:0.075,blue:0.22),.clear],
                               center:UnitPoint(x:0.5,y:0.225),startRadius:0,endRadius:geo.size.width*0.68)
                Ellipse().fill(RadialGradient(colors:[Color.blue.opacity(0.13),.clear],
                                               center:.center,startRadius:0,endRadius:geo.size.width*0.46))
                    .scaleEffect(x:0.81,y:2.7).offset(y:geo.size.height*0.17)
                StarMap().frame(width:geo.size.width*0.365)
                    .padding(.top,26).padding(.trailing,22).opacity(0.32)
            }
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}

struct ServerVerticalRule: View {
    var body: some View {
        Rectangle().fill(Color.serverRule).frame(width:0.65,height:28)
    }
}

struct ServerFlag: View {
    let flag: String?

    var body: some View {
        Group {
            switch flag {
            case "🇦🇹": stripes([red,.white,red])
            case "🇫🇮": cross(field:.white,bar:Color(red:0,green:0.22,blue:0.47))
            case "🇸🇪": cross(field:Color(red:0,green:0.36,blue:0.6),bar:.yellow)
            case "🇰🇿": kazakhstan
            case "🇩🇪": stripes([.black,red,.yellow])
            case "🇷🇺": stripes([.white,.blue,red])
            case "🇳🇱": stripes([red,.white,Color(red:0.13,green:0.27,blue:0.6)])
            case "🇵🇱": stripes([.white,red])
            case "🇫🇷": HStack(spacing:0) { Color.blue; Color.white; red }
            default:
                if let flag {
                    Text(flag).font(.system(size:26)).minimumScaleFactor(0.75).lineLimit(1)
                } else {
                    Image(systemName:"globe").font(.title2).foregroundStyle(Color.serverLilac)
                }
            }
        }
        .frame(width:29,height:22)
        .clipShape(RoundedRectangle(cornerRadius:4.5,style:.continuous))
        .shadow(color:.black.opacity(0.24),radius:3,y:2)
        .accessibilityHidden(true)
    }

    private var red: Color { Color(red:0.91,green:0.19,blue:0.25) }

    private func stripes(_ colors:[Color]) -> some View {
        VStack(spacing:0) { ForEach(colors.indices,id:\.self) { colors[$0] } }
    }

    private func cross(field:Color,bar:Color) -> some View {
        ZStack {
            field
            bar.frame(width:5).offset(x:-4)
            bar.frame(height:5)
        }
    }

    private var kazakhstan: some View {
        Canvas { context, size in
            let gold = GraphicsContext.Shading.color(Color(red:1,green:0.87,blue:0.23))
            context.fill(Path(CGRect(origin:.zero,size:size)),with:.color(Color(red:0,green:0.69,blue:0.8)))
            context.fill(Path(ellipseIn:CGRect(x:12.5,y:6,width:6,height:6)),with:gold)
            var details = Path()
            for step in 0..<20 {
                let angle = CGFloat(step)*CGFloat.pi/10
                details.move(to:CGPoint(x:15.5 + 3.5*cos(angle),y:9 + 3.5*sin(angle)))
                details.addLine(to:CGPoint(x:15.5 + 4.6*cos(angle),y:9 + 4.6*sin(angle)))
            }
            details.move(to:CGPoint(x:9,y:11))
            details.addQuadCurve(to:CGPoint(x:15.5,y:16),control:CGPoint(x:10,y:15))
            details.addQuadCurve(to:CGPoint(x:22,y:11),control:CGPoint(x:21,y:15))
            for i in 0..<10 {
                details.addEllipse(in:CGRect(x:2,y:CGFloat(i)*2 + 1,width:1,height:1.75))
            }
            context.stroke(details,with:gold,lineWidth:0.6)
        }
    }
}
