import SwiftUI

/// The one full-width themed row for lists that navigate or act: icon or custom leading view, title,
/// optional subtitle, optional trailing content (badge, chevron, record). At least 54 pt tall, and it
/// stacks the trailing content under the text at accessibility sizes so nothing squeezes or clips.
/// Replaces the near-duplicate `FaceoffRow` / `HouseRow` and the roster rows (v2 R1 C2).
/// Wrap it in a `Button` or `NavigationLink` with `TTapStyle` so the tap answers.
struct ListRow<Leading: View, Trailing: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicType
    var title: String
    var subtitle: String?
    var systemImage: String?
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    init(title: String, subtitle: String? = nil, systemImage: String? = nil,
         @ViewBuilder leading: @escaping () -> Leading,
         @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.leading = leading
        self.trailing = trailing
    }

    var body: some View {
        let ax = dynamicType.isAccessibilitySize
        let layout = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
                        : AnyLayout(HStackLayout(alignment: .center, spacing: Space.m))
        layout {
            HStack(spacing: Space.m) {
                leadingView
                textStack
                if !ax { Spacer(minLength: Space.s) }
            }
            trailing()
        }
        .padding(.horizontal, theme.space.cardPadding)
        .padding(.vertical, Space.m)
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .contentShape(Rectangle())
        .themedSurface(.control)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var leadingView: some View {
        if let systemImage {
            Image(systemName: systemImage)
                .font(.title3.weight(theme.symbolWeight))
                .foregroundStyle(theme.palette.accentText)
                .frame(width: 28)
                .accessibilityHidden(true)
        } else {
            leading()
        }
    }

    private var textStack: some View {
        let p = theme.palette
        return VStack(alignment: .leading, spacing: theme.space.captionGap) {
            Text(title)
                .font(theme.type.body.weight(.semibold))
                .foregroundStyle(p.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle {
                Text(subtitle)
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension ListRow where Leading == EmptyView {
    /// Icon (or nothing) on the left, trailing content on the right.
    init(title: String, subtitle: String? = nil, systemImage: String? = nil,
         @ViewBuilder trailing: @escaping () -> Trailing) {
        self.init(title: title, subtitle: subtitle, systemImage: systemImage,
                  leading: { EmptyView() }, trailing: trailing)
    }
}

/// The trailing "›" every navigating row ends with. Decorative.
struct RowChevron: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.bold))
            .foregroundStyle(theme.palette.textSecondary)
            .accessibilityHidden(true)
    }
}

/// A pinned primary-action bar for `safeAreaInset(edge: .bottom)`: the call to action stays on screen
/// while the content scrolls (v2 R1 C3). Hairline on top, theme background behind it.
struct PinnedBar: ViewModifier {
    @Environment(\.theme) private var theme
    /// 0 in sheets and covers; the tab bar's height inside a tab, so the bar sits above it, not under it.
    @Environment(\.tabBarClearance) private var clearance

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, theme.space.margin)
            .padding(.vertical, Space.s)
            .padding(.bottom, clearance)
            .frame(maxWidth: .infinity)
            .background(alignment: .top) {
                theme.palette.background.opacity(0.94)
                    .overlay(alignment: .top) {
                        Rectangle().fill(theme.palette.stroke.opacity(0.6))
                            .frame(height: max(theme.shape.hairline, 1))
                    }
                    .ignoresSafeArea(edges: .bottom)
            }
    }
}

extension View {
    /// Style a bottom `safeAreaInset` as a pinned action bar.
    func pinnedBar() -> some View { modifier(PinnedBar()) }
}
