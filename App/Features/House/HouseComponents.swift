import SwiftUI
import TerpyKit
import UIKit

// The House (v1.1 §6): shared pieces for every House screen. Play money only, no cash value.
// Nothing here starts heat, reads the device, or pays for use (§7).

// MARK: - Feedback

/// Sound + haptics for the House, in one place. Sound follows Settings → Sound effects; haptics follow
/// the Haptics level (Off is silent). Every call happens after the outcome is already booked.
@MainActor
enum HouseFeedback {
    /// Terps landed in the balance (the count-up).
    static func coinGain() {
        SoundService.shared.play(.coinGain)
        MomentFeedback.fullHaptic(.scoreTick)
    }

    /// A capsule cracks open, voiced by its rarity.
    static func capsuleOpen(_ rarity: CapsuleRarity) {
        let cue: SoundCue
        switch rarity {
        case .common: cue = .capsuleOpenCommon
        case .rare: cue = .capsuleOpenRare
        case .epic: cue = .capsuleOpenEpic
        case .legendary: cue = .capsuleOpenLegendary
        }
        SoundService.shared.play(cue)
        Haptics.play(.capsuleOpen)
    }

    /// One slot reel lands.
    static func reelStop() {
        SoundService.shared.play(.reelStop)
        Haptics.play(.reelStop)
    }

    /// A paying slot line (the 100× line gets the long pattern).
    static func slotWin(multiplier: Int) {
        SoundService.shared.play(.slotWin)
        Haptics.play(multiplier >= 100 ? .jackpot : .win)
    }

    /// A scratch-off cell uncovered.
    static func scratch() {
        SoundService.shared.play(.scratch)
        Haptics.selection()
    }

    /// Speak a result for VoiceOver (slot lines, capsule rarity, wheel, scratch card).
    static func announce(_ text: String) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    /// Long reveals jump to the end under Reduce Motion or VoiceOver.
    static func skipAnimation(_ theme: Theme) -> Bool {
        theme.reduceMotion || MomentFeedback.skipAnimatedReveals
    }
}

// MARK: - Labels

extension CapsuleRarity {
    var houseLabel: String {
        switch self {
        case .common: "Common"
        case .rare: "Rare"
        case .epic: "Epic"
        case .legendary: "Legendary"
        }
    }

    /// Rarity always carries a symbol and a word, never colour alone.
    var houseSymbol: String {
        switch self {
        case .common: "circle.fill"
        case .rare: "diamond.fill"
        case .epic: "star.fill"
        case .legendary: "crown.fill"
        }
    }

    func houseColor(_ p: ThemePalette) -> Color {
        switch self {
        case .common: p.textSecondary
        case .rare: p.accent2
        case .epic: p.accent
        case .legendary: p.warning
        }
    }
}

extension CosmeticKind {
    var houseLabel: String {
        switch self {
        case .accentColor: "Accent color"
        case .dialSkin: "Dial skin"
        case .lightingLook: "Lighting look"
        case .appIcon: "App icon"
        case .winEffect: "Win effect"
        case .title: "Title"
        }
    }
}

extension LedgerKind {
    var houseLabel: String {
        switch self {
        case .start: "Starting balance"
        case .stipend: "Daily top-up"
        case .matchTechnique: "Match technique"
        case .matchResult: "Match result"
        case .dailyChallenge: "Daily Challenge"
        case .weeklyQuest: "Weekly quest"
        case .careTask: "Care on time"
        case .levelUp: "Level up"
        case .rankUp: "Rank up"
        case .wagerStake: "Wager stake"
        case .wagerWin: "Wager won"
        case .wagerRefund: "Wager returned"
        case .wagerLoss: "Wager lost"
        case .propStake: "Prop bet stake"
        case .propWin: "Prop bet won"
        case .propRefund: "Prop bet returned"
        case .propLoss: "Prop bet lost"
        case .capsulePull: "Capsule pull"
        case .capsuleDuplicate: "Duplicate converted"
        case .wheelPrize: "Weekly wheel"
        case .slotsBet: "Terp Slots bet"
        case .slotsWin: "Terp Slots win"
        case .scratchBuy: "Scratch card"
        case .scratchWin: "Scratch card win"
        case .adjustment: "Adjustment"
        }
    }

    /// Technique and cadence earnings (§6.2), for today's earn line.
    var houseIsEarning: Bool {
        switch self {
        case .matchTechnique, .matchResult, .dailyChallenge, .weeklyQuest, .careTask, .levelUp, .rankUp: true
        default: false
        }
    }
}

