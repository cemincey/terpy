import SwiftUI
import TerpyKit

/// The House games, for Odds sheets.
enum HouseGame: String, CaseIterable, Identifiable, Sendable {
    case capsule, wheel, slots, scratch, wagers
    var id: String { rawValue }
}

/// Published odds (§6.1 rule 4): every game's real table, read from the live `Economy.json` config,
/// with the capsule pity counters. Shown in a sheet; Stop stays on it while a cycle runs.
struct HouseOddsContent: View {
    @Environment(AppModel.self) private var model
    var games: [HouseGame]

    var body: some View {
        let economy = EconomyHub.store(for: model)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                CycleStrip()   // a sheet covers the shell's strip, so it carries its own Stop
                ForEach(games) { game in
                    section(game, economy)
                }
            }
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func section(_ game: HouseGame, _ economy: EconomyStore) -> some View {
        switch game {
        case .capsule: CapsuleOddsCard(config: economy.config.capsule, pity: economy.capsulePity)
        case .wheel: WheelOddsCard(wheel: economy.config.wheel)
        case .slots: SlotsOddsCard(slots: economy.config.slots)
        case .scratch: ScratchOddsCard(scratch: economy.config.scratch)
        case .wagers: WagerOddsCard(wager: economy.config.wager)
        }
    }
}

private struct OddsTitle: View {
    @Environment(\.theme) private var theme
    var text: String

