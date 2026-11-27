import SwiftUI
import TerpyKit

/// Terp Slots (§6.5): three reels, five vector glyphs in the active theme, one payline, bets 5 / 10 / 25.
/// The spin is debited, rolled and booked before the reels move; they stop left to right (a sound and a
/// haptic each) on exactly the rolled stops, showing the strip's real neighbours above and below. No
/// near-miss tuning. Hold-to-spin is allowed (spins follow each other only while a finger stays down);
/// there is no auto-spin.
struct TerpSlotsView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var bet = 10
    @State private var stops: [Int] = [0, 0, 0]
    @State private var spinningReels: [Bool] = [false, false, false]
    @State private var result: SlotsOutcome? = nil
    @State private var heldBalance: Int? = nil
    @State private var holding = false
    @State private var busy = false
    @State private var error: String? = nil
    @State private var showOdds = false
    @State private var runner: Task<Void, Never>? = nil

    var body: some View {
        let economy = EconomyHub.store(for: model)
        let reels = economy.config.slots.reels
        TScreen(id: "house.slots", title: "Terp Slots", subtitle: "Three reels · one payline", showsNavBar: true) {
            HouseRunningStop()
            if economy.houseEnabled {
                HouseBalanceLine(balance: heldBalance ?? economy.balance)
                SlotMachineWindow(reels: reels, stops: stops, spinning: spinningReels,
                                  winning: busy ? false : (result?.multiplier ?? 0) > 0)
                SlotResultLine(result: busy ? nil : result)
                betPicker(economy)
                SlotSpinControl(bet: bet, enabled: !busy && economy.balance >= bet,
                                onTap: { spinOnce() }, onHoldChanged: { holdChanged($0) })
                if economy.balance < bet {
                    Text("The balance is below this bet.")
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                }
                if let error {
                    Text(error).font(theme.type.callout).foregroundStyle(theme.palette.danger)
                }
                TButton("Odds and paytable", systemImage: "list.number", fullWidth: true) { showOdds = true }
                    .accessibilityIdentifier("house.slots.odds")
            } else {
                HouseOffNote()
            }
        }
        .onAppear { replayPending() }
        .onDisappear {
            holding = false
            runner?.cancel()
        }
        .tSheet(isPresented: $showOdds, title: "Terp Slots odds") { HouseOddsContent(games: [.slots]) }
    }

    private func betPicker(_ economy: EconomyStore) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Bet")
                .font(theme.type.caption.weight(.semibold))
                .foregroundStyle(theme.palette.textSecondary)
            TSegmented(economy.config.slots.bets, selection: $bet) { "\($0)" }
                .disabled(busy)
                .accessibilityLabel("Bet in Terps")
        }
    }

    // MARK: Spinning

    private func holdChanged(_ down: Bool) {
        holding = down
        if down { spinOnce() }
    }

    private func spinOnce() {
        guard !busy else { return }
        let economy = EconomyHub.store(for: model)
        error = nil
        let before = economy.balance
        do {
            let spin = try economy.spinSlots(bet: bet)
            heldBalance = before - bet
            busy = true
            result = spin.outcome
            let drawNumber = spin.drawNumber
            let outcome = spin.outcome
            runner = Task { await animate(outcome, drawNumber: drawNumber) }
        } catch {
            holding = false
            self.error = HouseErrorText.message(error)
        }
    }

    private func animate(_ outcome: SlotsOutcome, drawNumber: UInt64) async {
        let reels = EconomyHub.store(for: model).config.slots.reels
        if HouseFeedback.skipAnimation(theme) {
            stops = outcome.stops
            HouseFeedback.reelStop()
        } else {
            spinningReels = [true, true, true]
            let stopAt = [10, 16, 22]   // ticks of 60 ms: left, middle, right
            var tick = 0
            while spinningReels.contains(true) {
                try? await Task.sleep(for: .milliseconds(60))
                if Task.isCancelled { break }
                tick += 1
                for i in 0..<3 where spinningReels[i] {
                    if tick >= stopAt[i] {
                        stops[i] = outcome.stops[i]
                        spinningReels[i] = false
                        HouseFeedback.reelStop()
                    } else {
                        let count = Swift.max(1, reels.indices.contains(i) ? reels[i].count : 1)
                        stops[i] = (stops[i] + 1) % count
                    }
                }
            }
            stops = outcome.stops
            spinningReels = [false, false, false]
        }
        finish(outcome, drawNumber: drawNumber)
        guard !Task.isCancelled, holding else { return }
        // Hold-to-spin: the next spin starts only while the finger is still down.
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled, holding else { return }
        spinOnce()
    }

    private func finish(_ outcome: SlotsOutcome, drawNumber: UInt64) {
        busy = false
        heldBalance = nil
        if outcome.multiplier > 0, !Task.isCancelled { HouseFeedback.slotWin(multiplier: outcome.multiplier) }
        EconomyHub.store(for: model).acknowledgeReveal(drawNumber)
        HouseFeedback.announce(SlotText.spoken(outcome))
    }

    /// A spin booked before the app was closed: show its reels and result, no reroll.
    private func replayPending() {
        guard !busy else { return }
        let economy = EconomyHub.store(for: model)
        var last: (UInt64, SlotsOutcome)?
        for pending in economy.pendingReveals {
            if case .slots(let outcome) = pending.payload { last = (pending.id, outcome) }
        }
        for pending in economy.pendingReveals {
            if case .slots = pending.payload { economy.acknowledgeReveal(pending.id) }
        }
        if let last {
            stops = last.1.stops
            result = last.1
        }
    }
}

