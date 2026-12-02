import SwiftUI
import TerpyKit

/// "Cycle complete" moment (N3 §4.1): a recap card on Home and Heat while the app is active.
/// Built from TerpyKit `CycleRecap`. Information only (a solo cycle never pays XP or Terps),
/// neutral wording, no totals for the day. `HeatStore` dismisses it after 8 s; one tap anywhere
/// on it (or its close button) dismisses it now. It sits inline in the screen, never over the
/// dial or the Stop control, and `HeatStore` clears it the moment a new cycle starts.
struct CycleRecapCard: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicType
    let recap: CycleRecap
    var useCelsius: Bool
    var onDismiss: () -> Void

    var body: some View {
        let p = theme.palette
        let ax = dynamicType.isAccessibilitySize
        TCard(compact: true) {
            HStack(alignment: .center, spacing: Space.m) {
                Image(systemName: "checkmark.circle.fill")
                    .font(theme.type.headline.weight(theme.symbolWeight))
                    .foregroundStyle(p.accentText)
                    .accessibilityHidden(true)
                Text("Cycle recap")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(theme.type.caption.weight(.bold))
                        .foregroundStyle(p.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TTapStyle())
                .accessibilityLabel("Dismiss recap")
            }
            let rows = Self.rows(recap, celsius: useCelsius)
            if ax {
                VStack(alignment: .leading, spacing: Space.s) {
                    ForEach(rows, id: \.label) { row in stat(row.value, row.label, leading: true) }
                }
            } else {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(rows, id: \.label) { row in stat(row.value, row.label, leading: false) }
                }
            }
            if let line = Self.analysisLine(recap) {
                Text(line)
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let line = recap.newBestLine {
                Label(line, systemImage: "star.fill")
                    .font(theme.type.callout.weight(.semibold))
                    .foregroundStyle(p.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onDismiss() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Self.spoken(recap, celsius: useCelsius))
        .accessibilityHint("Dismisses on its own in a few seconds")
        .accessibilityAction(named: "Dismiss") { onDismiss() }
        .accessibilityIdentifier("heat.recap")
        .environment(\.screenMode, .ritual)
    }

    private func stat(_ value: String, _ label: String, leading: Bool) -> some View {
        let p = theme.palette
        return VStack(alignment: leading ? .leading : .center, spacing: Space.xs) {
            Text(value)
                .font(theme.type.numeralsSmall)
                .foregroundStyle(p.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
                .multilineTextAlignment(leading ? .leading : .center)
        }
        .frame(maxWidth: leading ? nil : .infinity, alignment: leading ? .leading : .center)
    }

    struct Row {
        var label: String
        var value: String
    }

    /// Card rows in the owner's units (TerpyKit's own `rows` are °F only).
    static func rows(_ r: CycleRecap, celsius: Bool) -> [Row] {
        var out: [Row] = [
            Row(label: "At temperature", value: CycleRecap.clock(r.timeAtTempS)),
            Row(label: "Peak", value: temp(r.peakTempF, celsius: celsius)),
            Row(label: "Pulls", value: "\(r.pulls)"),
        ]
        if let s = r.steadinessPct { out.append(Row(label: "Steadiness", value: "\(Int(s.rounded()))%")) }
        return out
    }

    static func temp(_ f: Double, celsius: Bool) -> String {
        celsius ? "\(Int(Temperature.fToC(f).rounded())) °C" : "\(Int(f.rounded())) °F"
    }

    /// "Heat-up 0:32 · Chamber health B (estimate)"; health only once there are enough earlier cycles.
    static func analysisLine(_ r: CycleRecap) -> String? {
        guard let a = r.analysis else { return nil }
        var parts: [String] = []
        if let h = a.heatUpS { parts.append("Heat-up \(CycleRecap.clock(h))") }
        if a.health.isGraded { parts.append("Chamber health \(a.health.shortText)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func spoken(_ r: CycleRecap, celsius: Bool) -> String {
        let s = Int(r.timeAtTempS.rounded())
        var parts: [String] = ["Cycle recap",
                               "\(s / 60) minutes \(s % 60) seconds at temperature",
                               "peak \(temp(r.peakTempF, celsius: celsius).replacingOccurrences(of: "°", with: "degrees "))",
                               "\(r.pulls) pull\(r.pulls == 1 ? "" : "s")"]
        if let st = r.steadinessPct { parts.append("steadiness \(Int(st.rounded())) percent") }
        if let extra = analysisLine(r) { parts.append(extra) }
        if let line = r.newBestLine { parts.append(line) }
        return parts.joined(separator: ", ")
    }
}

/// Hosts the recap card where a screen shows it. `HeatStore` clears the recap after a few seconds; under
/// VoiceOver that is too quick to read, so the slot keeps the last recap on screen until the owner
/// dismisses it (or a new cycle starts). Without VoiceOver it behaves exactly as before.
struct CycleRecapSlot: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    var live: CycleRecap?
    var running: Bool
    var useCelsius: Bool
    var onDismiss: () -> Void
    @State private var held: CycleRecap?

    var body: some View {
        let shown: CycleRecap? = running ? nil : (live ?? (voiceOver ? held : nil))
        Group {
            if let recap = shown {
                CycleRecapCard(recap: recap, useCelsius: useCelsius) {
                    held = nil
                    onDismiss()
                }
                .transition(theme.featureTransition(.move(edge: .top).combined(with: .opacity)))
            }
        }
        .onChange(of: live) { _, new in if let new { held = new } }
        .onChange(of: running) { _, now in if now { held = nil } }
        .onAppear { held = live }
    }
}
