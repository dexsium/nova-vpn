import SwiftUI
import NovaCore

struct PaymentArtwork:View {
    let method:Cabinet.PaymentMethod
    var compact = false

    var body:some View {
        Group {
            if method.usesStars {
                GoldStar()
                    .shadow(color:.orange.opacity(compact ? 0.62:0.36),radius:compact ? 5:8,y:2)
            } else if method.isSBP {
                FastPaymentMark()
            } else {
                Image(systemName:"creditcard").resizable().scaledToFit().foregroundStyle(Color.profileAccent)
            }
        }
        .frame(width:compact ? 26:(method.usesStars ? 66:35),height:compact ? 26:(method.usesStars ? 66:35))
        .accessibilityHidden(true)
    }
}

private struct FastPaymentMark:View {
    var body:some View {
        Canvas { context,size in
            func ribbon(_ points:[(CGFloat,CGFloat)],_ colors:[Color]) {
                var path = Path()
                let p = points.map { point in
                    CGPoint(x:size.width * point.0 / 100,y:size.height * point.1 / 100)
                }
                path.addLines(p)
                path.closeSubpath()
                context.fill(path,with:.linearGradient(Gradient(colors:colors),startPoint:p[0],endPoint:p[2]))
            }
            ribbon([(44,1),(92,28),(72,28),(56,20),(56,47),(44,40)],[.orange,.yellow])
            ribbon([(92,28),(56,49),(56,35),(70,27)],[.orange,.pink])
            ribbon([(7,21),(20,38),(20,61),(7,79)],[.indigo,.purple])
            ribbon([(7,79),(19,59),(36,49),(48,55)],[.purple,.pink])
            ribbon([(44,49),(57,58),(57,81),(44,99)],[.green,Color(red:0.64,green:0.9,blue:0.21)])
            ribbon([(44,99),(57,80),(74,70),(92,72)],[.green,.teal])
            ribbon([(7,21),(92,72),(70,72),(20,43)],[Color(red:0.35,green:0.46,blue:1),.cyan])
        }
    }
}

private struct GoldStar:View {
    var body:some View {
        Canvas { context,size in
            let side = min(size.width,size.height)
            let center = CGPoint(x:side/2,y:side*0.54)
            var points:[CGPoint] = []
            for index in 0..<10 {
                let angle = Double(index) * .pi / 5 - .pi / 2
                let radius = side * (index.isMultiple(of:2) ? 0.495:0.263)
                points.append(CGPoint(x:center.x+CGFloat(cos(angle))*radius,y:center.y+CGFloat(sin(angle))*radius))
            }
            let pale = Color(red:1,green:0.95,blue:0.66)
            let gold = Color(red:1,green:0.69,blue:0.13)
            let amber = Color(red:0.74,green:0.35,blue:0.03)
            let shade = Color(red:0.47,green:0.20,blue:0.02)
            let tones = [gold,pale,amber,gold,shade,amber,gold,amber,pale,Color.yellow]
            var star = Path()
            star.addLines(points)
            star.closeSubpath()
            context.fill(star,with:.color(gold))
            for i in points.indices {
                let a = points[i], b = points[(i+1)%10]
                var face = Path()
                face.addLines([center,a,b])
                face.closeSubpath()
                let tip = i.isMultiple(of:2) ? a:b
                let gradient = Gradient(colors:[i < 3 || i > 7 ? pale:gold,tones[i],i > 2 && i < 7 ? amber:pale])
                context.fill(face,with:.linearGradient(gradient,startPoint:center,endPoint:tip))
            }
            context.stroke(star,with:.linearGradient(Gradient(colors:[.white,pale,amber]),
                            startPoint:points[0],endPoint:points[6]),
                           style:StrokeStyle(lineWidth:side*0.028,lineJoin:.round))
        }
    }
}

struct BalanceWallet:View {
    var body:some View {
        let surface = LinearGradient(colors:[Color(red:0.29,green:0.49,blue:1),
                                           Color(red:0.09,green:0.17,blue:0.39),Color.profileNight],
                                     startPoint:.topLeading,endPoint:.bottomTrailing)
        let edge = LinearGradient(colors:[.white,Color.profileAccent,.blue],startPoint:.topLeading,endPoint:.bottomTrailing)
        ZStack(alignment:.trailing) {
            RoundedRectangle(cornerRadius:10).fill(surface)
                .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(edge,lineWidth:1))
                .frame(width:65,height:44).rotationEffect(.degrees(-11)).offset(x:-8,y:-10)
            RoundedRectangle(cornerRadius:11).fill(surface)
                .overlay(RoundedRectangle(cornerRadius:11).strokeBorder(edge,lineWidth:1.2))
                .frame(width:72,height:51).offset(x:-3,y:6)
            RoundedRectangle(cornerRadius:8).fill(surface)
                .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(edge,lineWidth:1))
                .frame(width:26,height:20)
                .overlay(Circle().fill(edge).frame(width:8,height:8).shadow(color:.blue,radius:3))
                .shadow(color:.black.opacity(0.7),radius:3,x:-2,y:2).offset(y:6)
        }.rotationEffect(.degrees(-7)).shadow(color:.black.opacity(0.6),radius:7,y:6)
            .frame(width:80,height:76).accessibilityHidden(true)
    }
}
