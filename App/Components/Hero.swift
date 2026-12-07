import SwiftUI

/// V3 Hero: full-bleed dominant content area. No radius, no card chrome.
/// One hero per screen.
struct Hero<Background: View, Content: View>: View {
    var minHeight: CGFloat? = nil
    @ViewBuilder var background: () -> Background
    @ViewBuilder var content: () -> Content

    init(minHeight: CGFloat? = nil,
         @ViewBuilder background: @escaping () -> Background = { EmptyView() },
         @ViewBuilder content: @escaping () -> Content) {
        self.minHeight = minHeight
        self.background = background
        self.content = content
    }

    var body: some View {
        content()
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            .background {
                background()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .accessibilityHidden(true)
            }
    }
}
