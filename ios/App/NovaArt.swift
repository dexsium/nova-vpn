import SwiftUI
import NovaCore

extension Color {
    static let novaInk = Color(red:0.018,green:0.032,blue:0.083)
    static let novaViolet = Color(red:0.55,green:0.56,blue:1)
    static let novaIce = Color(red:0.45,green:0.85,blue:1)
    static let novaMint = Color(red:0.42,green:0.98,blue:0.83)
    static let novaMuted = Color(red:0.68,green:0.72,blue:0.83)
}

struct NightSky: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.novaInk
                RadialGradient(colors:[Color(red:0.13,green:0.24,blue:0.62),Color(red:0.04,green:0.09,blue:0.25),.clear],
                               center:UnitPoint(x:0.51,y:0.295),startRadius:0,endRadius:geo.size.width*0.68)
                RadialGradient(colors:[Color.blue.opacity(0.13),.clear],center:UnitPoint(x:0.5,y:0.81),
                               startRadius:0,endRadius:geo.size.width*0.44)
                LinearGradient(colors:[.clear,.black.opacity(0.17)],startPoint:.center,endPoint:.bottom)
            }
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}

// These two tab roots draw their own headings instead of a navigation bar.
// Resolve the heading in the viewport, without publishing offsets to the model.
private struct ScrollHeading:PreferenceKey {
    static var defaultValue:Anchor<CGPoint>? {nil}
    static func reduce(value:inout Anchor<CGPoint>?,nextValue:()->Anchor<CGPoint>?) {
        if let next = nextValue() {value = next}
    }
}

extension View {
    func novaScrollHeading() -> some View {
        anchorPreference(key:ScrollHeading.self,value:.top) { $0 }
    }

