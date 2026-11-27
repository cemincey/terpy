import SwiftUI
import TerpyKit

/// The House (v1.1 §6.7): a sixth destination, reached from the 1v1 tab header and under the Home Today
/// card (it is not a tab). Balance with a count-up, today's earn progress against the paid-match cap,
/// the freebies, the three games, the ledger, Odds and play-money statistics. Says once, plainly:
/// "Play money. No cash value."
///
/// Rules (§6.1): no purchases, no ads, no timers on offers, no "last chance", no notifications inviting
/// play. The luck games need no heat cycle and work with no device connected. Nothing here starts heat.
struct HouseView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var showOdds = false

    var body: some View {
        let economy = EconomyHub.store(for: model)
        TScreen(id: "house", title: "The House", subtitle: "Play money. No cash value.", showsNavBar: true, mode: .laboratory) {
            if economy.houseEnabled {
                HouseBalanceCard(economy: economy)
                HouseEarnTodayCard(economy: economy)
                HouseFreebiesSection(economy: economy)
                HouseGamesSection(economy: economy)
                HouseStatsCard(stats: economy.stats)
                HouseLedgerSection(economy: economy)
                TButton("Odds for every game", systemImage: "list.number", fullWidth: true) { showOdds = true }
                    .accessibilityIdentifier("house.odds")
            } else {
                HouseOffCard()
            }
        }
        .onAppear {
            // Idempotent within a local day: rolls the day and pays the stipend if one is due.
            RewardsHub.coordinator(for: model).appOpened()
        }
        .tSheet(isPresented: $showOdds, title: "Odds") {
            HouseOddsContent(games: HouseGame.allCases)
        }
    }
}

// MARK: - Balance

private struct HouseBalanceCard: View {
    @Environment(\.theme) private var theme
    var economy: EconomyStore

    var body: some View {
        let p = theme.palette
        TCard(sticker: true, stickerShadow: p.accent2) {
            HStack {
                Text("Balance")
                    .font(theme.type.caption.weight(.semibold))
                    .foregroundStyle(p.textSecondary)
                Spacer()
                if economy.isDemo {
                    // Demo mode plays on a separate in-memory wallet; the real one is untouched.
                    TBadge("Demo wallet", systemImage: "play.circle")
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                HouseBalanceCounter(balance: economy.balance)
                Text("Terps")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textSecondary)
                    .accessibilityHidden(true)
            }
            if let stipend = economy.lastStipend {
                Label("Topped up by \(stipend.amount) for today, so the balance starts at \(stipend.balanceAfter).",
                      systemImage: "arrow.up.circle")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
            if let err = economy.saveError {
                TNote(err, tone: .error)
            }
        }
        .accessibilityElement(children: .combine)
        .onDisappear { economy.clearStipendNotice() }
    }
}

// MARK: - Earned today

private struct HouseEarnTodayCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var economy: EconomyStore

