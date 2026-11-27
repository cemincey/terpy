import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// Heat Cycle / Session Live Activity + Dynamic Island (§5.5, §7.11): phase, temperature, progress
// ring, profile color, Stop and Boost. Stop/Boost are `LiveActivityIntent`s that run in Terpy's
// process (Extensions/Shared/TerpyIntents.swift), so they reach the live BLE session.

struct HeatLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TerpyActivityAttributes.self) { context in
            let p = context.state.palette ?? WidgetStyle.palette
            Group {
                if p.usesPlate {
                    PlateHeatLockScreenView(attributes: context.attributes, state: context.state,
                                            stale: context.isStale, style: WidgetInstrumentStyle(palette: p))
                } else {
                    HeatLockScreenView(attributes: context.attributes, state: context.state, stale: context.isStale)
                }
            }
            .activityBackgroundTint(p.usesPlate ? Color(terpyHex: p.background) : WidgetStyle.activityTint)
            .activitySystemActionForegroundColor(p.usesPlate ? Color(terpyHex: p.text) : .white)
        } dynamicIsland: { context in
            let s = context.state
            let p = s.palette ?? WidgetStyle.palette
            if p.usesPlate { return plateHeatIsland(context, palette: p) }
            let tint = Color(terpyHex: s.profileColorHex)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HeatRing(progress: s.progress, color: tint, phase: s.phase)
                        .frame(width: 52, height: 52)
                        .padding(.leading, Space.xs)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: Space.xs) {
                        Text(WidgetTemp.degrees(s.tempF, celsius: s.celsius)).font(.title2.weight(.bold)).monospacedDigit()
                        Text("of \(WidgetTemp.full(s.targetF, celsius: s.celsius))").font(.caption2).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(s.spokenTemperature)
                    .padding(.trailing, Space.xs)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: Space.xs) {
                        Text(s.phaseLabel).font(.headline)
                        HStack(spacing: Space.xs) {
                            Circle().fill(tint).frame(width: 7, height: 7).accessibilityHidden(true)
                            Text(s.profileName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            if let endsAt = s.endsAt, endsAt > Date() {
                                Text(timerInterval: Date()...endsAt, countsDown: true)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: 44)
                            }
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HeatButtons(state: s)
                        .padding(.top, Space.xs)
                }
            } compactLeading: {
                HeatRing(progress: s.progress, color: tint, phase: s.phase, lineWidth: 3)
                    .frame(width: 20, height: 20)
            } compactTrailing: {
                Text(verbatim: s.headline)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(s.isRunning ? WidgetStyle.phaseColor(s.phase) : .white)
                    .accessibilityLabel(s.spokenHeadline)
            } minimal: {
                HeatRing(progress: s.progress, color: tint, phase: s.phase, lineWidth: 3)
                    .frame(width: 20, height: 20)
            }
            .keylineTint(tint)
        }
    }
}

struct HeatLockScreenView: View {
    var attributes: TerpyActivityAttributes
    var state: TerpyActivityAttributes.ContentState
    var stale: Bool

    var body: some View {
        let tint = Color(terpyHex: state.profileColorHex)
        VStack(spacing: Space.s) {
            HStack(spacing: Space.m) {
                HeatRing(progress: state.progress, color: tint, phase: state.phase)
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: Space.xs) {
                        Text(state.phaseLabel).font(.headline)
                        if let endsAt = state.endsAt, endsAt > Date() {
                            Text(timerInterval: Date()...endsAt, countsDown: true)
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(WidgetStyle.phaseColor(state.phase))
                        }
                    }
                    HStack(spacing: Space.xs) {
                        Circle().fill(tint).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(state.profileName).font(.subheadline).lineLimit(1)
                        Text("· \(attributes.deviceName)").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if stale || !state.connected {
                        Text(state.connected ? "Waiting for an update…" : state.statusText)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: Space.xs) {
                    // Fixed size: Live Activities have a fixed height; the number shrinks rather than clips.
                    Text(verbatim: state.headline)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(state.isRunning ? "of \(WidgetTemp.full(state.targetF, celsius: state.celsius))" : "battery")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(state.isRunning ? state.spokenTemperature : state.spokenHeadline)
            }
            if state.isRunning {
                HeatButtons(state: state)
            }
        }
        .foregroundStyle(.white)
        .padding(Space.m)
    }
}

/// Stop is always shown while a cycle runs (§12.1: one tap away). Boost only once heating.
///
/// Stop is the dominant control: it takes all the spare width, is the larger size and carries the
/// destructive tint. Boost sits beside it as the smaller, secondary button. Both labels use the colour
/// with the better contrast on their fill (`WidgetStyle.label(onHex:)`), never a fixed white. Neither
/// intent starts heat: Stop stops, Boost only acts on a cycle that is already running.
struct HeatButtons: View {
    var state: TerpyActivityAttributes.ContentState

