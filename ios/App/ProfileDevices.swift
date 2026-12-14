import SwiftUI
import NovaCore

struct StoreDevices:View {
    @EnvironmentObject private var shop:Shop
    @EnvironmentObject private var m:Model
    let item:Cabinet.Membership
    @State private var list:Cabinet.Devices?
    @State private var loading = false
    @State private var pending:Cabinet.Device?
    @State private var deleting:String?
    @State private var issue:String?
    @State private var toast:UUID?

    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                NovaPageHeading("Устройства").padding(.bottom,16)
                DeviceCountCard(count:list?.count,unavailable:issue != nil && !loading)
                    .padding(.bottom,16)
                if let issue {
                    VStack(alignment:.leading,spacing:3) {
                        Label(issue,systemImage:"exclamationmark.circle")
                            .font(.subheadline).foregroundStyle(.orange)
                        Button("Обновить список") {Task {await reload()}}
                            .foregroundStyle(Color.profileAccent).frame(minHeight:44)
                            .disabled(loading || deleting != nil)
                    }.padding(.horizontal,10).padding(.bottom,8)
                }
                if let list {
                    if list.devices.isEmpty {
                        Text("Устройств пока нет. Обновите подписку в разделе «Серверы», затем потяните этот список вниз.")
                            .foregroundStyle(Color.novaMuted).font(.subheadline)
                            .frame(maxWidth:.infinity).multilineTextAlignment(.center)
                            .padding(.horizontal,18).padding(.vertical,24)
                    } else {
                        LazyVStack(spacing:0) {
                            ForEach(list.devices) {device in
                                SubscriptionDeviceRow(device:device,
                                    current:m.access.matchesDevice(device.hwid,for:shop.link(for:item)),
                                    deleting:deleting == device.id) {
                                    pending = device
                                }
                                .disabled(shop.changing || loading || deleting != nil)
                            }
                        }.padding(.horizontal,10)
                    }
                }
            }
            .padding(.horizontal,12).padding(.top,8).padding(.bottom,16)
            .frame(maxWidth:510,alignment:.leading).frame(maxWidth:.infinity)
        }
        .background(Color.profileNight.ignoresSafeArea())
        .foregroundStyle(.white).tint(Color.profileAccent)
        .novaPageNavigation("Устройства")
        .toolbar(.visible,for:.navigationBar)
        .toolbarBackground(.automatic,for:.navigationBar)
        .task(id:item.id) {await reload()}
        .refreshable {await reload()}
        .safeAreaInset(edge:.bottom,spacing:0) {
            if let toast {
                removalNotice
                    .transition(.move(edge:.bottom).combined(with:.opacity))
                    .task(id:toast) {
                        try? await Task.sleep(nanoseconds:2_600_000_000)
                        guard !Task.isCancelled,self.toast == toast else {return}
                        self.toast = nil
                    }
            }
        }
        .animation(.easeInOut(duration:0.2),value:toast)
        .onDisappear {toast = nil}
        .alert(item:$pending) {device in
            Alert(title:Text("Удалить устройство?"),
                  message:Text("«\(device.displayName)» может потерять доступ к подписке."),
                  primaryButton:.destructive(Text("Удалить")) {Task {await remove(device)}},
                  secondaryButton:.cancel(Text("Отмена")))
        }
    }

    private var removalNotice:some View {
        HStack(spacing:12) {
            Image(systemName:"checkmark.circle.fill").font(.title3)
                .foregroundStyle(Color(red:0.55,green:0.98,blue:0.7))
            Text("Устройство удалено").font(.subheadline.weight(.medium))
        }
        .padding(.horizontal,18).padding(.vertical,10)
        .background(LinearGradient(colors:[Color(red:0.09,green:0.17,blue:0.16),
                                           Color(red:0.13,green:0.17,blue:0.21)],
                                   startPoint:.leading,endPoint:.trailing),
                    in:RoundedRectangle(cornerRadius:17,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:17,style:.continuous).strokeBorder(.white.opacity(0.20),lineWidth:0.65))
        .padding(.horizontal,12).padding(.bottom,18)
        .accessibilityElement(children:.combine)
    }

    @MainActor private func reload() async {
        guard !loading,deleting == nil else {return}
        loading = true
        defer {loading = false}
        do {
            let response = try await shop.call(shopPath("subscription/devices",item.id),Cabinet.Devices.self)
            try Task.checkCancellation()
            list = response
            issue = nil
        } catch {
            if !Task.isCancelled {
                issue = Shop.message(error)
            }
        }
    }

    @MainActor private func remove(_ device:Cabinet.Device) async {
        guard !loading,deleting == nil,let escaped = device.escapedID,
              list?.devices.contains(where:{$0.id == device.id}) == true else {return}
        deleting = device.id
        toast = nil
        issue = nil
        do {
            try await shop.runChange {
                let path = shopPath("subscription/devices/"+escaped,item.id)
                do {
                    let result = try await shop.call(path,Cabinet.Result.self,verb:"DELETE")
                    guard result.success == true else {throw ShopFailure.invalid}
                } catch is URLError {
                    throw ShopFailure.notice("Удаление не подтверждено. Обновите список устройств перед повторной попыткой.")
                }
            }
            list = list?.afterRemoval(of:device.id)
            deleting = nil
            toast = UUID()
            await reload()
        } catch {
            deleting = nil
            issue = Shop.message(error)
        }
    }
}

