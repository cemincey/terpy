import SwiftUI
import TerpyKit

/// A booked capsule result waiting to be shown (§6.1 rule 5: the pull is debited, rolled and written
/// before any of this animates).
struct HouseCapsuleReveal: Equatable, Sendable {
    var id: UInt64
    var outcome: CapsuleOutcome
    var animate: Bool
}

enum CapsulePhase: Sendable, Equatable {
    case idle, dropping, cracking, revealed
}

/// Capsule machine (§6.4): 100 Terps a pull, one free pull a day, level-reward pulls. A capsule drops,
/// cracks open in its rarity's colour, and reveals the item with "Use now" and "Later". Pulls never
/// award a duplicate: once the collection is complete the capsule pays Terps instead. Needs no heat
/// cycle and no device.
struct CapsuleMachineView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var reveal: HouseCapsuleReveal? = nil
    @State private var phase: CapsulePhase = .idle
    @State private var heldBalance: Int? = nil
    @State private var error: String? = nil
    @State private var showOdds = false

    var body: some View {
        let economy = EconomyHub.store(for: model)
        TScreen(id: "house.capsule", title: "Capsule machine", subtitle: "Cosmetics for your collection",
                showsNavBar: true, mode: .laboratory) {
            if economy.houseEnabled {
                HouseBalanceLine(balance: heldBalance ?? economy.balance)
                CapsuleStage(phase: phase, rarity: reveal?.outcome.rarity)
                if let reveal, phase == .revealed {
                    CapsuleRevealCard(outcome: reveal.outcome) { close() }
                } else {
                    CapsulePullButtons(economy: economy, busy: phase != .idle) { pull($0, economy) }
                }
                if let error {
                    TNote(error, tone: .error) { self.error = nil }
                }
                CapsulePityCard(config: economy.config.capsule, pity: economy.capsulePity)
                TButton("Odds", systemImage: "list.number", fullWidth: true) { showOdds = true }
                    .accessibilityIdentifier("house.capsule.odds")
            } else {
                HouseOffNote()
            }
        }
        .onAppear { replayPending(economy: EconomyHub.store(for: model)) }
        .task(id: reveal?.id) { await play() }
        .tSheet(isPresented: $showOdds, title: "Capsule odds") { HouseOddsContent(games: [.capsule]) }
    }

    private func pull(_ payment: CapsulePayment, _ economy: EconomyStore) {
        error = nil
        let before = economy.balance
        do {
            let result = try economy.pullCapsule(payment: payment)
            heldBalance = payment == .terps ? before - economy.config.capsule.price : before
            phase = .idle
            reveal = HouseCapsuleReveal(id: result.drawNumber, outcome: result.outcome, animate: true)
        } catch {
            self.error = HouseErrorText.message(error)
        }
    }

    /// A pull booked before the app was closed is shown now instead of being rerolled.
    private func replayPending(economy: EconomyStore) {
        guard reveal == nil else { return }
        for pending in economy.pendingReveals.reversed() {
            if case .capsule(let outcome) = pending.payload {
                reveal = HouseCapsuleReveal(id: pending.id, outcome: outcome, animate: false)
                return
            }
        }
    }

    private func play() async {
        guard let current = reveal else { return }
        if current.animate && !HouseFeedback.skipAnimation(theme) {
            phase = .dropping
            try? await Task.sleep(for: .milliseconds(750))
            if Task.isCancelled { return }
            phase = .cracking
            HouseFeedback.capsuleOpen(current.outcome.rarity)
            try? await Task.sleep(for: .milliseconds(700))
            if Task.isCancelled { return }
        } else {
            HouseFeedback.capsuleOpen(current.outcome.rarity)
        }
        phase = .revealed
        heldBalance = nil
        EconomyHub.store(for: model).acknowledgeReveal(current.id)
        HouseFeedback.announce(CapsuleText.spoken(current.outcome, catalog: ProgressionHub.store(for: model).catalog))
    }

    private func close() {
        reveal = nil
        phase = .idle
        heldBalance = nil
    }
}

// MARK: - Wording

enum CapsuleText {
    static func itemName(_ outcome: CapsuleOutcome, catalog: CosmeticCatalog) -> String {
        guard let id = outcome.itemID, let item = catalog.item(id) else { return "\(outcome.rarity.houseLabel) capsule" }
        return item.name
    }

