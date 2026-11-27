import SwiftUI
import TerpyKit

/// Scratch-offs (§6.6): 20 Terps a card, one free card for each completed Daily. The whole card and its
/// prize are generated and booked at purchase; scratching only uncovers it. Scratch with a finger, or use
/// "Reveal all" (VoiceOver, Reduce Motion, or just quicker). Unscratched cards survive a relaunch.
struct ScratchOffView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var cardID: String? = nil
    @State private var heldBalance: Int? = nil
    @State private var error: String? = nil
    @State private var saveNote: String? = nil
    @State private var showOdds = false

    var body: some View {
        let economy = EconomyHub.store(for: model)
        let card = cardID.flatMap { id in economy.scratchCards.first { $0.id == id } }
        TScreen(id: "house.scratch", title: "Scratch-offs", subtitle: "Match three to win that prize", showsNavBar: true, mode: .laboratory) {
            if economy.houseEnabled {
                HouseBalanceLine(balance: heldBalance ?? economy.balance)
                if let card {
                    ScratchCardView(card: card) { complete(card) }
                        .id(card.id)
                }
                if card == nil || card?.revealed == true {
                    buyButtons(economy)
                }
                if let error {
                    TNote(error, tone: .error) { self.error = nil }
                }
                if let saveNote {
                    TNote(saveNote, tone: .error) { self.saveNote = nil }
                }
                waitingCards(economy, current: cardID)
                TButton("Odds and prizes", systemImage: "list.number", fullWidth: true) { showOdds = true }
                    .accessibilityIdentifier("house.scratch.odds")
            } else {
                HouseOffNote()
            }
        }
        .onAppear {
            if cardID == nil { cardID = EconomyHub.store(for: model).unscratchedCards.first?.id }
        }
        .tSheet(isPresented: $showOdds, title: "Scratch-off odds") { HouseOddsContent(games: [.scratch]) }
    }

    @ViewBuilder
    private func buyButtons(_ economy: EconomyStore) -> some View {
        let price = economy.config.scratch.price
        VStack(spacing: Space.m) {
            if economy.freeScratchCredits > 0 {
                TButton("Free card (\(economy.freeScratchCredits) from Dailies)", systemImage: "gift.fill",
                        kind: .primary, fullWidth: true) { buy(free: true, economy) }
                    .accessibilityIdentifier("house.scratch.free")
            }
            TButton("Card for \(price) Terps", systemImage: "square.grid.3x3.fill", fullWidth: true) { buy(free: false, economy) }
                .disabled(economy.balance < price)
                .accessibilityIdentifier("house.scratch.buy")
            if economy.balance < price, economy.freeScratchCredits == 0 {
                HouseBrokeNote(balance: economy.balance, needed: price)
            }
        }
    }

    @ViewBuilder
    private func waitingCards(_ economy: EconomyStore, current: String?) -> some View {
        let others = economy.unscratchedCards.filter { $0.id != current }
        if !others.isEmpty {
            TSectionLabel(text: "Cards to scratch")
            ForEach(others) { c in
                Button { cardID = c.id } label: {
                    HouseRow(title: c.wasFree ? "Free card" : "Card",
                             subtitle: c.purchasedAt.formatted(date: .abbreviated, time: .shortened),
                             systemImage: "square.grid.3x3") { HouseChevron() }
                }
                .buttonStyle(TTapStyle())
            }
        }
    }

    private func buy(free: Bool, _ economy: EconomyStore) {
        error = nil
        let before = economy.balance
        do {
            let result = try economy.buyScratchCard(free: free)
            heldBalance = free ? before : before - economy.config.scratch.price
            cardID = result.card.id
        } catch {
            self.error = HouseErrorText.message(error)
        }
    }

    private func complete(_ card: ScratchCard) {
        let economy = EconomyHub.store(for: model)
        saveNote = nil
        do {
            try economy.markScratched(cardID: card.id)
        } catch {
            // The prize was already booked at purchase; only the "scratched" flag failed to save.
            saveNote = "The card is revealed, but saving that didn't work (\(HouseErrorText.message(error))). It may show as unscratched next time."
        }
        heldBalance = nil
        if card.prize > 0 { MomentFeedback.pattern(.win) }
        HouseFeedback.announce(ScratchText.result(card))
    }
}

enum ScratchText {
    static func result(_ card: ScratchCard) -> String {
        if let w = card.winningSymbol, card.prize > 0 {
            return "Three \(w.houseGlyph.name.lowercased())s: \(card.prize) Terps."
        }
        return "No three of a kind on this card."
    }
}

// MARK: - The card

/// A 3 × 3 card under a foil. A finger clears the foil along its path; a cell counts as uncovered once
/// it's been scratched a little, then shows in full. Winning cells get a ring and a check mark (never
/// colour alone).
struct ScratchCardView: View {
    @Environment(\.theme) private var theme
    var card: ScratchCard
    var onComplete: () -> Void

    @State private var uncovered: Set<Int> = []
    @State private var hits: [Int: Int] = [:]
    @State private var strokes: [[CGPoint]] = []
    @State private var finished = false

    private let side: CGFloat = 300
    private var cell: CGFloat { side / 3 }

