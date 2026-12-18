import SwiftUI

// Measure in the scroll container, not the physical screen. Only a
// visibility change needs to update the compact navigation bar.
private struct CollapsedHeading: PreferenceKey {
    static var defaultValue: Bool { true }
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value && nextValue()
    }
}

struct NovaPageHeading: View {
    let title: String
    let font: Font
    init(_ title: String, font: Font = .largeTitle.bold()) { self.title = title; self.font = font }

    var body: some View {
        Text(verbatim: title)
            .font(font)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: CollapsedHeading.self,
                        value: proxy.frame(in: .named(title)).maxY <= 0)
                }
            }
    }
}

// A transparent row gets the same outer margins as the next card in
// inset-grouped lists and forms. Only its inner cell padding is removed.
struct NovaListHeading: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Section {
            NovaPageHeading(title)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
    }
}

private struct NovaPageNavigation: ViewModifier {
    let title: String
    @State private var collapsed = false

    func body(content: Content) -> some View {
        content
            .coordinateSpace(name: title)
            .onPreferenceChange(CollapsedHeading.self) { collapsed = $0 }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(verbatim: title).font(.headline).lineLimit(1)
                        .opacity(collapsed ? 1 : 0)
                        .accessibilityHidden(!collapsed)
                }
            }
            .toolbarBackground(.automatic, for: .navigationBar)
    }
}

extension View {
    func novaPageNavigation(_ title: String) -> some View {
        modifier(NovaPageNavigation(title: title))
    }
}