    static func kindLabel(_ outcome: CapsuleOutcome, catalog: CosmeticCatalog) -> String? {
        guard let id = outcome.itemID, let item = catalog.item(id) else { return nil }
        return item.kind.houseLabel
    }

    /// VoiceOver: rarity first, then the item and what happened.
    static func spoken(_ outcome: CapsuleOutcome, catalog: CosmeticCatalog) -> String {
        let name = itemName(outcome, catalog: catalog)
        let kind = kindLabel(outcome, catalog: catalog).map { ", \($0)" } ?? ""
        let what: String
        if outcome.itemID == nil {
            what = "Every item collected, converted to \(outcome.duplicateTerps) Terps"
        } else if outcome.isDuplicate {
            what = "Already in your collection, converted to \(outcome.duplicateTerps) Terps"
        } else {
            what = "New"
        }
        return "\(outcome.rarity.houseLabel). \(name)\(kind). \(what)."
    }
}

// MARK: - Stage

/// The machine window: the capsule drops, then cracks open in its rarity's colour. The shell is
/// neutral until it cracks, so nothing is given away early. Reduce Motion: no drop, no wobble.
struct CapsuleStage: View {
    @Environment(\.theme) private var theme
    var phase: CapsulePhase
    var rarity: CapsuleRarity?