    var body: some View {
        Text(text)
            .font(theme.type.headline)
            .foregroundStyle(theme.palette.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct OddsNote: View {
    @Environment(\.theme) private var theme
    var text: String

    var body: some View {
        Text(text)
            .font(theme.type.caption)
            .foregroundStyle(theme.palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Capsule

private struct CapsuleOddsCard: View {
    var config: EconomyConfig.Capsule
    var pity: CapsulePity

    var body: some View {
        let total = Swift.max(1, CapsuleRarity.allCases.map { config.weight($0) }.reduce(0, +))
        TCard {
            OddsTitle(text: "Capsule machine")
            OddsNote(text: "\(config.price) Terps a pull, or one free pull each day.")
            ForEach(CapsuleRarity.allCases, id: \.self) { r in
                HouseValueRow(label: r.houseLabel,
                              value: HouseFormat.percent(Double(config.weight(r)) / Double(total), digits: 0),
                              systemImage: r.houseSymbol)
            }
            OddsNote(text: "Guaranteed: an Epic or better within every \(config.epicPity) pulls, a Legendary within every \(config.legendaryPity).")
            HouseValueRow(label: "Pulls since Epic or better", value: "\(pity.sinceEpicOrBetter) of \(config.epicPity)")
            HouseValueRow(label: "Pulls since Legendary", value: "\(pity.sinceLegendary) of \(config.legendaryPity)")
            OddsNote(text: "Pulls never give a duplicate. A completed rarity borrows from the nearest rarity that still has something new, and once the whole collection is complete a capsule pays Terps: Common \(config.duplicateCommon), Rare \(config.duplicateRare), Epic \(config.duplicateEpic), Legendary \(config.duplicateLegendary).")
        }
    }
}

// MARK: - Wheel

private struct WheelOddsCard: View {
    var wheel: EconomyConfig.Wheel

    var body: some View {
        let total = Swift.max(1, wheel.segments.map(\.weight).reduce(0, +))
        TCard {
            OddsTitle(text: "Weekly wheel")
            OddsNote(text: "One free spin each week. \(wheel.segments.count) segments, sized by their real chance.")
            ForEach(Array(wheel.segments.enumerated()), id: \.offset) { _, seg in
                HouseValueRow(label: seg.capsule ? "Capsule pull" : "\(seg.terps) Terps",
                              value: "\(seg.weight) in \(total)",
                              systemImage: seg.capsule ? "capsule.lefthalf.filled" : "leaf.fill")
            }
        }
    }
}

// MARK: - Slots

private struct SlotsOddsCard: View {
    var slots: EconomyConfig.Slots

    var body: some View {
        let stops = slots.reels.first?.count ?? 0
        TCard {
            OddsTitle(text: "Terp Slots")
            OddsNote(text: "Three reels, one payline. Each reel stops on one of its \(stops) stops with equal chance; the reels show exactly that stop.")
            ForEach(SlotSymbol.allCases, id: \.self) { sym in
                HouseValueRow(label: "\(sym.houseGlyph.name) per reel", value: "\(count(sym)) of \(stops)")
            }
            OddsTitle(text: "Pays (times the bet)")
            ForEach(slots.threeOfAKind, id: \.symbol) { pay in
                HouseValueRow(label: "Three \(pay.symbol.houseGlyph.name.lowercased())s", value: "\(pay.multiplier)×")
            }
            ForEach(slots.scatterPays, id: \.count) { pay in
                HouseValueRow(label: "\(pay.count) \(slots.scatterSymbol.houseGlyph.name.lowercased())\(pay.count == 1 ? "" : "s") anywhere",
                              value: "\(pay.multiplier)×")
            }
            HouseValueRow(label: "Return over time", value: HouseFormat.percent(TerpSlots.theoreticalReturn(slots)))
            HouseValueRow(label: "Spins that pay something", value: HouseFormat.percent(TerpSlots.hitRate(slots)))
            OddsNote(text: "Same return at every bet size. No auto-spin.")
        }
    }

    private func count(_ sym: SlotSymbol) -> Int {
        slots.reels.first?.filter { $0 == sym }.count ?? 0
    }
}

// MARK: - Scratch-offs

private struct ScratchOddsCard: View {
    var scratch: EconomyConfig.Scratch

    var body: some View {
        let total = Swift.max(1, scratch.prizes.map(\.weight).reduce(0, +) + scratch.loseWeight)
        TCard {
            OddsTitle(text: "Scratch-offs")
            OddsNote(text: "\(scratch.price) Terps a card, plus one free card for each completed Daily. Three matching symbols win that symbol's prize. The whole card is decided when you get it.")
            ForEach(scratch.prizes, id: \.symbol) { prize in
                HouseValueRow(label: "Three \(prize.symbol.houseGlyph.name.lowercased())s: \(prize.prize) Terps",
                              value: "\(prize.weight) in \(total)")
            }
            HouseValueRow(label: "No match", value: "\(scratch.loseWeight) in \(total)")
            HouseValueRow(label: "Cards that win", value: HouseFormat.percent(ScratchOff.winRate(scratch)))
            HouseValueRow(label: "Return over time", value: HouseFormat.percent(ScratchOff.theoreticalReturn(scratch)))
        }
    }
}

// MARK: - Wagers

private struct WagerOddsCard: View {
    var wager: EconomyConfig.Wager

    var body: some View {
        let tiers: String = wager.stakeTiers.map { "\($0)" }.joined(separator: " / ")
        TCard {
            OddsTitle(text: "Match wagers")
            OddsNote(text: "Stakes \(tiers), at most \(Int(wager.maxStakeFraction * 100)) % of your balance, \(wager.wagersPerDay) wagered matches a day. Not on Ghost races or Keep it close.")
            OddsNote(text: "Your win chance blends an Elo estimate (bot rating, shifted \(Int(wager.chillShift)) for Chill and +\(Int(wager.legendaryShift)) for Legendary) with your real record against that bot. A win pays the stake × \(String(format: "%.2f", wager.margin)) ÷ that chance, between \(String(format: "%.2f", wager.minPayout))× and \(String(format: "%.2f", wager.maxPayout))×.")
            OddsNote(text: "A draw returns the stake; a loss loses it. A round that fails the quality gate counts as lost for the wager. Leaving a match forfeits the stake; if the app drops the match after a lost connection, it's returned.")
            OddsTitle(text: "Prop bets (one per match)")
            HouseValueRow(label: "Over / under your best round", value: "\(String(format: "%.2f", wager.overUnderPayout))×")
            HouseValueRow(label: "Clean sheet (no ease-off warning)", value: "\(String(format: "%.2f", wager.cleanSheetPayout))×")
            HouseValueRow(label: "Sweep (win every round)", value: "\(String(format: "%.1f", wager.sweepMin))–\(String(format: "%.0f", wager.sweepMax))×")
            OddsNote(text: "The over/under line is the median of your last \(wager.overUnderWindow) counted round scores (\(Int(wager.overUnderDefaultLine)) until there are \(wager.overUnderWindow)).")
        }
    }
}
