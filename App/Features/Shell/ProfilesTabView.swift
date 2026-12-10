import SwiftUI

/// The three workbenches on the Profiles tab. Raw values are stored, so keep them stable.
enum ProfilesSegment: String, CaseIterable, Identifiable, Hashable, Sendable {
    case heat, ramp, lights

    var id: String { rawValue }

    var title: String {
        switch self {
        case .heat: "Heat"
        case .ramp: "Ramp"
        case .lights: "Lights"
        }
    }

    /// The segment a shell route asks for: the legacy `ramp` / `lights` routes (deep links, the
    /// screenshot harness) open their own segment; any other route keeps the current one.
    static func forRoute(_ tab: AppTab) -> ProfilesSegment? {
        switch tab {
        case .ramp: return ProfilesSegment.ramp
        case .lights: return ProfilesSegment.lights
        default: return nil
        }
    }
}

extension EnvironmentValues {
    /// True when a workbench is shown as the Profiles tab root (under the pinned segment control)
    /// rather than pushed. `ProfilesView` reads it to show the gear instead of a back bar.
    @Entry var profilesTabRoot: Bool = false
}

/// Profiles tab root: one pinned Heat | Ramp | Lights control that swaps the existing workbenches
/// in place (no push). Each workbench keeps its own `TScreen` (title, gear, tab-bar clearance); this
/// container adds only the control. Nothing here writes to the device or starts heat.
struct ProfilesTabView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var segment: ProfilesSegment
    /// Off in the screenshot harness, which never persists anything.
    private let remembers: Bool

    static let storageKey = "terpy.profilesSegment"

    /// - Parameters:
    ///   - route: the shell's selected route; `ramp` / `lights` pick their segment.
    ///   - importPending: a `terpy://ramp` import is waiting, so the Ramp segment must show it.
    ///   - remembers: read and write the last segment (false under `-screenshotMode`).
    init(route: AppTab, importPending: Bool, remembers: Bool) {
        self.remembers = remembers
        var initial = ProfilesSegment.heat
        if remembers, let raw = UserDefaults.standard.string(forKey: Self.storageKey),
           let saved = ProfilesSegment(rawValue: raw) {
            initial = saved
        }
        if let routed = ProfilesSegment.forRoute(route) { initial = routed }
        if importPending { initial = .ramp }
        _segment = State(initialValue: initial)
    }

    var body: some View {
        content
            .environment(\.profilesTabRoot, true)
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .task { ProfilesHub.start(model) }
            .onChange(of: model.selectedTab) { _, tab in
                if let routed = ProfilesSegment.forRoute(tab) { segment = routed }
            }
            .onChange(of: model.pendingRampImport != nil) { _, pending in
                if pending { segment = .ramp }
            }
            .onChange(of: segment) { _, value in
                if remembers { UserDefaults.standard.set(value.rawValue, forKey: Self.storageKey) }
                // Once the owner picks a segment, the legacy route has done its job: show the tab itself.
                if model.selectedTab == .ramp || model.selectedTab == .lights {
                    model.selectedTab = .studio
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch segment {
        case .heat: ProfilesView()
        case .ramp: RampView()
        case .lights: LightsView()
        }
    }

    /// Pinned above the scrolling workbench. Capped like the rest of the pinned chrome so the control
    /// stays one compact row instead of stacking three tall segments over the content.
    private var header: some View {
        TSegmented(ProfilesSegment.allCases, selection: $segment, groupLabel: "Profiles section") { $0.title }
            .accessibilityIdentifier("profiles.segment")
            .environment(\.theme, theme.cappingDynamicType(at: .xxLarge))
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.horizontal, theme.space.margin)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.s)
            .background {
                theme.palette.background
                    .ignoresSafeArea(edges: .top)
            }
    }
}
