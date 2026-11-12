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
            HeatLockScreenView(attributes: context.attributes, state: context.state, stale: context.isStale)
                .activityBackgroundTint(Color(terpyHex: 0x141018).opacity(0.82))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state
            let tint = Color(terpyHex: s.profileColorHex)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HeatRing(progress: s.progress, color: tint, phase: s.phase)
                        .frame(width: 52, height: 52)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(s.tempF)°").font(.title2.weight(.bold)).monospacedDigit()
                        Text("of \(s.targetF)°F").font(.caption2).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(s.spokenTemperature)
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(s.phaseLabel).font(.headline)
                        HStack(spacing: 4) {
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
                        .padding(.top, 4)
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
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                HeatRing(progress: state.progress, color: tint, phase: state.phase)
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(state.phaseLabel).font(.headline)
                        if let endsAt = state.endsAt, endsAt > Date() {
                            Text(timerInterval: Date()...endsAt, countsDown: true)
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(WidgetStyle.phaseColor(state.phase))
                        }
                    }
                    HStack(spacing: 5) {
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
                VStack(alignment: .trailing, spacing: 2) {
                    // Fixed size: Live Activities have a fixed height; the number shrinks rather than clips.
                    Text(verbatim: state.headline)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(state.isRunning ? "of \(state.targetF)°F" : "battery")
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
        .padding(14)
    }
}

/// Stop is always shown while a cycle runs (§12.1: one tap away). Boost only once heating.
struct HeatButtons: View {
    var state: TerpyActivityAttributes.ContentState

    var body: some View {
        if ["preheat", "ready", "active"].contains(state.phase) {
            HStack(spacing: 10) {
                Button(intent: StopHeatIntent()) {
                    Label("Stop", systemImage: "stop.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .tint(WidgetStyle.low)
                .accessibilityLabel("Stop heat")
                if state.phase == "active" || state.phase == "ready" {
                    Button(intent: BoostHeatIntent()) {
                        Label(state.boosts > 0 ? "Boost ×\(state.boosts)" : "Boost", systemImage: "bolt.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .tint(WidgetStyle.ember)
                    .accessibilityLabel(state.boosts > 0 ? "Boost, \(state.boosts) used" : "Boost")
                    .accessibilityHint("Adds the profile's boost temperature and time")
                }
            }
            .buttonStyle(.borderedProminent)
        } else if state.phase == "cooldown" {
            Text("Heater off · cooling down").font(.caption).foregroundStyle(.secondary)
        } else {
            Text(state.connected ? "Idle ·\(state.batteryPct.map { "\($0)%" } ?? "—") battery" : state.statusText)
                .font(.caption).foregroundStyle(.secondary)
        }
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
        if isRunning { return "\(tempF)°" }
        if let b = batteryPct { return "\(b)%" }
        return "—"
    }

    /// VoiceOver text for the temperature readout.
    var spokenTemperature: String {
        "\(tempF) degrees, target \(targetF) degrees Fahrenheit"
    }

    /// VoiceOver text for `headline` (temperature while running, battery when idle).
    var spokenHeadline: String {
        if isRunning { return "\(tempF) degrees Fahrenheit" }
        if let b = batteryPct { return "Battery \(b) percent" }
        return "No reading"
    }
}
