import SwiftUI
import NovaCore

private extension CellularListStatus {
    var accent: Color {
        switch self {
        case .restricted: return Color(red: 0.63, green: 0.89, blue: 0.74)
        case .unrestricted: return Color(red: 1.0, green: 0.59, blue: 0.55)
        case .unavailable: return Color(red: 1.0, green: 0.80, blue: 0.42)
        case .checking: return .novaIce
        }
    }
}

struct CellularListBadge: View {
    @ObservedObject var indicator: CellularIndicator

    var body: some View {
        if let status = indicator.report?.status {
            Button {
                indicator.showsDetails = true
            } label: {
                HStack(spacing: 0) {
                    Text("БС").foregroundStyle(.white).frame(width: 48)
                    Text(status.value)
                        .foregroundStyle(Color(red: 0.06, green: 0.10, blue: 0.21))
                        .frame(width: 40, height: 24)
                        .background(status.accent, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                .font(.system(.footnote, design: .default, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.78)
                .background(Color(red: 0.11, green: 0.20, blue: 0.31), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .shadow(color: .black.opacity(0.4), radius: 3, y: 2)
                .frame(height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Белый список оператора")
            .accessibilityValue(Text(status.explanation))
            .accessibilityHint("Показать результаты проверки")
        }
    }
}

// Cover the whole tab layout, including the custom dock. Keep the live dashboard mounted.
struct CellularDetailsOverlay: ViewModifier {
    @ObservedObject var indicator: CellularIndicator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let presented = indicator.showsDetails && indicator.report != nil
        content
            .allowsHitTesting(!presented)
            .accessibilityHidden(presented)
            .overlay {
                if presented, let report = indicator.report {
                    ZStack {
                        Color.black.opacity(0.58).ignoresSafeArea()
                            .onTapGesture { indicator.showsDetails = false }
                            .accessibilityHidden(true)
                        CellularDetailsCard(report: report) { indicator.showsDetails = false }
                            .padding(.horizontal, 22)
                            .padding(.vertical, 12)
                    }
                    .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: presented)
    }
}

private struct CellularDetailsCard: View {
    let report: CellularListReport
    let close: () -> Void
    private let shape = RoundedRectangle(cornerRadius: 21, style: .continuous)

    private var heading: some View {
        HStack(spacing: 14) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Color(red: 0.37, green: 0.57, blue: 1))
                .frame(width: 46, height: 46)
                .background(Color.blue.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.novaIce.opacity(0.35), lineWidth: 0.7))
                .accessibilityHidden(true)
            Text("Белый список\nоператора")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func result(_ available: Bool?, success: String, failure: String, pending: String) -> some View {
        HStack(spacing: 13) {
            Group {
                switch available {
                case true?: Image(systemName: "checkmark").foregroundStyle(Color.novaMint)
                case false?: Image(systemName: "minus").foregroundStyle(Color.yellow)
                case nil: Image(systemName: "clock").foregroundStyle(Color.novaIce)
                }
            }
            .font(.subheadline.bold()).frame(width: 18).accessibilityHidden(true)
            Text(available.map { $0 ? success : failure } ?? pending)
                .font(.subheadline)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading.padding(.horizontal, 3)
            Text(report.status.explanation).font(.footnote).padding(.horizontal, 3)
            VStack(alignment: .leading, spacing: 7) {
                result(report.yandexOrVK, success: "Яндекс или VK доступны",
                       failure: "Яндекс и VK не ответили", pending: "Проверяем Яндекс и VK")
                result(report.googleOrGitHub, success: "Google или GitHub доступны",
                       failure: "Google и GitHub не ответили", pending: "Проверяем Google и GitHub")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 15).padding(.vertical, 11)
            .background(Color.novaIce.opacity(0.06), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.novaIce.opacity(0.38), lineWidth: 0.75))
            Text("Проверка идёт напрямую через сотовую сеть. Маршрутизация VPN не меняется.")
                .font(.footnote).foregroundStyle(Color(red: 0.74, green: 0.80, blue: 0.93))
                .padding(.horizontal, 3)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 5)
    }

    var body: some View {
        VStack(spacing: 16) {
            ViewThatFits(in: .vertical) {
                details
                ScrollView(.vertical, showsIndicators: false) { details }
            }
            Button(action: close) {
                Text("Понятно").font(.body.bold())
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(LinearGradient(colors: [Color(red: 0.35, green: 0.43, blue: 1),
                                                         Color(red: 0.43, green: 0.49, blue: 1)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 11))
                    .shadow(color: .black.opacity(0.32), radius: 4, y: 3)
            }
            .buttonStyle(.plain).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16).padding(.top, 21).padding(.bottom, 17)
        .frame(maxWidth: 328)
        .foregroundStyle(.white)
        .background {
            shape.fill(.ultraThinMaterial)
                .background(shape.fill(Color(red: 0.045, green: 0.08, blue: 0.16)))
                .overlay(shape.fill(RadialGradient(colors: [.blue.opacity(0.41), .clear],
                                                   center: .topTrailing, startRadius: 3, endRadius: 174)))
        }
        .overlay(shape.strokeBorder(LinearGradient(colors: [.novaIce, .novaViolet, Color.novaIce.opacity(0.46)],
                                                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.3), radius: 22, y: 8)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
    }
}