    func novaScrollEdge() -> some View {
        overlayPreferenceValue(ScrollHeading.self) { heading in
            GeometryReader { viewport in
                let top = viewport.safeAreaInsets.top
                let fade:CGFloat = 18
                // A List recycles its first row once it leaves the viewport.
                let distance = heading.map {top - viewport[$0].y} ?? fade
                let progress = min(1,max(0,distance / fade))
                if progress > 0 {
                    VStack(spacing:0) {
                        Color.clear.frame(height:top + 1)
                            .background(.regularMaterial,ignoresSafeAreaEdges:.top)
                        Rectangle().fill(.regularMaterial)
                            .frame(height:fade)
                            .mask(LinearGradient(colors:[.black,.clear],startPoint:.top,endPoint:.bottom))
                    }
                    .opacity(Double(progress))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

struct GlassPanel: View {
    var radius:CGFloat = 17
    var emphasized = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius:radius,style:.continuous)
        shape.fill(LinearGradient(colors:[Color(red:0.10,green:0.145,blue:0.26).opacity(0.55),
                                         Color(red:0.055,green:0.08,blue:0.15).opacity(0.65)],
                                  startPoint:.topLeading,endPoint:.bottomTrailing))
            .overlay(shape.strokeBorder(LinearGradient(colors:[Color(red:0.55,green:0.68,blue:1).opacity(emphasized ? 0.9:0.58),
                                                               Color.white.opacity(0.11),Color.novaViolet.opacity(emphasized ? 0.69:0.26)],
                                                        startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:0.75))
    }
}

struct NovaDock: View {
    @Binding var tab:Int
    private let names = ["VPN","Серверы","Диагностика","Журнал","Профиль"]
    private let symbols = ["power","server.rack","waveform.path.ecg","list.bullet.rectangle","person"]
    var body:some View {
        HStack(spacing:0) {
            ForEach(0..<5,id:\.self) { i in
                Button {tab = i} label:{
                    VStack(spacing:5) {
                        Image(systemName:symbols[i]).font(.system(size:20,weight:.medium))
                            .frame(height:22)
                        Text(names[i]).font(.system(size:10.5,weight:tab == i ? .semibold : .regular))
                            .lineLimit(1).minimumScaleFactor(0.77)
                    }
                    .foregroundStyle(tab == i ? Color.novaViolet : Color.white.opacity(0.78))
                    .shadow(color:tab == i ? .indigo.opacity(0.7):.clear,radius:7)
                    .frame(maxWidth:.infinity,minHeight:60)
                    .background {
                        if tab == i {
                            Capsule().fill(LinearGradient(colors:[Color.profileAccent.opacity(0.20),Color.indigo.opacity(0.09)],startPoint:.top,endPoint:.bottom))
                                .padding(.vertical,3)
                        }
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == i ? .isSelected : [])
            }
        }
        .padding(.horizontal,3).padding(.vertical,2)
        .background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:24,style:.continuous))
        .background(tab == 4 ? Color.profileNight : Color.novaInk,in:RoundedRectangle(cornerRadius:24,style:.continuous))
        .overlay(GlassPanel(radius:24).opacity(0.43).allowsHitTesting(false))
        .overlay(RoundedRectangle(cornerRadius:24,style:.continuous).strokeBorder(.blue.opacity(0.23),lineWidth:0.7))
        .environment(\.colorScheme,.dark)
        .padding(.horizontal,9).padding(.top,5).padding(.bottom,2)
    }
}

struct StarMap: View {
    private static let grid: Path = {
        var path = Path()
        for (row,bits) in AtlasGrid.rows.enumerated() {
            for (col,bit) in bits.utf8.enumerated() where bit == 49 {
                let d:CGFloat = (row+col)%5 == 0 ? 0.51 : 0.40
                path.addEllipse(in:CGRect(x:CGFloat(col)+0.5-d/2,y:CGFloat(row)+0.5-d/2,width:d,height:d))
            }
        }
        return path
    }()
    var body:some View {
        Canvas { context,size in
            let map = Self.grid.applying(CGAffineTransform(scaleX:size.width/144,y:size.height/68))
            let colors = Gradient(colors:[.novaIce,Color(red:0.21,green:0.47,blue:1),.novaIce,.blue,.novaIce])
            context.fill(map,with:.linearGradient(colors,startPoint:.zero,endPoint:CGPoint(x:size.width,y:size.height)))
        }
        .aspectRatio(144/68.0,contentMode:.fit)
        .shadow(color:.blue.opacity(0.85),radius:3).accessibilityHidden(true)
    }
}

struct SkyLetter: View {
    var body:some View {
        ZStack {
            StarMap()
            Canvas { c,s in
                c.scaleBy(x:s.width/390,y:s.height/184)
                var trail = Path()
                trail.move(to:CGPoint(x:38,y:167))
                trail.addCurve(to:CGPoint(x:135,y:148),control1:CGPoint(x:88,y:201),control2:CGPoint(x:150,y:163))
                trail.addCurve(to:CGPoint(x:110,y:166),control1:CGPoint(x:132,y:119),control2:CGPoint(x:92,y:153))
                trail.addCurve(to:CGPoint(x:193,y:151),control1:CGPoint(x:129,y:189),control2:CGPoint(x:163,y:172))
                c.drawLayer { layer in
                    layer.addFilter(.shadow(color:.blue,radius:2))
                    layer.stroke(trail,with:.color(.white.opacity(0.93)),style:StrokeStyle(lineWidth:1.55,lineCap:.round,dash:[0.2,5.3]))
                }
                var plane = Path()
                plane.move(to:CGPoint(x:162,y:100))
                plane.addLine(to:CGPoint(x:275,y:60))
                plane.addQuadCurve(to:CGPoint(x:282,y:66),control:CGPoint(x:284,y:56))
                plane.addLine(to:CGPoint(x:249,y:154))
                plane.addQuadCurve(to:CGPoint(x:237,y:158),control:CGPoint(x:245,y:164))
                plane.addLine(to:CGPoint(x:217,y:139))
                plane.addLine(to:CGPoint(x:198,y:154))
                plane.addQuadCurve(to:CGPoint(x:191,y:151),control:CGPoint(x:191,y:158))
                plane.addLine(to:CGPoint(x:191,y:121))
                plane.addLine(to:CGPoint(x:160,y:110))
                plane.addQuadCurve(to:CGPoint(x:162,y:100),control:CGPoint(x:150,y:106))
                plane.closeSubpath()
                let light = Gradient(colors:[.white,.novaIce,Color(red:0.17,green:0.38,blue:0.86),.novaIce,.white])
                c.drawLayer { layer in
                    layer.addFilter(.shadow(color:.blue,radius:6))
                    layer.fill(plane,with:.linearGradient(light,startPoint:CGPoint(x:214,y:79),endPoint:CGPoint(x:236,y:148)))
                    layer.stroke(plane,with:.color(.white),lineWidth:1.15)
                }
                func wing(_ pts:[CGPoint],_ colors:[Color]) {
                    var p = Path()
                    p.addLines(pts)
                    p.closeSubpath()
                    c.fill(p,with:.linearGradient(Gradient(colors:colors),startPoint:pts[0],endPoint:pts[1]))
                    c.stroke(p,with:.color(Color.white.opacity(0.72)),lineWidth:0.72)
                }
                let tip = CGPoint(x:280,y:62), bend = CGPoint(x:192,y:121), tail = CGPoint(x:193,y:153)
                wing([bend,tip,CGPoint(x:209,y:134),tail],[.novaIce,.blue,Color.novaInk,.novaIce])
                wing([tail,CGPoint(x:217,y:139),CGPoint(x:209,y:134)],[.novaIce,.blue,.indigo])
                wing([CGPoint(x:242,y:159),tip,CGPoint(x:209,y:134)],[.novaIce,Color(red:0.1,green:0.27,blue:0.73),.novaIce,.white])
            }
        }.aspectRatio(144/68.0,contentMode:.fit).allowsHitTesting(false).accessibilityHidden(true)
    }
}