private struct DeviceCountCard:View {
    let count:Int?
    let unavailable:Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo:.largeTitle) private var numberSize:CGFloat = 40

    var body:some View {
        HStack(spacing:8) {
            VStack(alignment:.leading,spacing:1) {
                if let count {
                    Text(count,format:.number).font(.system(size:numberSize,weight:.bold))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                } else if unavailable {
                    Text("—").font(.largeTitle.bold()).accessibilityLabel("Число устройств недоступно")
                } else {
                    ProgressView().tint(.white).frame(height:44).accessibilityLabel("Загрузка устройств")
                }
                Text("Всего устройств").font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.80))
            }.layoutPriority(1)
            Spacer(minLength:0)
            if !typeSize.isAccessibilitySize {
                ZStack(alignment:.bottomLeading) {
                    Image(systemName:"desktopcomputer")
                        .resizable().scaledToFit().frame(width:68,height:58)
                        .padding(.leading,16).padding(.bottom,3)
                    Image(systemName:"iphone")
                        .resizable().scaledToFit().frame(width:28,height:40)
                        .background(Color(red:0.045,green:0.092,blue:0.22),
                                    in:RoundedRectangle(cornerRadius:6))
                }
                .foregroundStyle(LinearGradient(colors:[.white,.profileAccent,Color(red:0.67,green:0.78,blue:1)],
                                                startPoint:.topLeading,endPoint:.bottomTrailing))
                .shadow(color:.blue.opacity(0.65),radius:5)
                .accessibilityHidden(true).padding(.trailing,6)
            }
        }
        .padding(.horizontal,22).padding(.vertical,16)
        .frame(maxWidth:.infinity,minHeight:110,alignment:.leading)
        .background(ProfileWaves())
        .clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:16,style:.continuous)
            .strokeBorder(Color.profileAccent.opacity(0.44),lineWidth:0.6))
        .accessibilityElement(children:.combine)
    }
}

private struct SubscriptionDeviceRow:View {
    let device:Cabinet.Device
    let current:Bool
    let deleting:Bool
    let onDelete:()->Void

    private var symbol:String {
        let model = device.deviceModel?.lowercased() ?? ""
        let platform = device.platformName?.lowercased() ?? ""
        if model.contains("ipad") || platform == "ipados" || model.contains("tablet") {return "ipad"}
        if platform.contains("tv") || model.contains("android tv") {return "tv"}
        if platform.contains("windows") || platform.contains("macos") || platform.contains("linux") ||
            model.hasPrefix("desktop-") || model.hasPrefix("laptop-") {return "desktopcomputer"}
        if platform.contains("android") || platform == "ios" || model.contains("iphone") {return "iphone"}
        return "cpu"
    }

    private var details:String {
        let date = device.createdAt?.trimmingCharacters(in:.whitespacesAndNewlines)
        let day = date.flatMap { $0.isEmpty ? nil : shopDate($0) }
        return [device.platformName,day].compactMap{$0}.joined(separator:" · ")
    }

    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:0) {
                Image(systemName:symbol).font(.system(size:20,weight:.regular))
                    .foregroundStyle(Color.profileAccent)
                    .frame(width:36,height:36)
                    .background(LinearGradient(colors:[Color(red:0.17,green:0.21,blue:0.30),.profileSurface],
                                               startPoint:.topLeading,endPoint:.bottomTrailing),
                                in:RoundedRectangle(cornerRadius:9,style:.continuous))
                    .accessibilityHidden(true).padding(.trailing,15)
                VStack(alignment:.leading,spacing:4) {
                    Text(verbatim:device.displayName).font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal:false,vertical:true)
                    if current {
                        Label("Этот iPhone",systemImage:"checkmark.circle.fill")
                            .font(.footnote.weight(.medium)).foregroundStyle(Color.mint)
                    }
                    if !details.isEmpty {
                        Text(details).font(.footnote).foregroundStyle(Color.novaMuted)
                            .fixedSize(horizontal:false,vertical:true)
                    }
                }.accessibilityElement(children:.combine).privacySensitive()
                Spacer(minLength:4)
                Button(role:.destructive,action:onDelete) {
                    Group {
                        if deleting {ProgressView().tint(.white)}
                        else {Image(systemName:"trash").font(.title3).foregroundStyle(Color(red:1,green:0.39,blue:0.32))}
                    }
                    .frame(width:44,height:44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Удалить устройство «\(device.displayName)»")
                .disabled(device.escapedID == nil || deleting)
                .opacity(device.escapedID == nil ? 0.4 : 1)
                .padding(.trailing,-11)
            }
            .padding(.vertical,8).frame(minHeight:60)
            Rectangle().fill(Color.white.opacity(0.27)).frame(height:0.5)
        }
    }
}
