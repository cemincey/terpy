import SwiftUI
import TerpyKit

// Faceoff wagers and prop bets (v1.1 §6.3), shown on the pre-match card and the match result. Play
// money only. Hidden for Ghost races, for Keep it close, and whenever the House switch is off. Wagers
// never change bot behaviour, scoring or rating, and nothing here starts heat.

/// Pre-match card: a compact stake picker, one optional prop bet, and the placed wager once booked.
struct HouseWagerCard: View {
    @Environment(AppModel.self) private var model
    var store: FaceoffStore

    var body: some View {
        let economy = EconomyHub.store(for: model)
        if economy.houseEnabled, let match = store.match, let persona = match.persona, Self.wagerable(match, model: model) {
            if let wager = economy.openWager(matchID: store.matchID) {
                HouseWagerPlacedCard(wager: wager)
            } else if match.rounds.isEmpty,
                      let quote = economy.quote(botID: persona.id, difficulty: match.config.difficulty) {
                HouseWagerPicker(store: store, quote: quote)
            }
        }
    }

    /// Not Ghost, not Keep it close (§6.3).
    static func wagerable(_ match: FaceoffMatch, model: AppModel) -> Bool {
        let ctx = RewardsHub.coordinator(for: model).wagerContext(for: match)
        return !ctx.isGhost && !ctx.keepItClose
    }
}

