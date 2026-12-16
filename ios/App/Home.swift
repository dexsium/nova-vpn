import SwiftUI
import NovaCore

private struct PowerDial: View {
    let phase:VPNControlState
    let size:CGFloat
    private var glow: Color {
        switch phase {
        case .on: return .novaMint
        case .off,.choose: return Color(red:0.38,green:0.5,blue:1)
        default: return .orange
        }
    }
    private var bezel: AngularGradient {
        AngularGradient(colors:[.white,glow,.indigo,glow,.white,.blue,.novaIce,.indigo,glow,.white,.indigo,.blue,.white],
                        center:.center,startAngle:.degrees(-95),endAngle:.degrees(265))
    }
    var body: some View {
        ZStack {
            Circle().fill(Color.novaInk)
                .shadow(color:glow.opacity(0.65),radius:14)
                .overlay(Circle().strokeBorder(bezel,lineWidth:3.5))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.8),lineWidth:0.6))
            Circle().fill(AngularGradient(colors:[.novaInk,Color(red:0.18,green:0.26,blue:0.46),.novaInk,Color(red:0.13,green:0.21,blue:0.42),.novaInk],
                                          center:.center,startAngle:.degrees(-35),endAngle:.degrees(325)))
                .overlay(Circle().strokeBorder(glow.opacity(0.65),lineWidth:0.7)).padding(6)
            Circle().fill(RadialGradient(colors:[.clear,Color.novaInk.opacity(0.25),Color.novaInk.opacity(0.71)],
                                         center:.center,startRadius:0,endRadius:size*0.52))
                .overlay(Circle().fill(LinearGradient(colors:[glow.opacity(0.38),.clear],startPoint:.topLeading,endPoint:.center)))
                .padding(9)
            Canvas { context,s in
                let radius = s.width*0.394
                for n in 0..<120 {
                    let a = CGFloat(n) * CGFloat.pi / 60
                    func point(_ r:CGFloat) -> CGPoint {
                        CGPoint(x:s.width/2 + cos(a)*r,y:s.height/2 + sin(a)*r)
                    }
                    var line = Path()
                    line.move(to:point(radius))
                    line.addLine(to:point(radius - (n%5 == 0 ? 6 : 3)))
                    context.stroke(line,with:.color(Color.white.opacity(n%5 == 0 ? 0.70:0.34)),lineWidth:0.65)
                }
                for n in 0..<19 {
                    context.stroke(Path(ellipseIn:CGRect(origin:.zero,size:s).insetBy(dx:10+CGFloat(n)*0.63,dy:10+CGFloat(n)*0.63)),
                                   with:.color(.white.opacity(0.036)),lineWidth:0.25)
                }
            }
            if phase == .on || phase == .off || phase == .choose || phase == .unknown {
                Image(systemName:phase == .choose ? "server.rack" : phase == .unknown ? "questionmark" : "power")
                    .font(.system(size:size*0.305,weight:.medium))
                    .foregroundStyle(LinearGradient(colors:[.white,phase == .on ? .novaMint:.novaIce],startPoint:.top,endPoint:.bottom))
                    .shadow(color:glow,radius:8)
            } else {
                ProgressView().controlSize(.large).tint(.white)
            }
        }.frame(width:size,height:size)
    }
}

private struct EndpointBadge:View {
    let node:Endpoint?
    let latency:Latency?
    let display:PingSettings.Display
    private var flag:String? {
        guard let name = node?.name else {return nil}
        if let c = name.first(where: { $0.unicodeScalars.count == 2 && $0.unicodeScalars.allSatisfy{ (0x1F1E6...0x1F1FF).contains($0.value) } }) {
            return String(c)
        }
        let countries = [("австрия","🇦🇹"),("финляндия","🇫🇮"),("германия","🇩🇪"),("казахстан","🇰🇿")]
        return countries.first(where:{name.lowercased().contains($0.0)})?.1
    }
    private var title:String {
        guard let node else {return "Выбрать сервер"}
        var name = node.name
        if let flag { name = name.replacingOccurrences(of:flag,with:"") }
        if node.isRTC, let provider = node.options["provider"],name.lowercased().hasPrefix(provider.lowercased()+" · ") {
            name = String(name.dropFirst(provider.count+3))
        }
        name = name.trimmingCharacters(in:.whitespaces)
        return name.isEmpty ? node.name : name
    }
    private var detail:String {
        guard let node else {return "Добавьте подписку или откройте список"}
        if node.isRTC {return (node.options["provider"]?.uppercased() ?? "RTC")+" · olcRTC"}
        if node.isNovaLink {return "Nova Link"}
        return node.kind.uppercased()+" · "+node.transport.uppercased()
    }
    var body:some View {
        HStack(spacing:13) {
            Group {
                if let flag {Text(flag).font(.system(size:44)).offset(y:-1)}
                else {Image(systemName:"globe").font(.title).foregroundStyle(Color.novaViolet)}
            }.frame(width:33,height:33).clipShape(Circle())
            VStack(alignment:.leading,spacing:4) {
                Text(title).font(.headline).lineLimit(2)
                Text(detail).font(.caption).foregroundStyle(Color.novaMuted).lineLimit(2).minimumScaleFactor(0.75)
            }
            Spacer(minLength:0)
            if let latency {
                if display == .icon {
                    PingIndicator(latency: latency)
                } else {
                    Text(latency.label).font(.caption.monospacedDigit()).foregroundStyle(Color.novaMuted)
                }
            }
            Image(systemName:"chevron.right").font(.subheadline.bold()).foregroundStyle(Color.novaMuted)
        }
        .multilineTextAlignment(.leading).padding(.horizontal,18).padding(.vertical,13)
        .frame(minHeight:68).background(GlassPanel())
    }
}

