import SwiftUI
import TerpyKit

/// Weekly wheel (§6.4): one free spin per ISO week, eight visible segments of Terps and one capsule,
/// each slice sized by its real chance. The spin is decided and booked first; the wheel then turns to
/// that segment. Reduce Motion: the wheel jumps to the result.
struct PrizeWheelView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var rotation: Double = 0
    @State private var shown: WheelShown? = nil
    @State private var spinning = false
    @State private var heldBalance: Int? = nil
    @State private var error: String? = nil
    @State private var showOdds = false

    struct WheelShown: Equatable, Sendable {
        var id: UInt64
        var outcome: WheelOutcome
        var animate: Bool
    }

    var body: some View {
        let economy = EconomyHub.store(for: model)
        let segments = economy.config.wheel.segments
        TScreen(id: "house.wheel", title: "Weekly wheel", subtitle: "One free spin each week", showsNavBar: true, mode: .laboratory) {
            if economy.houseEnabled {
                HouseBalanceLine(balance: heldBalance ?? economy.balance)
                WheelDisc(segments: segments, rotation: rotation, highlighted: spinning ? nil : shown?.outcome.segmentIndex)
                    .frame(maxWidth: .infinity)
                if let shown, !spinning {
                    WheelResultCard(outcome: shown.outcome)
                }
                spinButton(economy)
                if let error {
                    TNote(error, tone: .error) { self.error = nil }
                }
                TButton("Odds", systemImage: "list.number", fullWidth: true) { showOdds = true }
            } else {
                HouseOffNote()
            }
        }
        .onAppear { replayPending(EconomyHub.store(for: model)) }
        .task(id: shown?.id) { await play(segments: EconomyHub.store(for: model).config.wheel.segments) }
        .tSheet(isPresented: $showOdds, title: "Wheel odds") { HouseOddsContent(games: [.wheel]) }
    }

    @ViewBuilder
    private func spinButton(_ economy: EconomyStore) -> some View {
        if economy.wheelSpinAvailable {
            TButton("Spin", systemImage: "arrow.clockwise.circle.fill", kind: .primary, fullWidth: true) { spin(economy) }
                .disabled(spinning)
                .accessibilityIdentifier("house.wheel.spin")
        } else if !spinning {
            Label("This week's spin is used.", systemImage: "checkmark.circle")
                .font(theme.type.callout)
                .foregroundStyle(theme.palette.textSecondary)
        }
    }

    private func spin(_ economy: EconomyStore) {
        error = nil
        let before = economy.balance
        do {
            let result = try economy.spinWheel()
            heldBalance = before
            spinning = true
            shown = WheelShown(id: result.drawNumber, outcome: result.outcome, animate: true)
        } catch {
            self.error = HouseErrorText.message(error)
        }
    }

    private func replayPending(_ economy: EconomyStore) {
        guard shown == nil else { return }
        for pending in economy.pendingReveals.reversed() {
            if case .wheel(let outcome) = pending.payload {
                shown = WheelShown(id: pending.id, outcome: outcome, animate: false)
                return
            }
        }
    }

    private func play(segments: [EconomyConfig.WheelSegment]) async {
        guard let current = shown else { return }
        let target = WheelGeometry.restingRotation(for: current.outcome.segmentIndex, segments: segments)
        if current.animate && theme.motion.stepped == nil && !HouseFeedback.skipAnimation(theme) {
            // Four full turns, ending with the won segment under the pointer.
            let base = (rotation / 360).rounded(.down) * 360
            withAnimation(.timingCurve(0.15, 0.6, 0.2, 1, duration: 3.2)) {
                rotation = base + 4 * 360 + target
            }
            try? await Task.sleep(for: .milliseconds(3250))
            if Task.isCancelled { return }
        } else {
            rotation = target
        }
        spinning = false
        heldBalance = nil
        if let capsule = current.outcome.capsule { HouseFeedback.capsuleOpen(capsule.rarity) }
        EconomyHub.store(for: model).acknowledgeReveal(current.id)
        HouseFeedback.announce(WheelText.spoken(current.outcome, catalog: ProgressionHub.store(for: model).catalog))
    }
}

// MARK: - Geometry

enum WheelGeometry {
    /// Start and end angle (degrees, 0 = 12 o'clock, clockwise) of each segment, sized by weight.
    static func spans(_ segments: [EconomyConfig.WheelSegment]) -> [(start: Double, end: Double)] {
        let total = Double(Swift.max(1, segments.map(\.weight).reduce(0, +)))
        var out: [(start: Double, end: Double)] = []
        var a = 0.0
        for s in segments {
            let sweep = 360 * Double(Swift.max(0, s.weight)) / total
            out.append((start: a, end: a + sweep))
            a += sweep
        }
        return out
    }

    /// Wheel rotation (0..<360) that puts the middle of segment `index` under the top pointer.
    static func restingRotation(for index: Int, segments: [EconomyConfig.WheelSegment]) -> Double {
        let sp = spans(segments)
        guard sp.indices.contains(index) else { return 0 }
        let mid = (sp[index].start + sp[index].end) / 2
        let r = (360 - mid).truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }
}

