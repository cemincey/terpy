import SwiftUI
import TerpyKit

/// "Cycle complete" moment (N3 §4.1): a recap card on Home and Heat while the app is active.
/// Built from TerpyKit `CycleRecap`. Information only (a solo cycle never pays XP or Terps),
/// neutral wording, no totals for the day.
///
/// R8: the card no longer disappears after 8 s. It stays until the owner dismisses it or the next
/// cycle ends, and it carries one prescriptive line plus a reviewed "Tune" action. Nothing is
/// written to the device without the owner going through the normal profile flow.
struct CycleRecapCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicType
    let recap: CycleRecap
    var useCelsius: Bool
    var onDismiss: () -> Void
    @State private var edit = false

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
            if let advice = recap.advice {
                Rectangle().fill(p.track).frame(height: 1)
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(AdviceText.headline(advice, celsius: useCelsius))
                        .font(theme.type.callout.weight(.semibold))
                        .foregroundStyle(p.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(AdviceText.detail(advice, celsius: useCelsius))
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if advice.fromDeviceButton {
                        Label("Captured from the device button", systemImage: "button.horizontal.top.press")
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                    }
                    if let suggestion = advice.suggestion {
                        TButton(AdviceText.suggestionLabel(suggestion, celsius: useCelsius),
                                systemImage: "slider.horizontal.3", kind: .secondary, fullWidth: true) {
                            edit = true
                        }
                        .accessibilityIdentifier("recap.tune")
                    }
                }
            }
            if let line = recap.newBestLine {
                Label(line, systemImage: "star.fill")
                    .font(theme.type.callout.weight(.semibold))
                    .foregroundStyle(p.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let coach = coachLine {
                Label(coach, systemImage: "figure.cooldown")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Coach: \(coach)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Dismiss") { onDismiss() }
        .accessibilityIdentifier("heat.recap")
        .environment(\.screenMode, .ritual)
        .tSheet(isPresented: $edit, title: "Tune \(model.device.activeProfile.name)", scrolls: true) {
            SlotQuickEditView(initialTempF: proposedTempF, initialTimeS: proposedTimeS) { edit = false }
        }
    }

    private var proposedTempF: Double? {
        guard let s = recap.advice?.suggestion, s.isTemperature else { return nil }
        return Double(model.device.activeProfile.tempF) + s.signedDelta
    }

    private var proposedTimeS: Double? {
        guard let s = recap.advice?.suggestion, !s.isTemperature else { return nil }
        return Double(model.device.activeProfile.seconds) + s.signedDelta
    }

    /// R15 M3: the multi-cycle coach, kept to one line here. Needs a few cycles before it speaks.
    private var coachLine: String? {
        let report = CoachReport.make(from: M8Hub.stats(model).records)
        guard report.cycles >= 3 else { return nil }
        return report.headline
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

    /// A temperature *difference*: 20 °F of headroom is 11 °C, not 20 °C.
    static func tempDelta(_ f: Double, celsius: Bool) -> String {
        celsius ? "\(Int((f * 5 / 9).rounded())) °C" : "\(Int(f.rounded())) °F"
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
        if let advice = r.advice {
            parts.append(AdviceText.headline(advice, celsius: celsius))
            parts.append(AdviceText.detail(advice, celsius: celsius))
        }
        if let line = r.newBestLine { parts.append(line) }
        return parts.joined(separator: ", ")
    }
}

/// The words for `CycleAdvice` (R8), kept in one place so the recap, the live briefing and the
/// profile advisor all say the same thing.
enum AdviceText {
    static func headline(_ a: CycleAdvice, celsius: Bool) -> String {
        switch a.kind {
        case .noDraw:
            "No pulls detected"
        case .earlyPull:
            "First pull \(Int((a.secondsEarly ?? 0).rounded())) s before Ready"
        case .hotPeak:
            "Peak ran \(CycleRecapCard.tempDelta(a.degreesHot ?? 0, celsius: celsius)) hot"
        case .shortCycle:
            "Stopped \(Int((a.secondsShort ?? 0).rounded())) s early"
        case .spikyDraw:
            "Unsteady pulls"
        case .chamberCare:
            "Chamber health \(a.healthGrade ?? "C")"
        case .steady:
            "Steady cycle"
        }
    }

    static func detail(_ a: CycleAdvice, celsius: Bool) -> String {
        switch a.kind {
        case .noDraw:
            "The draw sensor gave nothing to score this cycle. Try a slower, firmer pull; if it keeps happening, check the sensor."
        case .earlyPull:
            "Wait for Ready, then draw. Early pulls run cooler and score lower."
        case .hotPeak:
            "Drop the target \(CycleRecapCard.tempDelta(CycleAdvice.tempStepF, celsius: celsius)); peak temperature is what scorches the terpenes."
        case .shortCycle:
            "You stopped with time left. A shorter stored time matches how you actually dab."
        case .spikyDraw:
            "Ease into the first second of each pull. Speed spikes cost smoothness."
        case .chamberCare:
            "Warm-swab the chamber, then compare the next heat-up."
        case .steady:
            "Same settings next time. Nothing to change."
        }
    }

    /// Short line for the live briefing while the next cycle heats.
    static func tip(_ a: CycleAdvice) -> String {
        switch a.kind {
        case .noDraw: "No pull signal last time — check the sensor."
        case .earlyPull: "Wait for Ready; your first pull came early last time."
        case .hotPeak: "Last peak ran hot — mind the target."
        case .shortCycle: "You stopped early last time; the timer is longer than your dab."
        case .spikyDraw: "Ease into the draw; steadier scores better."
        case .chamberCare: "Chamber health is down — warm-swab when you're done."
        case .steady: "Last cycle was steady. Repeat it."
        }
    }

    static func suggestionLabel(_ s: CycleAdvice.Suggestion, celsius: Bool) -> String {
        let unit = s.isTemperature ? (celsius ? "°C" : "°F") : "s"
        let d = s.signedDelta
        let amount: String = s.isTemperature
            ? CycleRecapCard.tempDelta(abs(d), celsius: celsius).replacingOccurrences(of: " °C", with: "").replacingOccurrences(of: " °F", with: "")
            : "\(Int(abs(d).rounded()))"
        let sign = d < 0 ? "−" : "+"
        return "Tune: \(sign)\(amount)\(s.isTemperature ? "" : " ")\(unit)"
    }
}

/// Hosts the recap card where a screen shows it. R8: `HeatStore` keeps the recap until the owner
/// dismisses it or the next cycle ends, so it no longer needs a VoiceOver-only held copy.
struct CycleRecapSlot: View {
    @Environment(\.theme) private var theme
    var live: CycleRecap?
    var running: Bool
    var useCelsius: Bool
    var onDismiss: () -> Void

    var body: some View {
        Group {
            if let recap = live, !running {
                CycleRecapCard(recap: recap, useCelsius: useCelsius, onDismiss: onDismiss)
                    .transition(theme.featureTransition(.move(edge: .top).combined(with: .opacity)))
            }
        }
    }
}
