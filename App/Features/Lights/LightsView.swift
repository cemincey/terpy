import SwiftUI
import TerpyKit

/// Lights (§7.7, M6; redesigned R7). The lantern is the hero: its colour as the device reports it, the
/// On/Off switch and brightness. Under it the colour control. Everything else is a collapsed section
/// in a fixed order: Looks, Motion, Auto-off and sunset fade, Per-phase lighting, Presets, Last writes.
/// Every device change goes through `LightingStore` → TerpyKit's `LanternService`. Works in Demo mode.
struct LightsView: View {
    @Environment(AppModel.self) private var model
    @State private var expanded: Set<LightsSection> = []
    /// The section whose control wrote last, so its result shows there.
    @State private var touched: LightsSection?

    var body: some View {
        let store = model.device.lighting
        TScreen(id: "lights", title: "Lights", subtitle: "Lantern", showsGear: true, mode: .laboratory) {
            LightsConnectionBanner(store: store)
            LanternHero(store: store) { expanded.insert(.writes) }
            ColorControlCard(store: store)
            LightsDisclosure(section: .looks, summary: store.lookID.flatMap { id in LightingLook.builtIns.first { $0.id == id }?.name },
                             expanded: $expanded) {
                LightsLooksContent(store: store, touched: $touched)
            }
            LightsDisclosure(section: .motion, summary: LightsMotionContent.summary(store), expanded: $expanded) {
                LightsMotionContent(store: store, touched: $touched)
            }
            LightsDisclosure(section: .autoOff, summary: LightsAutoOffContent.summary(store), expanded: $expanded) {
                LightsAutoOffContent(store: store, touched: $touched)
            }
            LightsDisclosure(section: .phases, summary: LightsPhaseContent.summary(store), expanded: $expanded) {
                LightsPhaseContent(store: store, touched: $touched)
            }
            LightsDisclosure(section: .presets, summary: LightsPresetsContent.summary(store), expanded: $expanded) {
                LightsPresetsContent(store: store, touched: $touched)
            }
            LightsDisclosure(section: .writes, summary: LightsWritesContent.summary(store), expanded: $expanded) {
                LightsWritesContent(store: store)
            }
        }
        .task { store.refresh() }   // the lantern may have been changed with the device's own button
    }
}

/// Honest connection states above the hero: nothing connected, a Demo device, or nothing at all.
/// N1 U5: the same way back Home offers (Retry / Demo).
struct LightsConnectionBanner: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var store: LightingStore

    var body: some View {
        let dev = model.device
        if !model.deviceAvailable {
            TCard(compact: true) {
                Label("Not connected", systemImage: "wifi.slash")
                    .font(theme.type.headline)
                    .foregroundStyle(theme.palette.textPrimary)
                if case .device(_) = dev.source {
                    Text(dev.link.detail ?? "Wake your \(dev.deviceName) with a button press; Terpy connects when it's in range.")
                        .font(theme.type.callout)
                        .foregroundStyle(theme.palette.textSecondary)
                    if dev.link != .keyMissing {
                        TButton("Retry connection", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true) { dev.retry() }
                    }
                } else {
                    Text("No device is connected, so there is no lantern to show. Connect your Puffco, or try Demo mode to see how this screen works.")
                        .font(theme.type.callout)
                        .foregroundStyle(theme.palette.textSecondary)
                }
                if !model.demoMode {
                    TButton("Try Demo mode", systemImage: "play.circle", fullWidth: true) { model.setDemoMode(true) }
                } else if dev.link.detail != nil {
                    TButton("Restart Demo", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true) { dev.retry() }
                }
            }
        } else if dev.isDemo {
            Label("Demo mode: a virtual Proxy. Nothing here reaches a real lantern.", systemImage: "play.circle")
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("lights.demoBanner")
        } else {
            Label("\(store.deviceLabel) · \(store.isProxy ? "Proxy lighting" : "Legacy lighting")", systemImage: "cpu")
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
