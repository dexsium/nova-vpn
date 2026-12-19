import SwiftUI
import VisionKit

struct NewSubscriptionForm: View {
    @Binding var input: String
    let onAdd: (String) -> Void
    let close: () -> Void
    let openFile: () -> Void
    let scanQR: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var editing: Bool
    @ScaledMetric(relativeTo: .title2) private var titleSize: CGFloat = 26
    private let accent = Color(red: 0.48, green: 0.53, blue: 1)
    private let muted = Color(red: 0.61, green: 0.65, blue: 0.76)
    private let panel = RoundedRectangle(cornerRadius: 10, style: .continuous)
    private var canAdd: Bool { !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var canScan: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    var body: some View {
        if #available(iOS 16.4, *) {
            content.presentationCornerRadius(19)
        } else {
            content
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            Capsule().fill(Color(red: 0.25, green: 0.30, blue: 0.45))
                .frame(width: 36, height: 5.5).padding(.top, 11)
                .accessibilityHidden(true)
            HStack(spacing: 8) {
                Text("Новая подписка")
                    .font(.system(size: titleSize, weight: .bold))
                    .lineLimit(2).minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button("Закрыть", action: close)
                    .font(.body.weight(.semibold)).foregroundStyle(accent)
                    .frame(minHeight: 44).layoutPriority(1)
            }
            .padding(.horizontal, 18).padding(.top, 8)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    heading("Ссылка подписки, узла или Xray JSON")
                    linkField.padding(.top, 10)
                    addButton.padding(.top, 18)
                    HStack(alignment: .top, spacing: 16) {
                        Image(systemName: "lock").font(.system(size: 18))
                            .frame(width: 16, height: 20).foregroundStyle(muted)
                            .accessibilityHidden(true)
                        Text("Ссылка может содержать ключ доступа. Не показывайте её посторонним.")
                            .font(.footnote).foregroundStyle(.white.opacity(0.82))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 4).padding(.top, 18)
                    heading("Другие способы").padding(.top, 30)
                    otherMethods.padding(.top, 9)
                }
                .padding(.horizontal, 16).padding(.top, 21).padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background {
            ZStack {
                LinearGradient(colors: [Color(red: 0.065, green: 0.09, blue: 0.15),
                                        Color(red: 0.04, green: 0.065, blue: 0.145)],
                               startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [accent.opacity(0.13), .clear], center: .top,
                               startRadius: 0, endRadius: 220)
                RadialGradient(colors: [Color.indigo.opacity(0.13), .clear], center: .topLeading,
                               startRadius: 0, endRadius: 135)
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [accent.opacity(0.34), .clear],
                                                 startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.08)),
                                  lineWidth: 0.8)
            }.ignoresSafeArea()
        }
        .foregroundStyle(.white)
        .tint(accent)
        .navigationTitle("Новая подписка")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func heading(_ title: String) -> some View {
        Text(title.uppercased()).font(.footnote.weight(.medium)).tracking(0.3)
            .foregroundStyle(muted).padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private var linkField: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            HStack(spacing: 0) {
                Image(systemName: "link")
                    .font(.system(size: 18)).foregroundStyle(accent)
                    .frame(width: 45, height: 44).accessibilityHidden(true)
                Rectangle().fill(muted.opacity(0.28)).frame(width: 0.7, height: 22)
                TextField("Ссылка подписки, узла или Xray JSON", text: $input,
                          prompt: Text("https://… или olcrtc://…").foregroundColor(.white.opacity(0.41)),
                          axis: .vertical)
                    .font(.subheadline).textFieldStyle(.plain)
                    .keyboardType(.URL).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().privacySensitive()
                    .lineLimit(1...5).focused($editing)
                    .padding(.leading, 11).padding(.trailing, 4).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            PasteButton(payloadType: String.self) { strings in
                input = strings.joined(separator: "\n")
            }
            .labelStyle(.titleAndIcon).buttonStyle(.borderless)
            .controlSize(.small).font(.footnote).foregroundStyle(accent)
            .environment(\.locale, Locale(identifier: "ru"))
            .accessibilityLabel("Вставить ссылку")
            .fixedSize().frame(minHeight: 44).padding(.trailing, 7)
        }
        .frame(minHeight: 45)
        .background(panel.fill(.white.opacity(0.055)))
        .overlay(panel.strokeBorder(editing ? accent : muted.opacity(0.42), lineWidth: 0.75))
    }

    private var addButton: some View {
        Button { onAdd(input) } label: {
            Text("Добавить подписку").font(.body.weight(.medium))
                .foregroundStyle(canAdd ? Color.white : muted.opacity(0.73))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if canAdd {
                        panel.fill(LinearGradient(colors: [.indigo, accent],
                                                  startPoint: .leading, endPoint: .trailing))
                    } else {
                        panel.fill(Color(red: 0.18, green: 0.22, blue: 0.39))
                    }
                }
                .overlay(panel.strokeBorder(accent.opacity(0.25), lineWidth: 0.6))
                .contentShape(panel)
        }.buttonStyle(.plain).disabled(!canAdd)
    }

    private var otherMethods: some View {
        VStack(spacing: 0) {
            NavigationLink {
                RTCImport(onAdd: onAdd).toolbar(.visible, for: .navigationBar)
            } label: {
                method("Подключение olcRTC", icon: "video")
            }
            separator
            Button(action: openFile) { method("Открыть файл", icon: "doc") }
            separator
            Button(action: scanQR) { method("Сканировать QR", icon: "viewfinder") }
                .disabled(!canScan).opacity(canScan ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .background(panel.fill(Color(red: 0.12, green: 0.16, blue: 0.25).opacity(0.88)))
        .overlay(panel.strokeBorder(muted.opacity(0.45), lineWidth: 0.75))
    }

    private var separator: some View {
        Rectangle().fill(muted.opacity(0.32)).frame(height: 0.6).padding(.horizontal, 17)
    }

    private func method(_ name: String, icon: String) -> some View {
        HStack(spacing: 0) {
            Image(systemName: icon).font(.system(size: 19))
                .overlay {
                    if icon == "viewfinder" { Capsule().frame(width: 15, height: 1.4) }
                }
                .foregroundStyle(accent).frame(width: 26).accessibilityHidden(true)
            Text(name).font(.subheadline).padding(.leading, 17)
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(muted.opacity(0.68)).accessibilityHidden(true)
        }
        .padding(.horizontal, 16).padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}
