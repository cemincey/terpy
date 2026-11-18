import Foundation

/// What a ledger entry is for (§6.2). Raw values are persisted; never rename one.
public enum LedgerKind: String, Codable, Sendable, CaseIterable {
    case start
    case stipend
    case matchTechnique
    case matchResult
    case dailyChallenge
    case weeklyQuest
    case careTask
    case levelUp
    case rankUp
    case wagerStake
    case wagerWin
    case wagerRefund
    case wagerLoss
    case propStake
    case propWin
    case propRefund
    case propLoss
    case capsulePull
    case capsuleDuplicate
    case wheelPrize
    case slotsBet
    case slotsWin
    case scratchBuy
    case scratchWin
    case adjustment
}

public struct LedgerEntry: Codable, Sendable, Equatable, Identifiable {
    /// 1-based sequence number, strictly increasing.
    public let id: Int
    public let time: Date
    public let kind: LedgerKind
    /// Signed Terps; 0 is allowed (e.g. a lost wager's settlement marker).
    public let amount: Int
    public let balanceAfter: Int
    /// Unique per entry. Posting a reference that already exists is a no-op (idempotence).
    public let reference: String
}

public enum LedgerPostResult: Sendable, Equatable {
    case posted(LedgerEntry)
    /// The reference was already in the ledger; nothing changed.
    case duplicate(LedgerEntry)
    /// The entry would have made the balance negative; nothing changed.
    case insufficientFunds(balance: Int, needed: Int)

    public var entry: LedgerEntry? {
        switch self {
        case .posted(let e), .duplicate(let e): return e
        case .insufficientFunds: return nil
        }
    }

    public var isPosted: Bool {
        if case .posted = self { return true }
        return false
    }
}

/// Append-only Terps ledger (§6.2). The balance is derived from the entries, never stored on
/// its own, and can never go negative. Only `entries` are persisted; the balance and the
/// reference index are rebuilt on decode.
public struct EconomyLedger: Codable, Sendable, Equatable {
    public private(set) var entries: [LedgerEntry] = []
    public private(set) var balance: Int = 0
    private var referenceIndex: [String: Int] = [:]

    public init() {}

    public func contains(reference: String) -> Bool { referenceIndex[reference] != nil }

    public func entry(reference: String) -> LedgerEntry? {
        referenceIndex[reference].map { entries[$0] }
    }

    /// Append one entry. Duplicate references and overdrafts change nothing.
    @discardableResult
    public mutating func post(_ kind: LedgerKind, amount: Int, reference: String, at time: Date) -> LedgerPostResult {
        if let i = referenceIndex[reference] { return .duplicate(entries[i]) }
        let after = balance + amount
        guard after >= 0 else { return .insufficientFunds(balance: balance, needed: -amount) }
        let e = LedgerEntry(id: (entries.last?.id ?? 0) + 1, time: time, kind: kind, amount: amount,
                            balanceAfter: after, reference: reference)
        referenceIndex[reference] = entries.count
        entries.append(e)
        balance = after
        return .posted(e)
    }

    /// Most recent first.
    public func recent(_ count: Int) -> [LedgerEntry] {
        Array(entries.suffix(Swift.max(0, count)).reversed())
    }

    /// Sum of all entry amounts (equals `balance` for a consistent ledger).
    public var sumOfEntries: Int { entries.reduce(0) { $0 + $1.amount } }

    /// Every invariant: ids increase, each `balanceAfter` = running sum, never negative,
    /// references unique.
    public var isConsistent: Bool {
        var running = 0
        var lastID = 0
        var refs = Set<String>()
        for e in entries {
            running += e.amount
            guard e.id > lastID, e.balanceAfter == running, running >= 0, refs.insert(e.reference).inserted else { return false }
            lastID = e.id
        }
        return running == balance
    }

    // MARK: Codable (entries only)

    private enum CodingKeys: String, CodingKey { case entries }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decoded = try c.decode([LedgerEntry].self, forKey: .entries)
        self.init()
        var running = 0
        var lastID = 0
        for e in decoded {
            running += e.amount
            guard e.id > lastID, running >= 0, referenceIndex[e.reference] == nil else {
                throw DecodingError.dataCorruptedError(forKey: .entries, in: c,
                                                       debugDescription: "ledger entry \(e.id) breaks an invariant")
            }
            lastID = e.id
            referenceIndex[e.reference] = entries.count
            // Re-derive balanceAfter so a hand-edited file can't disagree with the sum.
            entries.append(LedgerEntry(id: e.id, time: e.time, kind: e.kind, amount: e.amount,
                                       balanceAfter: running, reference: e.reference))
        }
        balance = running
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(entries, forKey: .entries)
    }

    public static func == (lhs: EconomyLedger, rhs: EconomyLedger) -> Bool { lhs.entries == rhs.entries }
}
