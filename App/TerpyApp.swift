import SwiftUI
import UIKit
import TerpyKit

@main
struct TerpyApp: App {
    @State private var model: AppModel

    init() {
        TerpyFonts.register()
        let model = AppModel()
        if model.screenshotMode { UIView.setAnimationsEnabled(false) }
        BackgroundServices.install(model)   // M9: widgets, Live Activities, background log, intents
        M8Services.install(model)   // M8: clock sync, battery/care notices, reminders, auto-backup
        let lighting = model.device.lighting   // M6: start the lighting store so per-phase lighting follows heat on any tab
        // R7: a library profile's lightingPresetId loads when its slot becomes active.
        lighting.profilePresetID = { slot in ProfilesHub.store(for: model).boundProfile(slot: slot)?.lightingPresetId }
        // R16: a direct edit on Dab keeps the library profile bound to that slot in step.
        model.device.rampIsRunning = { ProfilesHub.ramps(for: model).active != nil }
        model.device.onSlotValuesWritten = { slot, tempF, seconds in
            let store = ProfilesHub.store(for: model)
            guard var p = store.boundProfile(slot: slot) else { return }
            if let tempF { p.tempF = tempF }
            if let seconds { p.timeS = seconds }
            _ = store.save(p)
        }
        _model = State(initialValue: model)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
    }
}

/// Resolves the active `Theme` from the app model plus system accessibility settings and
/// injects it for every view below. Theme switches crossfade.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let forced = model.forcedScheme
        let ctx = ThemeContext(
            dark: (forced ?? systemScheme) == .dark,
            dynamicType: dynamicType,
            reduceTransparency: reduceTransparency || model.reduceTransparencyOverride,
            increaseContrast: contrast == .increased,
            reduceMotion: reduceMotion || model.reduceMotionOverride || model.screenshotMode,
            cosmetics: CosmeticResolver.themeCosmetics(ProgressionHub.store(for: model)),   // §5.4 equipped accent / dial skin / win effect
            variant: model.themeVariant
        )
        let theme = model.plateEnginePreview
            ? Theme.opus(id: model.themeID, ctx, palette: Theme.opusPalette(for: ctx))
            : Theme.make(model.themeID, ctx)
        ZStack {
            if model.contrastProbe {
                AlchemyContrastProbe()
            } else if model.showPrimitives {
                NavigationStack {
                    PrimitivesPreviewScreen()
                }
                .transition(theme.revealTransition)
            } else if model.hasOnboarded {
                ShellView()
                    .transition(theme.revealTransition)
            } else {
                OnboardingView()
                    .transition(theme.revealTransition)
            }
        }
        .id(model.themeID)                       // rebuild under the new theme…
        .transition(theme.revealTransition)      // …and crossfade it in (a dither-dissolve for the plate theme)
        .animation(theme.motion.crossfade, value: model.themeID)
        .animation(theme.motion.crossfade, value: model.hasOnboarded)
        .onOpenURL { url in
            // terpy://ramp?d=… → import preview on the Ramp tab (never saves, arms or heats).
            guard url.scheme?.lowercased() == RampShare.scheme, url.host?.lowercased() == RampShare.host else { return }
            model.pendingRampImport = String(url.absoluteString.prefix(RampShare.maxTextChars + 1))
            if model.hasOnboarded { model.selectedTab = .ramp }
        }
        .overlay { PreheatConfirmOverlay() }     // M9: "Preheat in Terpy" confirmation (§12.1)
        .environment(\.theme, theme)
        .overlay {
            // Static scanlines + grain (themes with a `crt` token). Never takes touches; off when the owner
            // switches it off, and CRTOverlay itself is empty under Increase Contrast.
            if model.crtEnabled { CRTOverlay(mode: model.screenMode).environment(\.theme, theme) }
        }
        .font(theme.type.body)
        .tint(theme.palette.accentText)
        .preferredColorScheme(forced)
        .onChange(of: theme.widget, initial: true) { _, palette in
            BackgroundServices.shared?.updateWidgetPalette(palette)
        }
        .background(theme.palette.background.ignoresSafeArea())
        .onChange(of: scenePhase) { _, phase in
            // Foreground: reconnect now with backoff. Background: pending connect only (§4, §5.3).
            model.scenePhaseChanged(active: phase == .active)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // N4/N5: every activation rolls the day, week and streak (idempotent within a local day).
            if phase == .active, !model.screenshotMode { RewardsHub.coordinator(for: model).appOpened() }
        }
    }
}

/// Standard screen scaffold: themed backdrop, scrolling content, themed header.
struct TScreen<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var id: String
    var title: String?
    var subtitle: String?
    var showsNavBar = false
    /// Adds the Settings gear to the header (the five tab roots).
    var showsGear = false
    /// Ritual (expressive: Home, onboarding, moments, empty states) or Laboratory (working screens).
    /// Read by themes that care (plates' double rule, CRT strength); the original five ignore it.
    var mode: ScreenMode = .laboratory
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.space.blockGap) {
                if let title {
                    HStack(alignment: .top, spacing: theme.space.rowGap) {
                        TScreenHeader(title: title, subtitle: subtitle)
                        if showsGear { SettingsGearButton() }
                    }
                    .padding(.bottom, theme.space.captionGap)
                }
                content()
            }
            .padding(.horizontal, theme.space.margin)
            .padding(.top, Space.s)
            .padding(.bottom, Space.xxl)
        }
        .scrollIndicators(.hidden)
        .clearsTabBar()
        .background {
            ZStack {
                ThemedBackdrop(animated: !model.screenshotMode)
                // R15: the room changes with the session (idle → heat → ready → pull → cool).
                SessionGlow(mood: SessionMood.read(phase: model.deviceAvailable ? model.device.phase : .idle,
                                                   draw: model.device.heat.drawLevel,
                                                   drawing: model.device.heat.isDrawing),
                            animated: !model.screenshotMode)
                // R15: one burst across the whole screen the moment the chamber is ready.
                ReadyBurst(moment: model.device.heat.readyMoment, animated: !model.screenshotMode)
            }
            .ignoresSafeArea()
        }
        .toolbar(showsNavBar ? .visible : .hidden, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .accessibilityIdentifier("screen.\(id)")
        .environment(\.screenMode, mode)
        .onAppear { model.screenMode = mode }
    }
}