// MARK: - Wording

enum SlotText {
    static func line(_ outcome: SlotsOutcome) -> String {
        outcome.symbols.map { $0.houseGlyph.name }.joined(separator: " · ")
    }

    static func spoken(_ outcome: SlotsOutcome) -> String {
        let symbols = outcome.symbols.map { $0.houseGlyph.name }.joined(separator: ", ")
        if outcome.multiplier > 0 {
            return "\(symbols). Pays \(outcome.multiplier) times, \(outcome.payout) Terps."
        }
        return "\(symbols). No win."
    }
}

// MARK: - Machine

private struct SlotMachineWindow: View {
    @Environment(\.theme) private var theme
    var reels: [[SlotSymbol]]
    var stops: [Int]
    var spinning: [Bool]
    var winning: Bool

    var body: some View {
        let p = theme.palette
        HStack(spacing: Space.s) {
            ForEach(0..<3, id: \.self) { i in
                SlotReelColumn(strip: reels.indices.contains(i) ? reels[i] : [],
                               stop: stops.indices.contains(i) ? stops[i] : 0,
                               spinning: spinning.indices.contains(i) && spinning[i],
                               index: i)
            }
        }
        .padding(Space.m)
        .overlay {
            // The payline across the middle row.
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(winning ? p.success : p.accentText, lineWidth: winning ? 4 : 2)
                .frame(height: 64)
                .padding(.horizontal, Space.xs)
                .accessibilityHidden(true)
        }
        .themedSurface(.card)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Reels")
    }
}

private struct SlotReelColumn: View {
    @Environment(\.theme) private var theme
    var strip: [SlotSymbol]
    var stop: Int
    var spinning: Bool
    var index: Int

    var body: some View {
        let p = theme.palette
        VStack(spacing: Space.xs) {
            cell(offset: -1).opacity(0.45)
            cell(offset: 0)
            cell(offset: 1).opacity(0.45)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.xs)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.surfaceRaised.opacity(0.6)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reel \(index + 1)")
        .accessibilityValue(spinning ? "Spinning" : symbol(at: 0).map { $0.houseGlyph.name } ?? "")
    }

    private func symbol(at offset: Int) -> SlotSymbol? {
        guard !strip.isEmpty else { return nil }
        let n = strip.count
        return strip[((stop + offset) % n + n) % n]
    }

    @ViewBuilder
    private func cell(offset: Int) -> some View {
        if let s = symbol(at: offset) {
            HouseGlyph(kind: s.houseGlyph, size: offset == 0 ? 52 : 34)
                .frame(height: offset == 0 ? 56 : 38)
                .blur(radius: spinning && !theme.reduceMotion ? 1.5 : 0)
        } else {
            Color.clear.frame(height: offset == 0 ? 56 : 38)
        }
    }
}

private struct SlotResultLine: View {
    @Environment(\.theme) private var theme
    var result: SlotsOutcome?

    var body: some View {
        let p = theme.palette
        Group {
            if let result {
                if result.multiplier > 0 {
                    Label("\(SlotText.line(result)): pays \(result.multiplier)× = \(result.payout) Terps",
                          systemImage: "checkmark.seal.fill")
                        .foregroundStyle(p.textPrimary)
                } else {
                    Label("\(SlotText.line(result)): no win", systemImage: "minus.circle")
                        .foregroundStyle(p.textSecondary)
                }
            } else {
                Text(" ")
                    .accessibilityHidden(true)
            }
        }
        .font(theme.type.callout.weight(.semibold))
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 24, alignment: .leading)
        .accessibilityLabel(result.map { SlotText.spoken($0) } ?? "")
    }
}

/// Tap for one spin; press and hold to keep spinning while the finger stays down. Lifting the finger
/// ends it (the reel that is turning still lands). VoiceOver: one spin per activation.
private struct SlotSpinControl: View {
    @Environment(\.theme) private var theme
    var bet: Int
    var enabled: Bool
    var onTap: () -> Void
    var onHoldChanged: (Bool) -> Void

    var body: some View {
        let p = theme.palette
        VStack(spacing: Space.xs) {
            Label("Spin · \(bet) Terps", systemImage: "arrow.triangle.2.circlepath")
                .font(theme.type.label)
            Text("Tap, or hold to keep spinning")
                .font(theme.type.caption)
        }
        .foregroundStyle(enabled ? p.onAccent : p.textSecondary)
        .frame(maxWidth: .infinity, minHeight: 60)
        .themedSurface(.control, state: .raised, fill: enabled ? p.accent : nil)
        .contentShape(Rectangle())
        .opacity(enabled ? 1 : 0.6)
        .onTapGesture { if enabled { onTap() } }
        .onLongPressGesture(minimumDuration: 0.45, maximumDistance: 30, perform: {
            if enabled { onHoldChanged(true) }
        }, onPressingChanged: { pressing in
            if !pressing { onHoldChanged(false) }
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Spin, bet \(bet) Terps")
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(enabled ? "" : "Not available right now")
        .accessibilityAction { if enabled { onTap() } }
        .accessibilityIdentifier("house.slots.spin")
    }
}