    var body: some View {
        if ["preheat", "ready", "active"].contains(state.phase) {
            HStack(spacing: Space.s) {
                stopButton
                if state.phase == "active" || state.phase == "ready" { boostButton }
            }
        } else if state.phase == "cooldown" {
            Text("Heater off · cooling down").font(.caption).foregroundStyle(.secondary)
        } else {
            Text(state.connected ? "Idle · \(state.batteryPct.map { "\($0)%" } ?? "—") battery" : state.statusText)
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var stopButton: some View {
        Button(intent: StopHeatIntent()) {
            Label("Stop", systemImage: "stop.fill")
                .font(.headline.weight(.bold))
                .foregroundStyle(WidgetStyle.label(onHex: WidgetStyle.lowHex))
                .frame(maxWidth: .infinity, minHeight: 32)   // space-ok: tap target height
        }
        .buttonStyle(.borderedProminent)
        .tint(WidgetStyle.low)
        .controlSize(.large)
        .layoutPriority(2)
        .accessibilityLabel("Stop heat")
    }

    private var boostButton: some View {
        Button(intent: BoostHeatIntent()) {
            Label(state.boosts > 0 ? "Boost ×\(state.boosts)" : "Boost", systemImage: "bolt.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WidgetStyle.label(onHex: WidgetStyle.palette.accent))
                .lineLimit(1)
                .frame(minHeight: 24)   // space-ok: tap target height
        }
        .buttonStyle(.borderedProminent)
        .tint(WidgetStyle.ember)
        .controlSize(.regular)
        .layoutPriority(1)
        .accessibilityLabel(state.boosts > 0 ? "Boost, \(state.boosts) used" : "Boost")
        .accessibilityHint("Adds the profile's boost temperature and time")
    }
}

struct HeatRing: View {
    var progress: Double
    var color: Color
    var phase: String
    var lineWidth: CGFloat = 5

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if lineWidth > 3 {
                Image(systemName: phase == "cooldown" ? "snowflake" : "flame.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(WidgetStyle.phaseColor(phase))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cycle progress")
        .accessibilityValue("\(Int((min(max(progress, 0), 1) * 100).rounded())) percent")
    }
}

extension TerpyActivityAttributes.ContentState {
    /// Temperature while running, battery when idle.
    var headline: String {
        if isRunning { return WidgetTemp.degrees(tempF, celsius: celsius) }
        if let b = batteryPct { return "\(b)%" }
        return "—"
    }

    /// VoiceOver text for the temperature readout.
    var spokenTemperature: String {
        "\(WidgetTemp.value(tempF, celsius: celsius)) degrees, target \(WidgetTemp.value(targetF, celsius: celsius)) degrees \(WidgetTemp.unitWord(celsius: celsius))"
    }

    /// VoiceOver text for `headline` (temperature while running, battery when idle).
    var spokenHeadline: String {
        if isRunning { return "\(WidgetTemp.value(tempF, celsius: celsius)) degrees \(WidgetTemp.unitWord(celsius: celsius))" }
        if let b = batteryPct { return "Battery \(b) percent" }
        return "No reading"
    }
}

private struct PlateHeatLockScreenView: View {
    var attributes: TerpyActivityAttributes
    var state: TerpyActivityAttributes.ContentState
    var stale: Bool
    var style: WidgetInstrumentStyle

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text(state.phaseLabel).font(WidgetInstrumentStyle.mono(.headline, weight: .semibold))
                Spacer(minLength: 0)
                Text(state.headline).font(WidgetInstrumentStyle.mono(.title2, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityLabel(state.spokenHeadline)
            }
            HStack(spacing: Space.xs) {
                WidgetPlateSwatch(hex: state.profileColorHex, style: style)
                Text(state.profileName).lineLimit(1)
                Text("· \(attributes.deviceName)").lineLimit(1)
                Spacer(minLength: 0)
                if let endsAt = state.endsAt, endsAt > Date() {
                    Text(timerInterval: Date()...endsAt, countsDown: true).monospacedDigit()
                        .frame(maxWidth: 60) // space-ok: countdown width, not a tap target
                }
            }
            .font(WidgetInstrumentStyle.mono(.caption))
            .foregroundStyle(style.secondary)
            if state.isRunning {
                WidgetPlateMeter(progress: state.progress, style: style, cells: 16)
                    .accessibilityLabel("Cycle progress")
                Text("Target \(WidgetTemp.full(state.targetF, celsius: state.celsius))")
                    .font(WidgetInstrumentStyle.mono(.caption2)).foregroundStyle(style.secondary)
            }
            if stale || !state.connected {
                Text(state.connected ? "Waiting for an update…" : state.statusText)
                    .font(WidgetInstrumentStyle.mono(.caption)).foregroundStyle(style.secondary)
            }
            WidgetPlateHeatButtons(state: state, style: style)
        }
        .foregroundStyle(style.ink)
        .padding(Space.m)
        .overlay { WidgetPlateFrame().stroke(style.ink.opacity(0.48), lineWidth: 1).padding(Space.xs) }
    }
}

@MainActor
private func plateHeatIsland(_ context: ActivityViewContext<TerpyActivityAttributes>, palette: WidgetPalette) -> DynamicIsland {
    let s = context.state
    let style = WidgetInstrumentStyle(palette: palette).island
    return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
            Text(s.phaseLabel).font(WidgetInstrumentStyle.mono(.caption, weight: .semibold))
                .foregroundStyle(style.ink)
        }
        DynamicIslandExpandedRegion(.trailing) {
            Text(s.headline).font(WidgetInstrumentStyle.mono(.headline, weight: .semibold))
                .foregroundStyle(style.ink).accessibilityLabel(s.spokenHeadline)
        }
        DynamicIslandExpandedRegion(.center) {
            HStack(spacing: Space.xs) {
                WidgetPlateSwatch(hex: s.profileColorHex, style: style)
                Text(s.profileName).font(WidgetInstrumentStyle.mono(.caption)).lineLimit(1)
                    .foregroundStyle(style.ink)
            }
        }
        DynamicIslandExpandedRegion(.bottom) {
            VStack(spacing: Space.s) {
                WidgetPlateMeter(progress: s.progress, style: style, cells: 16)
                    .accessibilityLabel("Cycle progress")
                WidgetPlateHeatButtons(state: s, style: style)
            }
        }
    } compactLeading: {
        WidgetPlateMeter(progress: s.progress, style: style, cells: 4).frame(width: 24)
            .accessibilityLabel("Cycle progress")
    } compactTrailing: {
        Text(s.headline).font(WidgetInstrumentStyle.mono(.caption, weight: .semibold))
            .foregroundStyle(style.ink).accessibilityLabel(s.spokenHeadline)
    } minimal: {
        Text(s.headline).font(WidgetInstrumentStyle.mono(.caption2, weight: .semibold))
            .foregroundStyle(style.ink).accessibilityLabel(s.spokenHeadline)
    }
    .keylineTint(style.ink)
}