    var body: some View {
        let done = finished || card.revealed
        VStack(spacing: Space.m) {
            ZStack {
                ScratchGrid(card: card, uncovered: done ? Set(0..<9) : uncovered, showWinners: done,
                            onScratchCell: { reveal($0) })
                if !done {
                    ScratchFoil(strokes: strokes, uncovered: uncovered, side: side)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .transition(theme.revealTransition)
                }
            }
            .frame(width: side, height: side)
            .contentShape(Rectangle())
            .gesture(scratchGesture, including: done ? .subviews : .all)
            .themedSurface(.card)
            .frame(maxWidth: .infinity)

            if done {
                Label(ScratchText.result(card), systemImage: card.prize > 0 ? "checkmark.seal.fill" : "minus.circle")
                    .font(theme.type.headline)
                    .foregroundStyle(theme.palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                TButton("Reveal all", systemImage: "eye", fullWidth: true) { revealAll() }
                    .accessibilityIdentifier("house.scratch.revealAll")
            }
        }
        .onAppear { finished = card.revealed }
    }

    private var scratchGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in scratch(at: value.location, starting: value.translation == .zero) }
    }

    private func scratch(at point: CGPoint, starting: Bool) {
        guard !finished, point.x >= 0, point.y >= 0, point.x < side, point.y < side else { return }
        if starting || strokes.isEmpty { strokes.append([]) }
        if strokes[strokes.count - 1].count < 400 { strokes[strokes.count - 1].append(point) }
        let i = Int(point.y / cell) * 3 + Int(point.x / cell)
        guard (0..<9).contains(i), !uncovered.contains(i) else { return }
        let n = (hits[i] ?? 0) + 1
        hits[i] = n
        if n >= 6 { reveal(i) }
    }

    private func reveal(_ i: Int) {
        guard !finished, !uncovered.contains(i) else { return }
        withAnimation(theme.reduceMotion ? nil : theme.motion.ease(0.2)) { _ = uncovered.insert(i) }
        HouseFeedback.scratch()
        if uncovered.count >= 9 { complete() }
    }

    private func revealAll() {
        guard !finished else { return }
        withAnimation(theme.reduceMotion ? nil : theme.motion.ease(0.35)) { uncovered = Set(0..<9) }
        HouseFeedback.scratch()
        complete()
    }

    private func complete() {
        guard !finished else { return }
        finished = true
        onComplete()
    }
}

private struct ScratchGrid: View {
    @Environment(\.theme) private var theme
    var card: ScratchCard
    var uncovered: Set<Int>
    var showWinners: Bool
    var onScratchCell: (Int) -> Void

    var body: some View {
        let rows: [[Int]] = [[0, 1, 2], [3, 4, 5], [6, 7, 8]]
        VStack(spacing: 0) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(row, id: \.self) { i in
                        ScratchCell(symbol: card.cells.indices.contains(i) ? card.cells[i] : nil,
                                    shown: uncovered.contains(i),
                                    winner: showWinners && card.winningSymbol != nil
                                        && card.cells.indices.contains(i) && card.cells[i] == card.winningSymbol,
                                    position: i,
                                    onScratch: { onScratchCell(i) })
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Scratch card")
    }
}

private struct ScratchCell: View {
    @Environment(\.theme) private var theme
    var symbol: ScratchSymbol?
    var shown: Bool
    var winner: Bool
    var position: Int
    var onScratch: () -> Void

    var body: some View {
        let p = theme.palette
        VStack(spacing: Space.xs) {
            if let symbol {
                HouseGlyph(kind: symbol.houseGlyph, size: 48)
                Text(symbol.houseGlyph.name)
                    .font(theme.type.caption)
                    .foregroundStyle(p.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if winner {
                RoundedRectangle(cornerRadius: theme.featureRadius(12), style: .continuous)
                    .stroke(p.success, lineWidth: 4)
                    .padding(Space.xs)
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(p.success)
                    .background(Circle().fill(p.background))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(Space.s)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Row \(position / 3 + 1), column \(position % 3 + 1)")
        .accessibilityValue(spoken)
        .accessibilityAction(named: "Scratch") { if !shown { onScratch() } }
    }

    private var spoken: String {
        guard shown, let symbol else { return "Covered" }
        return winner ? "\(symbol.houseGlyph.name), winning match" : symbol.houseGlyph.name
    }
}

/// The foil: drawn over the grid, cleared along the finger's strokes and over uncovered cells.
private struct ScratchFoil: View {
    @Environment(\.theme) private var theme
    var strokes: [[CGPoint]]
    var uncovered: Set<Int>
    var side: CGFloat

    var body: some View {
        let p = theme.palette
        let foilA = p.accent2
        let foilB = p.accent
        let cell = side / 3
        ZStack {
            Canvas { ctx, size in
                if theme.surface == .plate {
                    ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(p.accent))
                } else {
                    ctx.fill(Path(CGRect(origin: .zero, size: size)),
                             with: .linearGradient(Gradient(colors: [foilA, foilB]),
                                                   startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
                }
                ctx.blendMode = .clear
                for stroke in strokes where stroke.count > 1 {
                    var path = Path()
                    path.addLines(stroke)
                    ctx.stroke(path, with: .color(.black),
                               style: StrokeStyle(lineWidth: 30, lineCap: .round, lineJoin: .round))
                }
                for i in uncovered {
                    let r = CGRect(x: CGFloat(i % 3) * cell, y: CGFloat(i / 3) * cell, width: cell, height: cell)
                    ctx.fill(Path(r), with: .color(.black))
                }
            }
            if strokes.isEmpty && uncovered.isEmpty {
                Label("Scratch here", systemImage: "hand.draw")
                    .font(theme.type.headline)
                    .foregroundStyle(p.onAccent)
            }
        }
        .frame(width: side, height: side)
    }
}