extension PropBetKind {
    var houseLabel: String {
        switch self {
        case .over: "Over"
        case .under: "Under"
        case .cleanSheet: "Clean sheet"
        case .sweep: "Sweep"
        }
    }
}

enum HouseFormat {
    /// "+25", "−100", "0".
    static func signed(_ amount: Int) -> String {
        if amount > 0 { return "+\(amount)" }
        if amount < 0 { return "−\(-amount)" }
        return "0"
    }

    static func spokenSigned(_ amount: Int) -> String {
        if amount > 0 { return "plus \(amount) Terps" }
        if amount < 0 { return "minus \(-amount) Terps" }
        return "no change"
    }

    /// "1.9×", "2.5×", "1.05×".
    static func odds(hundredths: Int) -> String {
        let whole = hundredths / 100
        let frac = hundredths % 100
        if frac == 0 { return "\(whole)×" }
        if frac % 10 == 0 { return "\(whole).\(frac / 10)×" }
        return String(format: "%d.%02d×", whole, frac)
    }

    static func percent(_ value: Double, digits: Int = 1) -> String {
        String(format: "%.\(digits)f %%", value * 100)
    }

    /// Over/under line: whole numbers stay whole, halves show one decimal.
    static func line(_ value: Double) -> String {
        value.rounded() == value ? "\(Int(value))" : String(format: "%.1f", value)
    }
}

/// Plain wording for a refused House call.
enum HouseErrorText {
    static func message(_ error: Error) -> String {
        if let e = error as? EconomyStoreError, e == .houseOff { return "The House is off in Settings." }
        guard let e = error as? HouseError else { return "That didn't go through. Nothing was charged." }
        switch e {
        case .insufficientFunds(_, let needed): return "That needs \(needed) Terps."
        case .wageringUnavailable: return "Wagers aren't available for this match."
        case .dailyWagerLimitReached: return "Today's wagered matches are used."
        case .stakeNotATier(let s): return "\(s) isn't one of the stakes."
        case .stakeOverLimit(_, let limit): return "Stakes are capped at \(limit) right now (a quarter of the balance)."
        case .wagerAlreadyPlaced: return "This match already has a wager."
        case .noOpenWager: return "There's no open wager on this match."
        case .doubleOrNothingUnavailable: return "Double or nothing isn't available for this rematch."
        case .invalidBet(let b): return "\(b) isn't one of the bets."
        case .noFreePullAvailable: return "No free pull left."
        case .wheelAlreadySpun: return "The wheel was already spun this week."
        case .noFreeScratchCard: return "No free card left."
        case .unknownCard: return "That card couldn't be found."
        }
    }
}

// MARK: - Balance count-up

/// The Terps balance with a short count-up when it rises (coin sound once per rise). Drops are shown
/// at once. Reduce Motion: no count, the new number appears.
struct HouseBalanceCounter: View {
    @Environment(\.theme) private var theme
    var balance: Int
    var large = true
    @State private var shown: Int? = nil
    @State private var counting: Task<Void, Never>? = nil

    var body: some View {
        let value = shown ?? balance
        Text("\(value)")
            .font(large ? theme.type.celebration : theme.type.numerals)
            .foregroundStyle(theme.palette.accentText)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .accessibilityLabel("\(balance) Terps")
            .onChange(of: balance) { old, new in countUp(from: shown ?? old, to: new) }
            .onDisappear {
                counting?.cancel()
                shown = nil
            }
    }

    private func countUp(from start: Int, to end: Int) {
        counting?.cancel()
        guard end > start else {
            shown = end
            return
        }
        HouseFeedback.coinGain()
        guard !theme.reduceMotion, end - start > 1 else {
            shown = end
            return
        }
        let steps = Swift.min(18, end - start)
        counting = Task { @MainActor in
            for i in 1...steps {
                try? await Task.sleep(for: .milliseconds(35))
                if Task.isCancelled { break }
                shown = start + (end - start) * i / steps
            }
            shown = end
        }
    }
}

/// "240 Terps" in a compact line, used on game screens.
struct HouseBalanceLine: View {
    @Environment(\.theme) private var theme
    var balance: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Image(systemName: "leaf.circle.fill")
                .foregroundStyle(theme.palette.accentText)
                .accessibilityHidden(true)
            HouseBalanceCounter(balance: balance, large: false)
            Text("Terps")
                .font(theme.type.callout)
                .foregroundStyle(theme.palette.textSecondary)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Balance")
        .accessibilityValue("\(balance) Terps")
    }
}

// MARK: - Stop stays reachable

