import SwiftUI
import NovaCore

struct SubscriptionAddOverlay: ViewModifier {
    @Binding var failure: SubscriptionAddFailure?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(failure == nil)
            .accessibilityHidden(failure != nil)
            .overlay {
                if let issue = failure {
                    ZStack {
                        Color.black.opacity(0.54)
                            .ignoresSafeArea()
                            .accessibilityHidden(true)
                        SubscriptionAddCard(issue: issue) { failure = nil }
                            .padding(.horizontal, 20)
                            .padding(.top, 52)
                            .padding(.bottom, 12)
                    }
                    .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: failure != nil)
    }
}

private struct SubscriptionAddCard: View {
    let issue: SubscriptionAddFailure
    let close: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var titleSize: CGFloat = 18
    @ScaledMetric(relativeTo: .subheadline) private var bodySize: CGFloat = 14
    private let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    private var symbol: some View {
        let tile = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Image(systemName: "exclamationmark.triangle")
            .font(.system(size: 24, weight: .medium))
            .foregroundStyle(Color(red: 1, green: 0.78, blue: 0.46))
            .frame(width: 44, height: 44)
            .background(.white.opacity(0.06), in: tile)
            .overlay(tile.strokeBorder(Color(red: 0.47, green: 0.59, blue: 0.80).opacity(0.26), lineWidth: 0.7))
            .accessibilityHidden(true)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 13) {
            let header = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(spacing: 15))
            header {
                symbol
                Text("Не удалось добавить\nподписку")
                    .font(.system(size: titleSize, weight: .bold))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(issue.reason)
                if let suggestion = issue.suggestion { Text(suggestion) }
            }
            .font(.system(size: bodySize))
            .foregroundStyle(Color(red: 0.81, green: 0.84, blue: 0.91))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 7)
    }

    var body: some View {
        VStack(spacing: 15) {
            ViewThatFits(in: .vertical) {
                details
                ScrollView { details }
            }
            Button(action: close) {
                Text("Понятно")
                    .font(.body.bold())
                    .foregroundStyle(.white)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 39)
                    .background(LinearGradient(colors: [Color(red: 0.34, green: 0.46, blue: 1),
                                                        Color(red: 0.39, green: 0.49, blue: 1)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.top, 19)
        .padding(.bottom, 12)
        .frame(maxWidth: 334)
        .background {
            shape.fill(Color(red: 0.09, green: 0.12, blue: 0.19))
                .overlay(shape.fill(RadialGradient(colors: [Color.blue.opacity(0.26), .clear],
                                                  center: .topTrailing, startRadius: 0, endRadius: 140)))
        }
        .overlay(shape.strokeBorder(LinearGradient(colors: [Color(red: 0.23, green: 0.30, blue: 0.42),
                                                             Color(red: 0.47, green: 0.67, blue: 1),
                                                             Color(red: 0.28, green: 0.37, blue: 0.49)],
                                                   startPoint: .bottomLeading, endPoint: .topTrailing), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.36), radius: 20, y: 7)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
    }
}