enum WheelText {
    static func label(_ seg: EconomyConfig.WheelSegment) -> String {
        seg.capsule ? "Capsule" : "\(seg.terps)"
    }

    static func spoken(_ outcome: WheelOutcome, catalog: CosmeticCatalog) -> String {
        if let capsule = outcome.capsule {
            return "Landed on the capsule. " + CapsuleText.spoken(capsule, catalog: catalog)
        }
        return "Landed on \(outcome.terps) Terps."
    }
}

/// One slice: a wedge from the centre, angles measured clockwise from 12 o'clock.
private struct WheelSlice: Shape {
    var start: Double
    var end: Double

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = Swift.min(rect.width, rect.height) / 2
        var p = Path()
        p.move(to: c)
        let steps = Swift.max(2, Int((end - start) / 4))
        for i in 0...steps {
            let deg = start + (end - start) * Double(i) / Double(steps)
            let rad = (deg - 90) * .pi / 180
            p.addLine(to: CGPoint(x: c.x + r * CGFloat(cos(rad)), y: c.y + r * CGFloat(sin(rad))))
        }
        p.closeSubpath()
        return p
    }
}

private struct WheelDisc: View {
    @Environment(\.theme) private var theme
    var segments: [EconomyConfig.WheelSegment]
    var rotation: Double
    var highlighted: Int?
    var diameter: CGFloat = 260

    var body: some View {
        let spans = WheelGeometry.spans(segments)
        ZStack(alignment: .top) {
            ZStack {
                ForEach(Array(segments.enumerated()), id: \.offset) { i, seg in
                    slice(i, seg, spans[i])
                }
                Circle().stroke(theme.palette.textPrimary, lineWidth: 3)
                Circle().fill(theme.palette.surface).frame(width: 34, height: 34)
                    .overlay(Circle().stroke(theme.palette.textPrimary, lineWidth: 2))
            }
            .frame(width: diameter, height: diameter)
            .rotationEffect(.degrees(theme.motion.stepped == nil ? rotation : 0))
            // On a static instrument the highlighted booked segment is the result, not a pointer.
            if theme.motion.stepped == nil { pointer }
        }
        .frame(width: diameter, height: diameter + 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Prize wheel, \(segments.count) segments")
        .accessibilityValue(spokenSegments)
    }

    private func slice(_ i: Int, _ seg: EconomyConfig.WheelSegment, _ span: (start: Double, end: Double)) -> some View {
        let p = theme.palette
        let even = i % 2 == 0
        let fill: Color = seg.capsule ? p.accent2 : (even ? p.accent : p.surfaceRaised)
        let ink: Color = seg.capsule ? p.textPrimary : (even ? p.onAccent : p.textPrimary)
        let mid = (span.start + span.end) / 2
        let rad = (mid - 90) * .pi / 180
        let r = diameter * 0.34
        return ZStack {
            WheelSlice(start: span.start, end: span.end).fill(fill)
            WheelSlice(start: span.start, end: span.end).stroke(p.textPrimary.opacity(0.6), lineWidth: 1.5)
            if highlighted == i {
                WheelSlice(start: span.start, end: span.end).stroke(p.textPrimary, lineWidth: 5)
            }
            Text(WheelText.label(seg))
                .font(theme.type.numeralsSmall.weight(.bold))
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: 66)
                .rotationEffect(.degrees(theme.surface == .plate ? 0 : mid))
                .offset(x: r * CGFloat(cos(rad)), y: r * CGFloat(sin(rad)))
        }
    }

    private var pointer: some View {
        Image(systemName: "arrowtriangle.down.fill")
            .font(theme.type.title.weight(.bold))
            .foregroundStyle(theme.palette.textPrimary)
            .shadow(color: theme.surface == .plate ? .clear : theme.palette.background, radius: theme.surface == .plate ? 0 : 2)
            .offset(y: -8)
    }

    private var spokenSegments: String {
        segments.map { $0.capsule ? "capsule pull" : "\($0.terps) Terps" }.joined(separator: ", ")
    }
}

private struct WheelResultCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var outcome: WheelOutcome

    var body: some View {
        let p = theme.palette
        let catalog = ProgressionHub.store(for: model).catalog
        TCard {
            if let capsule = outcome.capsule {
                HouseRarityBadge(rarity: capsule.rarity)
                Text(CapsuleText.itemName(capsule, catalog: catalog))
                    .font(theme.type.title)
                    .foregroundStyle(p.textPrimary)
                if capsule.isDuplicate {
                    Text(capsule.itemID == nil
                         ? "Every item collected: +\(capsule.duplicateTerps) Terps"
                         : "Already in your collection: +\(capsule.duplicateTerps) Terps")
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                } else {
                    TBadge("New in your collection", systemImage: "sparkles", tone: .success)
                }
            } else {
                Label("+\(outcome.terps) Terps", systemImage: "leaf.fill")
                    .font(theme.type.title)
                    .foregroundStyle(p.textPrimary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(WheelText.spoken(outcome, catalog: catalog))
        .environment(\.screenMode, .ritual)
    }
}
