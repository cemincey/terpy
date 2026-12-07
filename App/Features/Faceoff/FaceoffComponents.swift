import SwiftUI
import TerpyKit
import UIKit

// Shared pieces for the 1v1 screens. Colors come from the theme, except persona emblems, whose
// two palette colors are persona data (`Personas.json`). Emblems show the bot's bundled,
// credited Commons photo when "Bot photos" is on (owner decision 2026-11-12; see BotPhotos).

extension Color {
    /// "#RRGGBB" from persona JSON; falls back to grey.
    init(personaHex: String) {
        let s = personaHex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        self.init(hex: UInt32(s, radix: 16) ?? 0x888888)
    }
}

/// Bot avatar: the bot's credited photo (when "Bot photos" is on and one ships), otherwise the
/// original vector emblem — a monogram on a two-tone disc in the persona's palette.
struct PersonaEmblem: View {
    @Environment(\.theme) private var theme
    @AppStorage(BotPhotos.enabledKey) private var photosOn = true
    var persona: BotPersona
    var size: CGFloat = 52
    var locked = false

    var body: some View {
        let a = Color(personaHex: persona.palette.first ?? "#888888")
        let b = Color(personaHex: persona.palette.dropFirst().first ?? "#333333")
        let photos = photosOn ? BotPhotos.portraits(for: persona.id) : []
        Group {
            if theme.surface == .plate {
                VStack(spacing: Space.xs) {
                    Text(persona.monogram)
                        .font(theme.type.numeralsSmall)
                        .foregroundStyle(theme.palette.textPrimary)
                        .minimumScaleFactor(0.5)
                    if locked { Image(systemName: "lock.fill").foregroundStyle(theme.palette.textSecondary) }
                    if persona.isFinalBoss { Image(systemName: "crown.fill").foregroundStyle(theme.palette.accentText) }
                }
                .frame(width: size, height: size)
                .background(theme.palette.background)
                .overlay(Rectangle().stroke(theme.palette.textSecondary, lineWidth: theme.shape.hairline))
            } else {
                legacyEmblem(a: a, b: b, photos: photos)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func legacyEmblem(a: Color, b: Color, photos: [UIImage]) -> some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [a, b], startPoint: .topLeading, endPoint: .bottomTrailing))
            if photos.isEmpty {
                Text(persona.monogram)
                    .font(.system(size: size * 0.36, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.45), radius: 1, y: 1)
                    .minimumScaleFactor(0.5)
            } else {
                // Persona palette ring around the photo keeps each bot's colors.
                BotPortrait(images: photos, size: size * 0.88)
            }
            Circle().strokeBorder(theme.palette.stroke, lineWidth: max(theme.shape.hairline, 1))
            if persona.isFinalBoss {
                Circle().inset(by: size * 0.03)
                    .strokeBorder(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            }
            if locked {
                Circle().fill(Color.black.opacity(0.55))
                Image(systemName: "lock.fill")
                    .font(.system(size: size * 0.32, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Simple themed temperature curve: the live line plus an optional faint ghost curve.
struct TempCurve: View {
    @Environment(\.theme) private var theme
    var points: [CGPoint]
    var ghost: [CGPoint] = []
    var target: Double?
    var color: Color
    var range: ClosedRange<Double> = 300...620
    var timeSpan: Double = 60

    var body: some View {
        Canvas { ctx, size in
            func pos(_ p: CGPoint, origin: Double) -> CGPoint {
                let x = (p.x - origin) / max(timeSpan, 1) * size.width
                let y = (1 - (min(max(p.y, range.lowerBound), range.upperBound) - range.lowerBound)
                         / (range.upperBound - range.lowerBound)) * size.height
                return CGPoint(x: x, y: y)
            }
            if let target {
                let y = pos(CGPoint(x: 0, y: target), origin: 0).y
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y))
                line.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(line, with: .color(theme.palette.textSecondary.opacity(0.5)),
                           style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            if ghost.count > 1 {
                let o = ghost.first!.x
                var g = Path()
                g.move(to: pos(ghost[0], origin: o))
                for p in ghost.dropFirst() { g.addLine(to: pos(p, origin: o)) }
                ctx.stroke(g, with: .color(color.opacity(0.3)), style: StrokeStyle(lineWidth: 2, dash: [2, 3]))
            }
            if points.count > 1 {
                let last = points.last!.x
                let o = max(points.first!.x, last - timeSpan)
                var l = Path()
                let visible = points.filter { $0.x >= o }
                l.move(to: pos(visible[0], origin: o))
                for p in visible.dropFirst() { l.addLine(to: pos(p, origin: o)) }
                ctx.stroke(l, with: .color(color), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(height: 70)
        .accessibilityHidden(true)
    }
}

/// Rip Meter: 0–1 draw level with the pull-warn mark. Shape + label carry the state, not color alone.
struct RipMeter: View {
    @Environment(\.theme) private var theme
    var level: Double
    var warnAt: Double
    var label: String
    /// N1 §2.1: the sensor gave nothing for > 2 s during a cycle — say so instead of an empty bar.
    var noReading = false

    var body: some View {
        if noReading {
            NoDrawReading(label: label)
        } else {
            meter
        }
    }

    private var meter: some View {
        let p = theme.palette
        let hot = level > warnAt
        return HStack(alignment: .top, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack {
                    Text(label)
                        .font(theme.type.caption.weight(.semibold))
                        .foregroundStyle(p.textSecondary)
                    Spacer()
                    if hot {
                        Label("Ease off", systemImage: "exclamationmark.triangle.fill")
                            .font(theme.type.caption.weight(.bold))
                            .foregroundStyle(p.warning)
                    }
                }
                TMeter(fraction: level, height: 12, fill: hot ? p.warning : p.accent, minFill: 6,
                       marker: warnAt <= 1 ? warnAt : nil)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue("\(Int((level * 100).rounded())) percent\(hot ? ", too hard" : "")")
            PearlMenu()
        }
    }
}

/// The "No draw reading" state both meters share (icon + text, never an empty bar).
/// R14: Sensor check opens from here as a sheet, so a flat reading is diagnosed where it shows up.
struct NoDrawReading: View {
    @Environment(\.theme) private var theme
    var label: String
    /// R6 F2: "odd reading" variant (the value arrives but never moves).
    var title = "No draw reading"
    var detail = "Terpy isn't getting a value from the draw sensor."
    @State private var showSensor = false

    var body: some View {
        let p = theme.palette
        HStack(spacing: Space.s) {
            Image(systemName: "sensor.fill")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(p.warning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title)
                    .font(theme.type.caption.weight(.bold))
                    .foregroundStyle(p.textPrimary)
                Text(detail)
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(label): \(title). \(detail)")
            Spacer(minLength: Space.s)
            Button { showSensor = true } label: {
                Text("Sensor check")
                    .font(theme.type.caption.weight(.bold))
                    .foregroundStyle(p.accentText)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TTapStyle())
            .accessibilityHint("Shows the live draw sensor without leaving this screen")
            .accessibilityIdentifier("draw.sensorCheck")
        }
        .frame(minHeight: 30)
        .sheet(isPresented: $showSensor) {
            NavigationStack {
                SensorCheckView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showSensor = false }
                        }
                    }
            }
        }
    }
}

/// Component breakdown, you vs. opponent (weights from the scoring config). At accessibility text sizes
/// the fixed number columns give way to one stacked block per component, so nothing shrinks or clips.
struct BreakdownTable: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicType
    var player: RipBreakdown
    var opponent: RipBreakdown?
    var opponentLabel: String
    var weights: ScoringWeights

    var body: some View {
        let p = theme.palette
        VStack(spacing: Space.s) {
            if !dynamicType.isAccessibilitySize {
                HStack {
                    Text("Component").frame(maxWidth: .infinity, alignment: .leading)
                    Text("You").lineLimit(1).minimumScaleFactor(0.5).frame(width: 64, alignment: .trailing)
                    if opponent != nil {
                        Text(opponentLabel).lineLimit(1).minimumScaleFactor(0.5).frame(width: 84, alignment: .trailing)
                    }
                }
                .font(theme.type.caption.weight(.semibold))
                .foregroundStyle(p.textSecondary)
                .accessibilityHidden(true)   // each row speaks its own "you / opponent" values
            }
            row("Timing", player.timing, opponent?.timing, weights.timing)
            row("Smoothness", player.smoothness, opponent?.smoothness, weights.smoothness)
            row("Consistency", player.consistency, opponent?.consistency, weights.consistency)
            row("Temp adherence", player.temperatureAdherence, opponent?.temperatureAdherence, weights.temperatureAdherence)
            row("Efficiency", player.efficiency, opponent?.efficiency, weights.efficiency)
            if player.controlPenalty > 0 || (opponent?.controlPenalty ?? 0) > 0 {
                row("Control penalty", -player.controlPenalty, opponent.map { -$0.controlPenalty }, nil)
            }
            Rectangle().fill(p.stroke).frame(height: max(theme.shape.hairline, 1))
            row("Rip Score", player.total, opponent?.total, 100, bold: true)
        }
    }

    private func row(_ name: String, _ mine: Double, _ theirs: Double?, _ max: Double?, bold: Bool = false) -> some View {
        let p = theme.palette
        let suffix = max.map { "/\(Int($0))" } ?? ""
        let mineText: String = Self.fmt(mine) + (bold ? "" : suffix)
        let spoken: String = theirs.map { "\(name): you \(Self.fmt(mine)), \(opponentLabel) \(Self.fmt($0))" }
            ?? "\(name): you \(Self.fmt(mine))"
        let nameFont = bold ? theme.type.body.weight(.bold) : theme.type.callout
        return Group {
            if dynamicType.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(name).font(nameFont).foregroundStyle(p.textPrimary)
                    Text("You \(mineText)")
                        .font(theme.type.numeralsSmall).foregroundStyle(p.textPrimary)
                    if let theirs {
                        Text("\(opponentLabel) \(Self.fmt(theirs))")
                            .font(theme.type.numeralsSmall).foregroundStyle(p.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack {
                    Text(name)
                        .font(nameFont)
                        .foregroundStyle(p.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // Fixed columns: numerals shrink rather than clip at large Dynamic Type sizes.
                    Text(mineText)
                        .font(theme.type.numeralsSmall)
                        .foregroundStyle(p.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(width: 64, alignment: .trailing)
                    if let theirs {
                        Text(Self.fmt(theirs))
                            .font(theme.type.numeralsSmall)
                            .foregroundStyle(p.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .frame(width: 84, alignment: .trailing)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    static func fmt(_ x: Double) -> String { String(format: "%.1f", x) }
}

/// Tagged-only celebration spray burst (§8.4 "a spray burst on wins"); a fade under Reduce Motion.
struct SprayBurst: View {
    @Environment(\.theme) private var theme
    @State private var shown = false
    var color: Color

    var body: some View {
        Canvas { ctx, size in
            var rng = FaceoffRandom(seed: 0xB0057)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            for _ in 0..<220 {
                let a = rng.unit() * 2 * .pi
                let r = pow(rng.unit(), 0.6) * min(size.width, size.height) / 2
                let d = 1 + rng.unit() * 3.5
                ctx.fill(Path(ellipseIn: CGRect(x: c.x + cos(a) * r, y: c.y + sin(a) * r, width: d, height: d)),
                         with: .color(color.opacity(0.25 + rng.unit() * 0.6)))
            }
        }
        .scaleEffect(shown || !theme.featureMoves ? 1 : 0.3)
        .opacity(shown ? 1 : 0)
        .onAppear {
            withAnimation(theme.spring) { shown = true }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A full-width themed row that navigates or acts (>= 54 pt). Kept as a thin wrapper over the shared
/// `ListRow` so existing call sites (1v1 lobby, Progression cards) keep compiling.
struct FaceoffRow<Trailing: View>: View {
    var title: String
    var subtitle: String?
    var systemImage: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        ListRow(title: title, subtitle: subtitle, systemImage: systemImage, trailing: trailing)
    }
}

extension FaceoffMode {
    var title: String {
        switch self {
        case .quick: "Quick Faceoff"
        case .ladder: "Ladder"
        case .steadyHand: "Steady Hand"
        case .precision: "Precision"
        case .daily: "Daily Challenge"
        case .ghost: "Ghost"
        }
    }

    var blurb: String {
        switch self {
        case .quick: "Best of 3 against a bot you pick."
        case .ladder: "Beat each tier to reach the Final Boss."
        case .steadyHand: "One round. The steadiest draw wins; spikes cost points."
        case .precision: "One round. Timing, temperature and consistency only."
        case .daily: "Same bot and rules for everyone today."
        case .ghost: "Race your own best session. Unrated."
        }
    }

    var symbol: String {
        switch self {
        case .quick: "bolt.fill"
        case .ladder: "chart.bar.fill"
        case .steadyHand: "waveform.path"
        case .precision: "scope"
        case .daily: "calendar"
        case .ghost: "figure.walk.motion"
        }
    }

    var needsBotPick: Bool { self == .quick || self == .ladder || self == .steadyHand || self == .precision }
}

extension BotDifficulty {
    var label: String {
        switch self {
        case .chill: "Chill"
        case .real: "Real"
        case .legendary: "Legendary"
        }
    }
}

extension FaceoffUnlockItem {
    var label: String {
        switch self {
        // N1 U6: these three can't be used yet (N4 makes them apply), so no raw slugs or hex.
        case .lightingPreset: "A lighting look · arrives in an update"
        case .accentColor: "An accent color · arrives in an update"
        case .appIcon: "An app icon · arrives in an update"
        case .opponent: "A new opponent"
        }
    }

    var symbol: String {
        switch self {
        case .lightingPreset: "lightbulb.fill"
        case .accentColor: "paintpalette.fill"
        case .appIcon: "app.badge.fill"
        case .opponent: "person.crop.circle.badge.plus"
        }
    }
}

extension BotEventTag {
    var label: String {
        switch self {
        case .fumble: "Fumble"
        case .laughFit: "Laugh Fit"
        case .hardPull: "Pulled too hard"
        case .fatigue: "Fatigue"
        case .clutch: "Clutch"
        case .momentumUp: "Momentum"
        case .momentumDown: "Lost momentum"
        case .perfectPresentation: "Perfect Presentation"
        case .afterHours: "After Hours"
        case .cruiseControl: "Cruise Control"
        case .qualityControl: "Quality Control"
        case .oldSchool: "Old School"
        case .firstRoundKnockout: "First-Round Knockout"
        case .cloudWall: "Cloud Wall"
        case .roadDog: "Road Dog"
        case .neverCoughs: "Never Coughs"
        case .tagOut: "Tag Out"
        case .lungsOfSteel: "Lungs of Steel"
        case .keepItClose: "Keep It Close"
        }
    }
}
