import SwiftUI
import TerpyKit

// Faceoff wagers and prop bets (v1.1 §6.3), shown on the pre-match card and the match result. Play
// money only. Hidden for Ghost races, for Keep it close, and whenever the House switch is off. Wagers
// never change bot behaviour, scoring or rating, and nothing here starts heat.

/// The stake and prop bet the owner has picked on the pre-round card but not placed yet. It lives on the
/// pre-round screen so the primary Ready button can book it, or ask, instead of dropping it silently.
struct WagerDraft: Equatable {
    var stake = 0
    var prop: PropBetKind? = nil
    var propStake = 0
}

/// Pre-match card: a compact stake picker, one optional prop bet, and the placed wager once booked.
struct HouseWagerCard: View {
    @Environment(AppModel.self) private var model
    var store: FaceoffStore
    @Binding var draft: WagerDraft

    var body: some View {
        let economy = EconomyHub.store(for: model)
        if economy.houseEnabled, let match = store.match, let persona = match.persona, Self.wagerable(match, model: model) {
            if let wager = economy.openWager(matchID: store.matchID) {
                HouseWagerPlacedCard(wager: wager)
            } else if match.rounds.isEmpty,
                      let quote = economy.quote(botID: persona.id, difficulty: match.config.difficulty) {
                HouseWagerPicker(store: store, quote: quote, draft: $draft)
            }
        } else if !economy.houseEnabled, let match = store.match, match.persona != nil,
                  match.rounds.isEmpty, Self.wagerable(match, model: model) {
            // R14: the switch that brings wagers back sits here, so the pre-round card never hides a
            // feature and leaves the owner hunting for Settings.
            HouseOffInline { economy.houseEnabled = true }
        }
    }

    /// The picked stake when the picker is on screen, a stake is chosen and nothing is booked yet.
    @MainActor
    static func unplacedStake(_ draft: WagerDraft, store: FaceoffStore, model: AppModel) -> Int? {
        let economy = EconomyHub.store(for: model)
        guard draft.stake > 0, economy.houseEnabled, let match = store.match, match.persona != nil,
              match.rounds.isEmpty, wagerable(match, model: model),
              economy.openWager(matchID: store.matchID) == nil,
              economy.allowedStakes.contains(draft.stake) else { return nil }
        return draft.stake
    }

    /// Book the draft. Returns a plain-words refusal, or nil when the wager is placed.
    @MainActor
    static func place(_ draft: WagerDraft, store: FaceoffStore, model: AppModel) -> String? {
        let economy = EconomyHub.store(for: model)
        guard let match = store.match, let persona = match.persona,
              let quote = economy.quote(botID: persona.id, difficulty: match.config.difficulty) else {
            return "There's no wager available for this match."
        }
        let scores = store.countedRoundScores
        let request: PropBetRequest? = draft.prop.flatMap { kind in
            draft.propStake > 0 ? PropBetRequest(kind: kind, stake: draft.propStake, recentCountedScores: scores) : nil
        }
        do {
            try economy.placeWager(matchID: store.matchID, stake: draft.stake, quote: quote, prop: request,
                                   context: RewardsHub.coordinator(for: model).wagerContext(for: match))
            FeedbackCenter.send(.touchDown)
            HouseFeedback.announce("Wager placed. Stake \(draft.stake) Terps.")
            return nil
        } catch {
            return HouseErrorText.message(error)
        }
    }

    /// Not Ghost, not Keep it close (§6.3).
    static func wagerable(_ match: FaceoffMatch, model: AppModel) -> Bool {
        let ctx = RewardsHub.coordinator(for: model).wagerContext(for: match)
        return !ctx.isGhost && !ctx.keepItClose
    }
}

/// R14: the pre-round card's own switch for a House that is off. One line, one tap, no Settings trip.
private struct HouseOffInline: View {
    @Environment(\.theme) private var theme
    var turnOn: () -> Void

    var body: some View {
        let p = theme.palette
        TCard {
            HStack(spacing: Space.s) {
                Image(systemName: "dice")
                    .foregroundStyle(p.textSecondary)
                    .accessibilityHidden(true)
                Text("Wagers are off. The House is play money only.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.s)
                Button(action: turnOn) {
                    Text("Turn on")
                        .font(theme.type.caption.weight(.bold))
                        .foregroundStyle(p.accentText)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TTapStyle())
                .accessibilityHint("Turns the House back on so you can wager on this match")
                .accessibilityIdentifier("house.turnOnInline")
            }
        }
    }
}

private struct HouseWagerPicker: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var store: FaceoffStore
    var quote: WagerQuote
    @Binding var draft: WagerDraft
    @State private var error: String? = nil

    private var stake: Int {
        get { draft.stake }
        nonmutating set { draft.stake = newValue }
    }
    private var prop: PropBetKind? {
        get { draft.prop }
        nonmutating set { draft.prop = newValue }
    }
    private var propStake: Int {
        get { draft.propStake }
        nonmutating set { draft.propStake = newValue }
    }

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
                TNote(error, tone: .error) { self.error = nil }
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
        TButton("Place wager", systemImage: "checkmark.circle", fullWidth: true) { place() }
            .disabled(!model.device.isConnected)
            .accessibilityIdentifier("faceoff.wager.place")
        if !model.device.isConnected {
            WagerNote(text: "Connect your Proxy or turn on Demo mode first.")
        } else {
            WagerNote(text: "Not placed yet. Tap Place wager, or Ready will ask before it starts.")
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

    /// Counted round scores, oldest first. The line shown here and the line `placeWager` stores both come from this.
    private var recentBestRounds: [Double] { store.countedRoundScores }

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

    private func place() {
        error = nil
        error = HouseWagerCard.place(draft, store: store, model: model)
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
                    .onAppear { HouseFeedback.announce(Self.mainText(record)) }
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
              let quote = economy.quote(botID: persona.id, difficulty: next.config.difficulty) else {
            store.wagerNotice = "Double or nothing wasn't placed, so this rematch has no wager."
            return
        }
        do {
            _ = try economy.placeDoubleOrNothing(after: previous, matchID: store.matchID, quote: quote,
                                             context: RewardsHub.coordinator(for: model).wagerContext(for: next))
            HouseFeedback.announce("Double or nothing placed.")
        } catch {
            // The rematch has already started on the pre-round card, which shows this note.
            store.wagerNotice = "Double or nothing wasn't placed: \(HouseErrorText.message(error)) This rematch has no wager."
        }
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
            HStack(spacing: Space.s) { chips }
            VStack(alignment: .leading, spacing: Space.s) { chips }
        }
        .accessibilityElement(children: .contain)
    }

    private var chips: some View {
        ForEach(options, id: \.self) { option in
            TButton(label(option), kind: .chip, isSelected: option == selected) {
                onSelect(option)
            }
        }
    }
}
