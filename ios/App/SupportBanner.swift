import SwiftUI

struct SupportBanner:View {
    @Environment(\.dynamicTypeSize) private var size
    var body:some View {
        let shape = RoundedRectangle(cornerRadius:15,style:.continuous)
        HStack(spacing:4) {
            Text("Новое обращение").font(.title3.bold()).minimumScaleFactor(0.82)
            Image(systemName:"chevron.right").font(.subheadline.bold())
            Spacer(minLength:0)
            if !size.isAccessibilitySize {
                ZStack {
                    balloon(mirrored:true).offset(x:13,y:-7)
                    balloon(mirrored:false).offset(x:-14,y:10)
                }.frame(width:108,height:92).accessibilityHidden(true)
            }
        }
        .padding(.leading,18).padding(.trailing,14).padding(.vertical,6)
        .frame(maxWidth:.infinity,minHeight:104,alignment:.leading)
        .background {
            ZStack {
                LinearGradient(colors:[Color(red:0.065,green:0.12,blue:0.26),.profileNight,
                                       Color(red:0.12,green:0.20,blue:0.39)],startPoint:.topLeading,endPoint:.bottomTrailing)
                RadialGradient(colors:[Color.profileAccent.opacity(0.6),.clear],center:UnitPoint(x:0.72,y:0.98),startRadius:0,endRadius:128)
                Canvas { context,s in
                    for i in 0..<150 {
                        let y = CGFloat(i) / 95 * s.height
                        var line = Path()
                        line.move(to:CGPoint(x:0,y:y))
                        line.addLine(to:CGPoint(x:s.width,y:y-s.height*0.52))
                        context.stroke(line,with:.color(.white.opacity(i%4 == 0 ? 0.036:0.014)),lineWidth:0.55)
                    }
                }
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.profileAccent.opacity(0.55),lineWidth:0.7))
        .contentShape(shape)
    }
    private func balloon(mirrored:Bool) -> some View {
        let metal = LinearGradient(colors:[.white,.profileAccent,.white,Color.indigo,.white,.profileAccent],
                                   startPoint:.topLeading,endPoint:.bottomTrailing)
        return SpeechShape()
            .fill(RadialGradient(colors:[Color(red:0.32,green:0.48,blue:0.90),
                                         Color(red:0.08,green:0.15,blue:0.40),Color.novaInk],
                                 center:.topLeading,startRadius:4,endRadius:86))
            .overlay(SpeechShape().stroke(Color.black.opacity(0.46),lineWidth:4))
            .overlay(SpeechShape().stroke(metal,style:StrokeStyle(lineWidth:2,lineJoin:.round)))
            .frame(width:72,height:62)
            .overlay {
                HStack(spacing:6) {
                    ForEach(0..<3) { _ in
                        Circle().fill(RadialGradient(colors:[.white,.novaMuted,.indigo],center:.topLeading,startRadius:2,endRadius:8))
                            .frame(width:8,height:8).shadow(color:.black.opacity(0.7),radius:2,x:1,y:2)
                    }
                }.offset(y:-6)
            }
            .scaleEffect(x:mirrored ? -1:1,y:1)
            .shadow(color:.black.opacity(0.65),radius:5,x:1,y:4)
    }
}

private struct SpeechShape:Shape {
    func path(in r:CGRect) -> Path {
        var path = Path()
        path.move(to:CGPoint(x:25,y:0))
        path.addLine(to:CGPoint(x:47,y:0))
        path.addCurve(to:CGPoint(x:47,y:50),control1:CGPoint(x:80,y:0),control2:CGPoint(x:80,y:50))
        path.addLine(to:CGPoint(x:24,y:50))
        path.addLine(to:CGPoint(x:6,y:61))
        path.addLine(to:CGPoint(x:10,y:45))
        path.addCurve(to:CGPoint(x:25,y:0),control1:CGPoint(x:-10,y:31),control2:CGPoint(x:1,y:0))
        path.closeSubpath()
        return path.applying(CGAffineTransform(scaleX:r.width/72,y:r.height/62))
    }
}