private struct HouseWagerPicker: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var store: FaceoffStore
    var quote: WagerQuote
    @State private var stake = 0
    @State private var prop: PropBetKind? = nil
    @State private var propStake = 0
    @State private var error: String? = nil

    var body: some View {
        let economy = EconomyHub.store(for: model)
        let p = theme.palette
        TCard {
            HStack(alignment: .firstTextBaseline) {
                Label("Wager", systemImage: "dice")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                Spacer()
                Text("\(economy.balance) Terps")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
            if economy.wagersRemainingToday == 0 {
                WagerNote(text: "Today's \(economy.config.wager.wagersPerDay) wagered matches are used.")
            } else if economy.allowedStakes.isEmpty {
                WagerNote(text: "Stakes are capped at a quarter of the balance, so there's no stake available right now.")
            } else {
                stakeChips(economy.allowedStakes)
                if stake > 0 { stakeDetails(economy) }
            }
            if let error {
                Text(error).font(theme.type.caption).foregroundStyle(p.danger)
            }
        }
        .onChange(of: stake) { _, _ in fixPropStake(economy: EconomyHub.store(for: model)) }
    }

    private func stakeChips(_ allowed: [Int]) -> some View {
        WagerChipRow(options: [0] + allowed, selected: stake, label: { $0 == 0 ? "No wager" : "\($0)" }) { stake = $0 }
            .accessibilityLabel("Stake")
    }

    @ViewBuilder
    private func stakeDetails(_ economy: EconomyStore) -> some View {
        let p = theme.palette
        Text("Stake \(stake) → win pays \(quote.payout(stake: stake))")
            .font(theme.type.numerals)
            .foregroundStyle(p.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel("Stake \(stake) Terps, a win pays \(quote.payout(stake: stake)) Terps")
        WagerNote(text: "Odds \(HouseFormat.odds(hundredths: quote.oddsHundredths)). A draw returns the stake; leaving the match forfeits it.")
        propSection(economy)
        TButton("Place wager", systemImage: "checkmark.circle", fullWidth: true) { place(economy) }
            .disabled(!model.device.isConnected)
            .accessibilityIdentifier("faceoff.wager.place")
        if !model.device.isConnected {
            WagerNote(text: "Connect your Proxy or turn on Demo mode first.")
        }
    }

    @ViewBuilder
    private func propSection(_ economy: EconomyStore) -> some View {
        let kinds: [PropBetKind?] = [nil] + PropBetKind.allCases.map { Optional($0) }
        Text("Prop bet (optional, one per match)")
            .font(theme.type.caption.weight(.semibold))
            .foregroundStyle(theme.palette.textSecondary)
        WagerChipRow(options: kinds, selected: prop, label: { $0?.houseLabel ?? "None" }) { prop = $0; fixPropStake(economy: economy) }
            .accessibilityLabel("Prop bet")
        if let prop {
            let room = propTiers(economy)
            WagerNote(text: propDescription(prop, economy))
            if room.isEmpty {
                WagerNote(text: "No room for a prop stake inside a quarter of the balance.")
            } else {
                WagerChipRow(options: room, selected: propStake, label: { "\($0)" }) { propStake = $0 }
                    .accessibilityLabel("Prop stake")
                if propStake > 0 {
                    Text("Prop \(propStake) → pays \(WagerOdds.payout(stake: propStake, oddsHundredths: propHundredths(prop, economy)))")
                        .font(theme.type.callout.weight(.semibold))
                        .foregroundStyle(theme.palette.textPrimary)
                }
            }
        }
    }

    // MARK: Prop maths (fixed odds from Economy.json)

    private var recentBestRounds: [Double] {
        let window = EconomyHub.store(for: model).config.wager.overUnderWindow
        return Array(store.history.filter(\.rated).prefix(window).reversed().map(\.bestRoundScore))
    }

    private func propHundredths(_ kind: PropBetKind, _ economy: EconomyStore) -> Int {
        let w = economy.config.wager
        switch kind {
        case .over, .under: return WagerOdds.hundredths(w.overUnderPayout)
        case .cleanSheet: return WagerOdds.hundredths(w.cleanSheetPayout)
        case .sweep: return WagerOdds.sweepHundredths(p: quote.p, config: w)
        }
    }

    private func propDescription(_ kind: PropBetKind, _ economy: EconomyStore) -> String {
        let odds = HouseFormat.odds(hundredths: propHundredths(kind, economy))
        let line = HouseFormat.line(WagerOdds.overUnderLine(recentCountedScores: recentBestRounds, config: economy.config.wager))
        switch kind {
        case .over: return "Over \(line): your best counted round scores above \(line). Pays \(odds)."
        case .under: return "Under \(line): your best counted round stays below \(line). Pays \(odds)."
        case .cleanSheet: return "Clean sheet: no ease-off warning all match. Pays \(odds)."
        case .sweep: return "Sweep: you win every round. Pays \(odds)."
        }
    }

    private func propTiers(_ economy: EconomyStore) -> [Int] {
        let cap = WagerOdds.maxStake(balance: economy.balance, config: economy.config.wager)
        return economy.config.wager.stakeTiers.filter { stake + $0 <= cap && stake + $0 <= economy.balance }
    }

    private func fixPropStake(economy: EconomyStore) {
        let room = propTiers(economy)
        if prop == nil || !room.contains(propStake) { propStake = room.first ?? 0 }
    }

    private func place(_ economy: EconomyStore) {
        guard let match = store.match else { return }
        error = nil
        let request: PropBetRequest? = prop.flatMap { kind in
            propStake > 0 ? PropBetRequest(kind: kind, stake: propStake, recentCountedScores: recentBestRounds) : nil
        }
        do {
            try economy.placeWager(matchID: store.matchID, stake: stake, quote: quote, prop: request,
                                   context: RewardsHub.coordinator(for: model).wagerContext(for: match))
            Haptics.selection()
        } catch {
            self.error = HouseErrorText.message(error)
        }
    }
}

/// The wager on this match, once booked.
private struct HouseWagerPlacedCard: View {
    @Environment(\.theme) private var theme
    var wager: HouseWager

    var body: some View {
        let p = theme.palette
        TCard {
            Label(wager.isDoubleOrNothing ? "Double or nothing placed" : "Wager placed", systemImage: "checkmark.seal.fill")
                .font(theme.type.headline)
                .foregroundStyle(p.textPrimary)
            Text("Stake \(wager.stake) → win pays \(wager.potentialPayout)")
                .font(theme.type.numeralsSmall)
                .foregroundStyle(p.textPrimary)
            if let prop = wager.prop {
                Text(propLine(prop))
                    .font(theme.type.callout)
                    .foregroundStyle(p.textPrimary)
            }
            WagerNote(text: "Leaving the match forfeits the stake. A dropped connection returns it.")
        }
        .accessibilityElement(children: .combine)
    }

    private func propLine(_ prop: PropBet) -> String {
        let line = prop.line.map { " \(HouseFormat.line($0))" } ?? ""
        let pays = WagerOdds.payout(stake: prop.stake, oddsHundredths: prop.oddsHundredths)
        return "Prop: \(prop.kind.houseLabel)\(line) · \(prop.stake) → pays \(pays)"
    }
}

// MARK: - Result screen

/// The settlement line on the match result (the wager was settled before this screen showed).
struct HouseWagerSettlementLine: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var store: FaceoffStore

    var body: some View {
        let economy = EconomyHub.store(for: model)
        if economy.houseEnabled, let record = economy.wagerRecord(matchID: store.matchID) {
            let s = record.settlement
            let w = record.wager
            TCard {
                Label(Self.mainText(record), systemImage: s.result == .won ? "checkmark.seal.fill" : "dice")
                    .font(theme.type.headline)
                    .foregroundStyle(theme.palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let prop = w.prop, let r = s.propResult {
                    Text(Self.propText(prop, r, credited: s.propCredited))
                        .font(theme.type.callout)
                        .foregroundStyle(theme.palette.textPrimary)
                }
                Text("Net \(HouseFormat.signed(s.net(stake: w.stake, propStake: w.prop?.stake ?? 0))) Terps")
                    .font(theme.type.numeralsSmall)
                    .foregroundStyle(theme.palette.textSecondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    static func mainText(_ r: WagerRecord) -> String {
        let stake = r.wager.stake
        switch r.settlement.result {
        case .won: return "Wager won: \(stake) staked, \(r.settlement.credited) paid"
        case .drawn: return "Draw: your \(stake) stake is back"
        case .lost: return "Wager lost: \(stake) Terps"
        case .refunded: return "Wager returned: \(stake) Terps"
        }
    }

    static func propText(_ prop: PropBet, _ r: PropResult, credited: Int) -> String {
        let name = prop.kind.houseLabel
        switch r {
        case .won: return "Prop (\(name)) won: pays \(credited)"
        case .lost: return "Prop (\(name)) lost: \(prop.stake)"
        case .push: return "Prop (\(name)) landed on the line: \(prop.stake) back"
        case .refunded: return "Prop (\(name)) returned: \(prop.stake)"
        }
    }
}

/// After a wagered win, the Rematch button's quiet second option (§6.3): stakes exactly the winnings on
/// the rematch. No prompt, no animation, no timer. Counts toward the daily wager limit.
struct HouseDoubleOrNothingButton: View {
    @Environment(AppModel.self) private var model
    var store: FaceoffStore

    var body: some View {
        let economy = EconomyHub.store(for: model)
        if economy.houseEnabled, model.device.isConnected, let match = store.match, match.persona != nil,
           HouseWagerCard.wagerable(match, model: model),
           let stake = economy.doubleOrNothingStake(after: store.matchID) {
            TButton("Rematch, double or nothing (\(stake))", systemImage: "arrow.clockwise", fullWidth: true) {
                rematchDoubleOrNothing()
            }
            .accessibilityLabel("Rematch, double or nothing")
            .accessibilityValue("Stakes your \(stake) Terps winnings")
            .accessibilityIdentifier("faceoff.rematch.double")
        }
    }

    private func rematchDoubleOrNothing() {
        let economy = EconomyHub.store(for: model)
        let previous = store.matchID
        store.rematch()
        guard store.matchID != previous, let next = store.match, let persona = next.persona,
              let quote = economy.quote(botID: persona.id, difficulty: next.config.difficulty) else { return }
        _ = try? economy.placeDoubleOrNothing(after: previous, matchID: store.matchID, quote: quote,
                                              context: RewardsHub.coordinator(for: model).wagerContext(for: next))
    }
}

// MARK: - Small pieces

private struct WagerNote: View {
    @Environment(\.theme) private var theme
    var text: String

    var body: some View {
        Text(text)
            .font(theme.type.caption)
            .foregroundStyle(theme.palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Chips that wrap onto a second line when they don't fit.
private struct WagerChipRow<Option: Hashable>: View {
    var options: [Option]
    var selected: Option
    var label: (Option) -> String
    var onSelect: (Option) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { chips }
            VStack(alignment: .leading, spacing: 8) { chips }
        }
        .accessibilityElement(children: .contain)
    }

    private var chips: some View {
        ForEach(options, id: \.self) { option in
            TButton(label(option), kind: .chip, isSelected: option == selected) {
                onSelect(option)
                Haptics.selection()
            }
        }
    }
}
