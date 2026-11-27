import SwiftUI
import TerpyKit

/// Score reveal on the round result (N3 §4.1): your Rip Score counts up while the five component
/// bars fill in turn, then the bot's score and bars, then the winner stamp with the theme's
/// celebration on a win. About 3 s; one tap anywhere skips to the end.
///
/// Reduce Motion: no count-up or filling; the finished card fades in. VoiceOver: the finished
/// card is shown at once and read as one element. The reveal plays once per round (`animate`
/// comes from `FaceoffStore.revealPending`), so coming back to the screen doesn't replay it.
struct ScoreReveal: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicType
    let record: FaceoffRoundRecord
    var weights: ScoringWeights
    var opponentName: String
    /// false = show the finished card straight away (already revealed).
    var animate: Bool
    var onFinished: () -> Void

    @State private var t: Double = 0
    @State private var started = false
    @State private var skipped = false
    @State private var stamped = false
    @State private var shown = false
    @State private var finished = false
    @State private var celebrate = false

    // Timeline (seconds).
    static let barSeconds = 0.3
    static let playerEnd = barSeconds * 5        // 1.5
    static let botSeconds = 0.8
    static let botEnd = playerEnd + botSeconds   // 2.3
    static let stampAt = 2.4
    static let total = 3.0

    private var done: Bool { finished }

    var body: some View {
        let p = theme.palette
        TCard(sticker: true, stickerShadow: p.accent2) {
            header
            legend
            VStack(spacing: Space.s) {
                ForEach(0..<5, id: \.self) { i in bar(i) }
            }
            if stamped || done { stamp.transition(stampTransition) }
        }
        .overlay {
            if celebrate && record.winner == .player {
                CelebrationBurst(importance: .round).frame(height: 180)
            }
        }
        .opacity(theme.reduceMotion && !shown ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture { skip() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityHint(done ? "" : "Double tap to skip")
        .accessibilityAddTraits(done ? [] : .isButton)
        .accessibilityIdentifier("faceoff.scoreReveal")
        .environment(\.screenMode, .ritual)
        .task { await run() }
    }

    // MARK: Pieces

    private var header: some View {
        let p = theme.palette
        let mine = record.playerScore * clamp(t / Self.playerEnd)
        let theirs = record.opponentScore * clamp((t - Self.playerEnd) / Self.botSeconds)
        return HStack(alignment: .top) {
            score("You", mine, color: p.accentText)
            Spacer(minLength: Space.s)
            score(opponentName, theirs, color: t > Self.playerEnd ? p.textPrimary : p.textSecondary)
                .multilineTextAlignment(.trailing)
        }
    }

    /// Key for the two bars in each row: the thick bar is you, the thin one is the opponent. Names as well
    /// as shapes, so it never relies on colour.
    private var legend: some View {
        let p = theme.palette
        return AdaptiveRow(spacing: Space.m) {
            legendItem("You: thick bar", fill: p.accent, height: 8)
            legendItem("\(opponentName): thin bar", fill: p.accent2, height: 4)
        }
        .accessibilityHidden(true)   // the spoken summary below names every component for both sides
    }

    private func legendItem(_ text: String, fill: Color, height: CGFloat) -> some View {
        HStack(spacing: Space.xs) {
            theme.featureCapsule.fill(fill).frame(width: 20, height: height)
            Text(text)
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func score(_ who: String, _ value: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(who)
                .font(theme.type.caption.weight(.semibold))
                .foregroundStyle(theme.palette.textSecondary)
                .lineLimit(1)
            Text(BreakdownTable.fmt(value))
                .font(theme.surface == .plate ? theme.type.numeralsHero : theme.type.celebration)
                .foregroundStyle(color)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.4)
        }
    }

    private struct Component {
        var name: String
        var mine: Double
        var theirs: Double
        var max: Double
    }

    private var components: [Component] {
        let a = record.player, b = record.opponent, w = weights
        return [
            Component(name: "Timing", mine: a.timing, theirs: b.timing, max: w.timing),
            Component(name: "Smoothness", mine: a.smoothness, theirs: b.smoothness, max: w.smoothness),
            Component(name: "Consistency", mine: a.consistency, theirs: b.consistency, max: w.consistency),
            Component(name: "Temp adherence", mine: a.temperatureAdherence, theirs: b.temperatureAdherence,
                      max: w.temperatureAdherence),
            Component(name: "Efficiency", mine: a.efficiency, theirs: b.efficiency, max: w.efficiency),
        ]
    }

    private func bar(_ i: Int) -> some View {
        let p = theme.palette
        let c = components[i]
        let mineFill = clamp((t - Double(i) * Self.barSeconds) / Self.barSeconds) * frac(c.mine, c.max)
        let botFill = clamp((t - Self.playerEnd) / Self.botSeconds) * frac(c.theirs, c.max)
        let ax = dynamicType.isAccessibilitySize
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                Text(c.name)
                    .font(theme.type.caption.weight(.semibold))
                    .foregroundStyle(p.textPrimary)
                Spacer(minLength: Space.xs)
                if !ax || done {
                    Text("\(BreakdownTable.fmt(c.mine * clamp((t - Double(i) * Self.barSeconds) / Self.barSeconds)))/\(Int(c.max))")
                        .font(theme.type.numeralsSmall)
                        .foregroundStyle(p.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            GeometryReader { geo in
                VStack(alignment: .leading, spacing: Space.xs) {
                    TMeter(fraction: Double(mineFill), height: 8, emptyShowsMin: false)
                    TMeter(fraction: Double(botFill), height: 4, fill: p.accent2, track: p.track.opacity(0.6), emptyShowsMin: false)
                }
            }
            .frame(height: 14)
        }
    }

    private var stamp: some View {
        let p = theme.palette
        let (text, icon): (String, String) = switch record.winner {
        case .player: ("You take it", "crown.fill")
        case .opponent: ("\(opponentName) takes it", "flag.fill")
        case .draw: ("Dead even", "equal.circle.fill")
        }
        let win = record.winner == .player
        return HStack(spacing: Space.s) {
            Image(systemName: icon).accessibilityHidden(true)
            Text(text).lineLimit(2).minimumScaleFactor(0.7)
        }
        .font(theme.type.headline.weight(.heavy))
        .foregroundStyle(win ? p.onAccent : p.textPrimary)
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
        .background(theme.featureCapsule.fill(win ? p.accent : p.surfaceRaised))
        .overlay(theme.featureCapsule.stroke(win ? Color.clear : p.stroke, lineWidth: 2))
        .rotationEffect(.degrees(theme.decorated && theme.surface != .plate ? -4 : 0))
        .frame(maxWidth: .infinity)
    }

    private var stampTransition: AnyTransition {
        theme.featureTransition(.scale(scale: 1.6).combined(with: .opacity))
    }

    private var spoken: String {
        let you = BreakdownTable.fmt(record.playerScore)
        let them = BreakdownTable.fmt(record.opponentScore)
        let verdict: String = switch record.winner {
        case .player: "You take the round"
        case .opponent: "\(opponentName) takes the round"
        case .draw: "Dead even"
        }
        // Every component for both sides, so VoiceOver gets what the bars show.
        let parts: String = components.map { c in
            "\(c.name): you \(BreakdownTable.fmt(c.mine)) of \(Int(c.max)), \(opponentName) \(BreakdownTable.fmt(c.theirs))."
        }.joined(separator: " ")
        return "Rip Score: you \(you), \(opponentName) \(them). \(verdict). \(parts)"
    }

    // MARK: Timeline

    private func run() async {
        guard !started else { return }
        started = true
        let instant = !animate || theme.reduceMotion || MomentFeedback.skipAnimatedReveals
        if instant {
            if !animate { stamped = true }
            shown = true
            finish()
            return
        }
        shown = true
        let start = Date()
        var ticked = 0   // bars completed so far (5 player + 1 bot)
        while !Task.isCancelled, !skipped {
            try? await Task.sleep(for: .milliseconds(33))
            if skipped || Task.isCancelled { break }
            let elapsed = Swift.min(Date().timeIntervalSince(start), Self.total)
            if let stepped = theme.motion.stepped {
                // Count-ups advance in the same visible frames as the engine, never at 30 fps.
                let frame = stepped.duration / Double(Swift.max(stepped.frames, 1))
                t = frame > 0 ? (elapsed / frame).rounded(.down) * frame : elapsed
            } else {
                t = elapsed
            }
            let barsDone = t >= Self.botEnd ? 6 : Swift.min(Int(t / Self.barSeconds), 5)
            if barsDone > ticked {
                ticked = barsDone
                MomentFeedback.scoreTick()
            }
            if t >= Self.stampAt, !stamped { stampMoment() }
            if t >= Self.total { break }
        }
        finish()
    }

    private func skip() {
        guard !finished else { return }
        skipped = true
        finish()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        t = Self.total
        if !stamped { stampMoment() }
        onFinished()
    }

    private func stampMoment() {
        guard !stamped else { return }
        withAnimation(theme.spring) { stamped = true }
        celebrate = true
        MomentFeedback.roundResult(record.winner)
    }

    private func clamp(_ x: Double) -> Double { Swift.min(Swift.max(x.isFinite ? x : 0, 0), 1) }
    private func frac(_ v: Double, _ max: Double) -> Double { max > 0 ? clamp(v / max) : 0 }
}