private struct CellularListBadge: View {
    @ObservedObject var indicator: CellularIndicator
    @EnvironmentObject private var model: Model
    let width: CGFloat

    private func tint(_ status: CellularListStatus) -> Color {
        switch status {
        case .restricted: return Color(red: 1, green: 0.79, blue: 0.43)
        case .unrestricted: return .novaMint
        case .checking, .unavailable: return .novaMuted
        }
    }

    var body: some View {
        if let status = indicator.status {
            let color = tint(status)
            Button {
                model.message = "Белый список оператора\n\n" + status.explanation
                    + "\n\nПроверка идёт напрямую через сотовую сеть. Настройки маршрутизации VPN не меняются."
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 11, weight: .semibold))
                    Text(status.label).font(.system(.caption, design: .rounded, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
                .foregroundStyle(color)
                .padding(.horizontal, 7)
                .frame(width: width, height: 25)
                .background(color.opacity(0.11), in: Capsule())
                .overlay(Capsule().strokeBorder(color.opacity(0.32), lineWidth: 0.75))
                .frame(height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Белый список оператора")
            .accessibilityValue(Text(status.explanation))
            .accessibilityHint("Подробнее о проверке")
        }
    }
}

struct Home:View {
    @EnvironmentObject var m:Model
    @Binding var tab:Int
    @State private var showSettings = false
    @Environment(\.scenePhase) private var scene
    private var watching: Bool { tab == 0 && !showSettings && scene == .active }
    private var phase:VPNControlState {m.controlState}
    private var titleColor:Color {
        switch phase {
        case .on: return m.available && m.internetStatus == .verified ? .novaMint : .orange
        case .off,.choose: return Color(red:1,green:0.52,blue:0.45)
        default: return .orange
        }
    }
    private var action:String {
        switch phase {
        case .off:return "Подключиться"
        case .on:return "Отключиться"
        default:return phase.action ?? phase.title
        }
    }
    private var elapsed:String {
        guard let date = m.since, phase == .on else {return "00:00:00"}
        let time = max(0,Int(Date().timeIntervalSince(date)))
        return String(format:"%02d:%02d:%02d",time/3600,time/60%60,time%60)
    }
    private func amount(_ n:UInt64) -> String {
        let units = ["Б","КБ","МБ","ГБ","ТБ"]
        var value = Double(n), i = 0
        while value >= 1024 && i < units.count - 1 {value /= 1024;i += 1}
        return value.formatted(.number.locale(Locale(identifier:"ru_RU")).precision(.fractionLength(0...(i == 0 ? 0:1)))) + " " + units[i]
    }
    private func traffic(_ i:Int) -> some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:8) {
                Image(systemName:i == 0 ? "arrow.up":"arrow.down").fontWeight(.bold)
                    .foregroundStyle(i == 0 ? Color.novaViolet:.novaMint)
                Text(i == 0 ? "Отправлено":"Получено").font(.subheadline)
            }.lineLimit(1).minimumScaleFactor(0.75)
            Text(amount(m.bytes[i])).font(.title2.bold()).monospacedDigit().padding(.top,3)
            Text(amount(m.speed[i])+"/с").font(.subheadline).foregroundStyle(Color.novaMuted)
        }.lineLimit(1).minimumScaleFactor(0.64).frame(maxWidth:.infinity)
    }
    private func controls(compact:Bool) -> some View {
        Button {
            if phase == .choose {tab = 1} else {Task {await m.toggle()}}
        } label:{
            VStack(spacing:compact ? 5:12) {
                // Use the space left by the status, endpoint and counters, including RTC ping.
                GeometryReader { area in
                    let width = area.size.width
                    let height = area.size.height
                    let diameter = min(width * 0.49, height * 0.84)
                    let top = min(width * 0.16, max(0,height - diameter))
                    ZStack(alignment:.top) {
                        StarMap().frame(width:width * 0.97,height:min(height,width * 0.46)).opacity(0.85)
                        PowerDial(phase:phase,size:diameter).padding(.top,top)
                    }
                    .frame(width:width,height:height,alignment:.center)
                    .contentShape(Rectangle())
                }
                .frame(minHeight:60)
                Text(action).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.65)
            }
        }
        .buttonStyle(.plain)
        .disabled(m.busy || phase.action == nil)
        .accessibilityLabel(Text(action)).accessibilityValue(Text(phase.title))
    }
    var body:some View {
        NavigationStack {
            dashboard
                .navigationTitle("VPN")
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(isPresented: $showSettings) { VPNSettings() }
        }
        .environment(\.colorScheme, .dark)
        .onAppear { m.watchInternet(watching) }
        .onChange(of: watching) { m.watchInternet($0) }
        .onDisappear { m.watchInternet(false) }
    }
    private var dashboard: some View {
        GeometryReader { geo in
            let w = min(geo.size.width,440)
            let compact = geo.size.height < 630 || m.activeRTC != nil || m.vpnNotice != nil
            VStack(spacing:0) {
                HStack(spacing:10) {
                    Circle().fill(titleColor).frame(width:12,height:12).shadow(color:titleColor.opacity(0.48),radius:6)
                    Text(phase.title).font(.system(.title,design:.default,weight:.bold))
                        .lineLimit(1).minimumScaleFactor(0.55).accessibilityAddTraits(.isHeader)
                }
                .padding(.horizontal, 48)
                .frame(maxWidth: .infinity, minHeight: 44)
                .overlay(alignment: .trailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape").font(.title2)
                            .foregroundStyle(Color.novaIce).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Настройки VPN")
                    .padding(.trailing, 5)
                }
                Text(elapsed).font(.system(.title3,design:.monospaced)).foregroundStyle(Color.novaMuted)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .padding(.horizontal, min(112, w * 0.32))
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .leading) {
                        CellularListBadge(indicator: m.cellularIndicator, width: min(88, w * 0.25))
                            .padding(.leading, 16)
                    }
                    .padding(.top,5)
                controls(compact:compact).padding(.top,compact ? 4:10)
                VStack(spacing:compact ? 6:13) {
                    if phase == .on {
                        Button { m.retryInternet() } label: {
                            HStack(spacing: 5) {
                                Text(m.state).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75)
                                if m.available && m.internetStatus != .checking {
                                    Image(systemName: "arrow.clockwise").accessibilityHidden(true)
                                }
                            }.font(.footnote).foregroundStyle(m.available && m.internetStatus == .verified ? Color.novaMint : Color.novaMuted)
                                .padding(.vertical, 4).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .disabled(!m.available || m.internetStatus == .checking)
                            .accessibilityHint("Повторить проверку интернета через VPN")
                    }
                    if let notice = m.vpnNotice {
                        Button {m.message = notice} label:{
                            Label(notice,systemImage:"exclamationmark.triangle")
                                .font(.footnote).foregroundStyle(Color.novaMuted).lineLimit(2)
                        }.buttonStyle(.plain).accessibilityHint("Показать полностью")
                    }
                    Button {tab = 1} label:{
                        EndpointBadge(node:m.current?.1,latency:m.current.flatMap {m.latency[$0.1.id]},display:m.pingSettings.display)
                    }.buttonStyle(.plain)
                    if let node = m.activeRTC, m.supportsPing(node) {
                        HStack {
                            Text("Пинг интернета").font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.65)
                            Spacer()
                            PingButton(node:node)
                        }.padding(.horizontal,10)
                    }
                    HStack(spacing:0) {
                        traffic(0)
                        Rectangle().fill(.white.opacity(0.14)).frame(width:0.75,height:compact ? 46:60)
                        traffic(1)
                    }.padding(.vertical,compact ? 6:14).background(GlassPanel())
                    Text(Bundle.main.novaVersion).font(.caption2.monospacedDigit())
                        .foregroundStyle(Color.novaMuted.opacity(0.8))
                }
                .padding(.top,compact ? 8:22)
                .padding(.horizontal,16)
            }
            .padding(.top,compact ? 4:18).padding(.bottom,compact ? 3:8)
            .frame(width:w,height:geo.size.height)
            .frame(maxWidth:.infinity)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .foregroundStyle(.white).background(NightSky())
        .environment(\.colorScheme,.dark)
    }
}