    var body: some View {
        let p = theme.palette
        let open = phase == .cracking || phase == .revealed
        let tint: Color = open ? (rarity?.houseColor(p) ?? p.accent) : p.textSecondary
        ZStack {
            RoundedRectangle(cornerRadius: theme.featureRadius(28), style: .continuous)
                .fill(p.surfaceRaised.opacity(0.55))
                .overlay(RoundedRectangle(cornerRadius: theme.featureRadius(28), style: .continuous).stroke(p.stroke, lineWidth: 2))
                .frame(width: 200, height: 200)
            if open {
                Circle()
                    .stroke(tint, lineWidth: 6)
                    .frame(width: 150, height: 150)
                    .opacity(phase == .revealed ? 0.5 : 0.9)
                    .transition(theme.revealTransition)
            }
            CapsuleBall(top: tint, open: open)
                .offset(y: theme.featureMoves ? (phase == .idle ? -170 : 10) : 0)
                .opacity(phase == .idle ? 0 : 1)
            if phase == .idle {
                Image(systemName: "capsule.lefthalf.filled")
                    .font(.system(size: 54, weight: .regular))
                    .foregroundStyle(p.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 220)
        .clipped()
        .animation(theme.motion.springLike(response: 0.5, damping: 0.62, reducedDuration: 0.15), value: phase)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Capsule machine")
        .accessibilityValue(spokenState)
    }

    private var spokenState: String {
        switch phase {
        case .idle: "Ready"
        case .dropping: "Capsule dropping"
        case .cracking, .revealed: rarity.map { "\($0.houseLabel) capsule open" } ?? "Capsule open"
        }
    }
}

private struct CapsuleBall: View {
    @Environment(\.theme) private var theme
    var top: Color
    var open: Bool
    var diameter: CGFloat = 96

    var body: some View {
        ZStack {
            half(top, alignment: .top)
                .offset(y: open && theme.featureMoves ? -28 : 0)
                .rotationEffect(.degrees(open && theme.featureMoves ? -16 : 0))
            half(theme.palette.surface, alignment: .bottom)
                .offset(y: open && theme.featureMoves ? 14 : 0)
        }
        .frame(width: diameter, height: diameter)
    }

    private func half(_ color: Color, alignment: Alignment) -> some View {
        Circle()
            .fill(color)
            .overlay(Circle().stroke(theme.palette.textPrimary, lineWidth: 3))
            .frame(width: diameter, height: diameter)
            .mask(
                Rectangle()
                    .frame(width: diameter, height: diameter / 2)
                    .frame(width: diameter, height: diameter, alignment: alignment)
            )
    }
}

// MARK: - Buttons

private struct CapsulePullButtons: View {
    @Environment(\.theme) private var theme
    var economy: EconomyStore
    var busy: Bool
    var onPull: (CapsulePayment) -> Void

    var body: some View {
        let price = economy.config.capsule.price
        let credits = economy.freeCapsuleCredits
        VStack(spacing: Space.m) {
            if economy.freePullsLeftToday > 0 {
                TButton("Free pull", systemImage: "gift.fill", kind: .primary, fullWidth: true) { onPull(.dailyFree) }
                    .accessibilityIdentifier("house.capsule.free")
            }
            if credits > 0 {
                TButton("Level-reward pull (\(credits) left)", systemImage: "star.circle.fill", fullWidth: true) {
                    onPull(.freeCredit)
                }
                .accessibilityIdentifier("house.capsule.credit")
            }
            TButton("Pull for \(price) Terps", systemImage: "capsule.lefthalf.filled", fullWidth: true) { onPull(.terps) }
                .disabled(economy.balance < price)
                .accessibilityIdentifier("house.capsule.pay")
            if economy.balance < price, economy.freePullsLeftToday == 0, credits == 0 {
                HouseBrokeNote(balance: economy.balance, needed: price)
            }
        }
        .disabled(busy)
    }
}

// MARK: - Reveal

private struct CapsuleRevealCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var outcome: CapsuleOutcome
    var onLater: () -> Void

    var body: some View {
        let p = theme.palette
        let progression = ProgressionHub.store(for: model)
        let catalog = progression.catalog
        let equipped = outcome.itemID.map { progression.equipped.all.contains($0) } ?? false
        TCard(sticker: true, stickerShadow: outcome.rarity.houseColor(p)) {
            HStack(spacing: Space.s) {
                HouseRarityBadge(rarity: outcome.rarity)
                if !outcome.isDuplicate { TBadge("New", systemImage: "sparkles", tone: .success) }
                if outcome.pityTriggered { TBadge("Guaranteed", systemImage: "checkmark.shield") }
            }
            Text(CapsuleText.itemName(outcome, catalog: catalog))
                .font(theme.type.title)
                .foregroundStyle(p.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if let kind = CapsuleText.kindLabel(outcome, catalog: catalog) {
                Text(kind)
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
            }
            if outcome.isDuplicate {
                Label(duplicateText, systemImage: "arrow.triangle.2.circlepath")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textPrimary)
            }
            actions(progression: progression, equipped: equipped)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(CapsuleText.spoken(outcome, catalog: catalog))
        .environment(\.screenMode, .ritual)
    }

    private var duplicateText: String {
        outcome.itemID == nil
            ? "Every item collected: +\(outcome.duplicateTerps) Terps"
            : "Already in your collection: +\(outcome.duplicateTerps) Terps"
    }

    @ViewBuilder
    private func actions(progression: ProgressionStore, equipped: Bool) -> some View {
        HStack(spacing: Space.m) {
            if let id = outcome.itemID, progression.isOwned(id) {
                if equipped {
                    TBadge("In use", systemImage: "checkmark.circle.fill", tone: .success)
                } else {
                    TButton("Use now", systemImage: "checkmark", kind: .primary) {
                        progression.equip(id)
                    }
                    .accessibilityIdentifier("house.capsule.useNow")
                }
            }
            TButton(equipped ? "Done" : "Later", systemImage: "arrow.uturn.backward") { onLater() }
                .accessibilityIdentifier("house.capsule.later")
        }
    }
}

private struct CapsulePityCard: View {
    @Environment(\.theme) private var theme
    var config: EconomyConfig.Capsule
    var pity: CapsulePity

    var body: some View {
        TCard {
            HouseValueRow(label: "Pulls since Epic or better", value: "\(pity.sinceEpicOrBetter) of \(config.epicPity)",
                          systemImage: CapsuleRarity.epic.houseSymbol)
            HouseValueRow(label: "Pulls since Legendary", value: "\(pity.sinceLegendary) of \(config.legendaryPity)",
                          systemImage: CapsuleRarity.legendary.houseSymbol)
        }
    }
}

/// Shown on a game screen while the House switch is off: says so and offers the switch itself.
struct HouseOffNote: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("The House is off. You can turn it back on here or in Settings.")
                .font(theme.type.callout)
                .foregroundStyle(theme.palette.textSecondary)
            TButton("Turn the House on", systemImage: "power", kind: .primary, fullWidth: true) {
                EconomyHub.store(for: model).houseEnabled = true
            }
            .accessibilityIdentifier("house.turnOn")
        }
    }
}