/// Stop is one tap away on every House screen while a heat cycle runs (§7: game screens are never
/// in the way of Stop). The House itself never starts heat.
struct HouseRunningStop: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let dev = model.device
        if dev.phase.isRunning {
            VStack(alignment: .leading, spacing: Space.xs) {
                TButton("Stop", systemImage: "stop.fill", kind: .destructive, fullWidth: true) { dev.stopHeat() }
                    .accessibilityLabel("Stop heat")
                    .accessibilityIdentifier("house.stop")
                Text("Your device is heating.")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
            }
        }
    }
}

// MARK: - Rows

/// A full-width themed row (at least 54 pt) for House lists.
struct HouseRow<Trailing: View>: View {
    @Environment(\.theme) private var theme
    var title: String
    var subtitle: String?
    var systemImage: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        let p = theme.palette
        HStack(spacing: Space.m) {
            Image(systemName: systemImage)
                .font(.title3.weight(theme.symbolWeight))
                .foregroundStyle(p.accentText)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title)
                    .font(theme.type.body.weight(.semibold))
                    .foregroundStyle(p.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle)
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
        .themedSurface(.control)
        .accessibilityElement(children: .combine)
    }
}

struct HouseChevron: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.bold))
            .foregroundStyle(theme.palette.textSecondary)
            .accessibilityHidden(true)
    }
}

/// Label + value that stacks at accessibility text sizes (data rows on House screens).
struct HouseValueRow: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicType
    var label: String
    var value: String
    var systemImage: String?

    var body: some View {
        let p = theme.palette
        let ax = dynamicType.isAccessibilitySize
        let layout = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.m))
        layout {
            HStack(spacing: Space.s) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .foregroundStyle(p.accentText)
                        .accessibilityHidden(true)
                }
                Text(label)
                    .font(theme.type.callout)
                    .foregroundStyle(p.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !ax { Spacer(minLength: 8) }
            Text(value)
                .font(theme.type.numeralsSmall)
                .foregroundStyle(p.textPrimary)
                .lineLimit(ax ? 2 : 1)
        }
        .frame(minHeight: 32)
        .accessibilityElement(children: .combine)
    }
}

/// Rarity as icon + word in the rarity's colour (never colour alone).
struct HouseRarityBadge: View {
    @Environment(\.theme) private var theme
    var rarity: CapsuleRarity

    var body: some View {
        let p = theme.palette
        let c = rarity.houseColor(p)
        HStack(spacing: Space.xs) {
            Image(systemName: rarity.houseSymbol)
                .font(.caption.weight(theme.symbolWeight))
                .foregroundStyle(c)
                .accessibilityHidden(true)
            Text(rarity.houseLabel)
                .font(theme.type.caption.weight(.semibold))
                .foregroundStyle(p.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.xs)
        .background(Capsule().fill(c.opacity(theme.isDark ? 0.22 : 0.16)))
        .overlay(Capsule().stroke(c, lineWidth: 1.5))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(rarity.houseLabel) rarity")
    }
}

/// Simple progress bar for "today's paid matches" (value spoken by the caller).
struct HouseProgressBar: View {
    @Environment(\.theme) private var theme
    var fraction: Double

    var body: some View {
        let p = theme.palette
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(p.track)
                Capsule().fill(p.accent)
                    .frame(width: Swift.max(0, Swift.min(1, fraction)) * geo.size.width)
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}

// MARK: - Entry points

/// The House entry used in the 1v1 tab header and under the Home Today card. Hidden while the House
/// master switch is off. Wording is information only: it never invites play.
struct HouseEntryLink: View {
    @Environment(AppModel.self) private var model
    var accessibilityID: String

    var body: some View {
        let economy = EconomyHub.store(for: model)
        if economy.houseEnabled {
            NavigationLink { HouseView() } label: {
                HouseRow(title: "The House", subtitle: "\(economy.balance) Terps · play money",
                         systemImage: "dice.fill") { HouseChevron() }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the House: Terps, capsules, slots and scratch-offs")
            .accessibilityIdentifier(accessibilityID)
        }
    }
}

/// Settings → 1v1 → The House: the master switch (default on).
struct HouseSettingsToggle: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let economy = EconomyHub.store(for: model)
        TToggle("The House", isOn: Binding(get: { economy.houseEnabled }, set: { economy.houseEnabled = $0 }),
                accessibilityID: "toggle.house")
        Text("Play-money Terps, capsules, slots, scratch-offs and match wagers. Off hides all of it; XP, stickers and level cosmetics keep working.")
            .font(theme.type.caption)
            .foregroundStyle(theme.palette.textSecondary)
    }
}