    var body: some View {
        let p = theme.palette
        let cap = economy.config.earn.paidMatchesPerDay
        let left = ProgressionHub.store(for: model).paidMatchesLeftToday
        let used = Swift.max(0, cap - left)
        TCard {
            Text("Earned today")
                .font(theme.type.headline)
                .foregroundStyle(p.textPrimary)
            HouseValueRow(label: "Terps from technique and cadence", value: "\(earnedToday)", systemImage: "leaf.fill")
            HouseValueRow(label: "Paid matches", value: "\(used) of \(cap)", systemImage: "figure.fencing")
            HouseProgressBar(fraction: cap > 0 ? Double(used) / Double(cap) : 0)
            Text("Match Terps pay for the first \(cap) matches of a day. The Daily, quests, care, levels and ranks aren't capped.")
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// Sum of today's earn entries (match, Daily, quests, care, levels, rank).
    private var earnedToday: Int {
        var total = 0
        for e in economy.house.ledger.entries.reversed() {
            guard Calendar.current.isDateInToday(e.time) else { break }
            if e.kind.houseIsEarning { total += e.amount }
        }
        return total
    }
}

// MARK: - Freebies

private struct HouseFreebiesSection: View {
    @Environment(\.theme) private var theme
    var economy: EconomyStore

    var body: some View {
        TSectionLabel(text: "Free today")
        VStack(spacing: Space.m) {
            NavigationLink { CapsuleMachineView() } label: {
                HouseRow(title: "Free capsule pull", subtitle: pullStatus, systemImage: "gift.fill") {
                    statusBadge(economy.freePullsLeftToday > 0 || economy.freeCapsuleCredits > 0)
                }
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("house.freePull")
            NavigationLink { PrizeWheelView() } label: {
                HouseRow(title: "Weekly wheel",
                         subtitle: economy.wheelSpinAvailable ? "One free spin each week" : "Spun this week · back next week",
                         systemImage: "circle.dashed") {
                    statusBadge(economy.wheelSpinAvailable)
                }
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("house.wheel")
            if economy.freeScratchCredits > 0 {
                NavigationLink { ScratchOffView() } label: {
                    HouseRow(title: "Free scratch cards",
                             subtitle: "\(economy.freeScratchCredits) from completed Dailies",
                             systemImage: "square.grid.3x3.fill") { HouseChevron() }
                }
                .buttonStyle(TTapStyle())
            }
        }
    }

    private var pullStatus: String {
        let daily = economy.freePullsLeftToday > 0 ? "Today's free pull is available" : "Today's free pull is used · back tomorrow"
        let credits = economy.freeCapsuleCredits
        guard credits > 0 else { return daily }
        return daily + " · \(credits) level-reward pull\(credits == 1 ? "" : "s")"
    }

    @ViewBuilder
    private func statusBadge(_ available: Bool) -> some View {
        if available {
            TBadge("Free", systemImage: "checkmark.circle.fill", tone: .success)
        } else {
            TBadge("Used", systemImage: "checkmark")
        }
    }
}

// MARK: - Games

private struct HouseGamesSection: View {
    var economy: EconomyStore

    var body: some View {
        let c = economy.config
        TSectionLabel(text: "Games")
        VStack(spacing: Space.m) {
            NavigationLink { CapsuleMachineView() } label: {
                HouseRow(title: "Capsule machine", subtitle: "\(c.capsule.price) Terps a pull · cosmetics",
                         systemImage: "capsule.lefthalf.filled") { HouseChevron() }
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("house.capsule")
            NavigationLink { TerpSlotsView() } label: {
                HouseRow(title: "Terp Slots",
                         subtitle: slotsSubtitle(c.slots.bets),
                         systemImage: "square.split.1x2.fill") { HouseChevron() }
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("house.slots")
            NavigationLink { ScratchOffView() } label: {
                HouseRow(title: "Scratch-offs", subtitle: "\(c.scratch.price) Terps a card · match three",
                         systemImage: "square.grid.3x3.fill") { HouseChevron() }
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("house.scratch")
        }
    }

    private func slotsSubtitle(_ bets: [Int]) -> String {
        let list: String = bets.map { "\($0)" }.joined(separator: " / ")
        return "Bets \(list) · one payline"
    }
}

// MARK: - Statistics

private struct HouseStatsCard: View {
    @Environment(\.theme) private var theme
    var stats: HouseStats

    var body: some View {
        TSectionLabel(text: "Play-money stats")
        TCard {
            HouseValueRow(label: "Biggest win", value: "\(stats.biggestWin) Terps", systemImage: "trophy.fill")
            HouseValueRow(label: "Total staked on matches", value: "\(stats.totalWagered) Terps", systemImage: "figure.fencing")
            HouseValueRow(label: "Matches wagered", value: "\(stats.wagersPlaced)", systemImage: "number")
            HouseValueRow(label: "Capsule pulls", value: "\(stats.capsulePulls)", systemImage: "capsule.lefthalf.filled")
            HouseValueRow(label: "Wheel spins", value: "\(stats.wheelSpins)", systemImage: "circle.dashed")
            HouseValueRow(label: "Slot spins", value: "\(stats.slotsSpins)", systemImage: "square.split.1x2.fill")
            HouseValueRow(label: "Scratch cards", value: "\(stats.scratchCards)", systemImage: "square.grid.3x3.fill")
        }
    }
}

// MARK: - Ledger

private struct HouseLedgerSection: View {
    @Environment(\.theme) private var theme
    var economy: EconomyStore

    var body: some View {
        let recent = economy.recentLedger(3)
        TSectionLabel(text: "Ledger")
        TCard {
            ForEach(recent) { entry in
                HouseLedgerRow(entry: entry)
            }
            if recent.isEmpty {
                Text("Nothing yet.")
                    .font(theme.type.callout)
                    .foregroundStyle(theme.palette.textSecondary)
                    .environment(\.screenMode, .ritual)
            }
            NavigationLink { HouseLedgerView() } label: {
                HStack {
                    Text("Last 50 entries")
                        .font(theme.type.callout.weight(.semibold))
                        .foregroundStyle(theme.palette.textPrimary)
                    Spacer()
                    HouseChevron()
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("house.ledger")
        }
    }
}

/// The ledger: the last 50 entries, newest first.
struct HouseLedgerView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let economy = EconomyHub.store(for: model)
        let entries = economy.recentLedger(50)
        TScreen(id: "house.ledger", title: "Ledger", subtitle: "Last \(entries.count) entries · balance after each",
                showsNavBar: true, mode: .laboratory) {
            TCard {
                ForEach(entries) { entry in
                    HouseLedgerRow(entry: entry)
                }
            }
        }
    }
}

struct HouseLedgerRow: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicType
    var entry: LedgerEntry

    var body: some View {
        let p = theme.palette
        let ax = dynamicType.isAccessibilitySize
        let layout = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.m))
        layout {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(entry.kind.houseLabel)
                    .font(theme.type.callout)
                    .foregroundStyle(p.textPrimary)
                Text(entry.time.formatted(date: .abbreviated, time: .shortened))
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
            if !ax { Spacer(minLength: Space.s) }
            VStack(alignment: ax ? .leading : .trailing, spacing: Space.xs) {
                Text(HouseFormat.signed(entry.amount))
                    .font(theme.type.numeralsSmall)
                    .foregroundStyle(p.textPrimary)
                Text("= \(entry.balanceAfter)")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .monospacedDigit()
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.kind.houseLabel), \(HouseFormat.spokenSigned(entry.amount))")
        .accessibilityValue("Balance \(entry.balanceAfter), \(entry.time.formatted(date: .abbreviated, time: .shortened))")
    }
}

// MARK: - Off

private struct HouseOffCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        TCard {
            Label("The House is off", systemImage: "dice")
                .font(theme.type.headline)
                .foregroundStyle(theme.palette.textPrimary)
            Text("XP, stickers and level cosmetics work either way. Turn the House back on here, or any time in Settings.")
                .font(theme.type.callout)
                .foregroundStyle(theme.palette.textSecondary)
            TButton("Turn the House on", systemImage: "power", kind: .primary, fullWidth: true) {
                EconomyHub.store(for: model).houseEnabled = true
            }
            .accessibilityIdentifier("house.turnOn")
        }
    }
}
