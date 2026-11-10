import XCTest
@testable import TerpyKit

final class PersonaTests: XCTestCase {
    let roster = PersonaRoster.builtIn

    /// Appendix A, verbatim: id → (tier, L, S, H, C, Cl, P, signature).
    let appendixA: [(String, Int, [Int], SignatureKind)] = [
        ("martha-stewart", 1, [45, 70, 35, 95, 60, 40], .perfectPresentation),
        ("seth-rogen", 1, [70, 78, 60, 62, 60, 75], .laughFit),
        ("kid-cudi", 2, [74, 70, 58, 50, 90, 62], .afterHours),
        ("curren-y", 2, [76, 85, 62, 90, 68, 55], .cruiseControl),
        ("berner", 2, [80, 84, 70, 92, 78, 72], .qualityControl),
        ("tommy-chong", 3, [78, 92, 58, 90, 72, 52], .oldSchool),
        ("mike-tyson", 3, [95, 60, 85, 68, 70, 88], .firstRoundKnockout),
        ("b-real", 3, [92, 84, 90, 80, 78, 82], .cloudWall),
        ("wiz-khalifa", 4, [90, 88, 88, 80, 78, 96], .backAgain),
        ("willie-nelson", 4, [82, 99, 55, 96, 82, 58], .roadDog),
        ("snoop-dogg", 4, [93, 97, 80, 95, 88, 86], .neverCoughs),
        ("method-man-redman", 4, [88, 86, 84, 82, 85, 85], .tagOut),
        ("chief-keef", 5, [99, 96, 99, 85, 95, 99], .lungsOfSteel),
    ]

    func testRosterMatchesAppendixA() {
        XCTAssertEqual(roster.personas.count, appendixA.count)
        XCTAssertEqual(Set(roster.personas.map(\.id)).count, roster.personas.count)
        for (id, tier, stats, kind) in appendixA {
            guard let p = roster.persona(id: id) else { return XCTFail("missing \(id)") }
            let s = p.stats
            XCTAssertEqual(p.tier, tier, id)
            XCTAssertEqual([s.lungs, s.stamina, s.heat, s.consistency, s.clutch, s.pace], stats, id)
            XCTAssertEqual(p.signature.kind, kind, id)
            XCTAssertEqual(p.rating, BotTier(rawValue: tier)!.rating, id)
            XCTAssertEqual(p.isFinalBoss, tier == 5, id)
            XCTAssertEqual(p.palette.count, 2, id)
            XCTAssertFalse(p.monogram.isEmpty, id)
        }
        XCTAssertEqual(roster.finalBoss?.id, "chief-keef")
        XCTAssertEqual(roster.finalBoss?.unlock.appIconID, "lungs-of-steel")
        XCTAssertEqual(roster.disclaimer,
                       "Parody bots for entertainment. Not affiliated with or endorsed by these people or by Puffco.")
    }

    func testTagTeamAlternatesPresets() {
        let mr = roster.persona(id: "method-man-redman")!
        XCTAssertEqual(mr.preset(forRound: 1), "balanced")
        XCTAssertEqual(mr.preset(forRound: 2), "max-vapor")
        XCTAssertEqual(mr.preset(forRound: 3), "balanced")
        XCTAssertEqual(roster.persona(id: "martha-stewart")!.preset(forRound: 3), "flavor")
    }

    func testEveryBotHasAboutTwelveBanterLinesInEveryMoment() {
        for p in roster.personas {
            XCTAssertEqual(p.banter.all.count, 12, p.id)
            for m in BanterMoment.allCases { XCTAssertGreaterThanOrEqual(p.banter.lines(m).count, 2, "\(p.id) \(m)") }
            XCTAssertEqual(Set(p.banter.all).count, 12, "\(p.id) has duplicate lines")
        }
    }

    /// §7.8.6: cannabis-only humor; nothing about other drugs, crimes, legal cases, health,
    /// deaths or family; no known catchphrases.
    func testBanterAvoidsBannedTopics() {
        let banned: Set<String> = [
            // other drugs and alcohol
            "cocaine", "coke", "pill", "pills", "molly", "lean", "syrup", "codeine", "acid", "lsd", "shrooms",
            "mushrooms", "meth", "heroin", "xanax", "alcohol", "beer", "wine", "liquor", "gin", "juice", "drunk",
            "whiskey", "tequila", "vodka", "booze", "pharmacy", "prescription",
            // crime and legal
            "jail", "prison", "arrest", "arrested", "cop", "cops", "police", "court", "judge", "lawyer",
            "lawsuit", "sentence", "felony", "crime", "illegal", "bail", "probation", "irs", "taxes", "gun",
            "guns", "shoot", "shot", "bite", "ear",
            // health and death
            "cancer", "sick", "hospital", "doctor", "rehab", "overdose", "die", "died", "dead", "death",
            "funeral", "rip'd", "cough", "coughs", "coughing", "lung", "disease", "depression", "anxiety",
            // family
            "mom", "dad", "mother", "father", "son", "daughter", "wife", "husband", "kids", "kid",
            "family", "brother", "sister", "grandma", "grandpa", "baby", "cousin",
            // catchphrases / brands to avoid
            "sosa", "fo", "shizzle", "izzle", "jet", "cookies", "insane", "taylor", "gang", "khalifa",
        ]
        for p in roster.personas {
            for line in p.banter.all {
                let words = line.lowercased()
                    .split { !($0.isLetter || $0 == "'") }
                    .map(String.init)
                for w in words { XCTAssertFalse(banned.contains(w), "\(p.id): '\(w)' in \"\(line)\"") }
                XCTAssertFalse(line.contains("\""), "\(p.id): quoted text in \"\(line)\"")
            }
        }
    }

    func testRosterJSONRoundTrip() throws {
        let data = try JSONEncoder().encode(roster)
        XCTAssertEqual(try PersonaRoster.load(from: data), roster)
    }
}

final class BotEngineTests: XCTestCase {
    let roster = PersonaRoster.builtIn
    let engine = BotEngine()

    func sample(_ id: String, _ diff: BotDifficulty = .real, round: Int = 1, seed: UInt64,
                ctx: ((inout BotRoundContext) -> Void)? = nil, keepClose: Bool = false,
                persona override: BotPersona? = nil) -> BotRoundResult {
        var c = BotRoundContext(roundNumber: round)
        ctx?(&c)
        var rng = FaceoffRandom(seed: seed)
        return engine.sampleRound(persona: override ?? roster.persona(id: id)!, difficulty: diff,
                                  context: c, keepItClose: keepClose, rng: &rng)
    }

    func average(_ n: Int = 400, _ f: (UInt64) -> Double) -> Double {
        FaceoffStats.mean((0..<n).map { f(UInt64($0) &* 7919 &+ 13) })
    }

    func testDeterministicForSameSeed() {
        XCTAssertEqual(sample("kid-cudi", seed: 99), sample("kid-cudi", seed: 99))
        XCTAssertNotEqual(sample("kid-cudi", seed: 99).breakdown, sample("kid-cudi", seed: 100).breakdown)
    }

    func testScoresStayInRangeForEveryBotRoundAndDifficulty() {
        for p in roster.personas {
            for d in BotDifficulty.allCases {
                for r in 1...3 {
                    for s in 0..<40 {
                        let b = sample(p.id, d, round: r, seed: UInt64(s)).breakdown
                        XCTAssert(b.total >= 0 && b.total <= 100, "\(p.id) \(d) r\(r): \(b.total)")
                    }
                }
            }
        }
    }

    func testDifficultyScalesMeans() {
        let chill = average { self.sample("berner", .chill, seed: $0).breakdown.total }
        let real = average { self.sample("berner", .real, seed: $0).breakdown.total }
        let legend = average { self.sample("berner", .legendary, seed: $0).breakdown.total }
        XCTAssertLessThan(chill, real - 5)
        XCTAssertLessThan(real, legend - 3)
    }

    func testTiersAreOrderedOnAverage() {
        func tierMean(_ tier: Int) -> Double {
            FaceoffStats.mean(roster.personas(inTier: tier).map { p in
                average(150) { self.sample(p.id, seed: $0).breakdown.total }
            })
        }
        let t = (1...5).map(tierMean)
        XCTAssertLessThan(t[0], t[2])
        XCTAssertLessThan(t[1], t[3])
        XCTAssertLessThan(t[3], t[4])
        XCTAssertGreaterThan(t[4], 85)
    }

    func testFirstRoundKnockout() {
        let r1 = average { self.sample("mike-tyson", round: 1, seed: $0).breakdown.total }
        let r2 = average { self.sample("mike-tyson", round: 2, seed: $0).breakdown.total }
        XCTAssertGreaterThan(r1, r2 + 8)
    }

    func testNeverCoughsIsImmuneToNegativeEvents() {
        for s in 0..<500 {
            let e = sample("snoop-dogg", seed: UInt64(s)).events
            XCTAssertFalse(e.contains(.fumble) || e.contains(.hardPull) || e.contains(.laughFit))
        }
    }

    func testLaughFitRate() {
        let hits = (0..<1000).filter { sample("seth-rogen", seed: UInt64($0)).events.contains(.laughFit) }.count
        XCTAssert((140...260).contains(hits), "\(hits)")
    }

    func testPerfectPresentationLiftsPrecisionComponents() {
        var plain = roster.persona(id: "martha-stewart")!
        plain.signature.kind = .backAgain   // no effect outside endurance matches
        let with = average { self.sample("martha-stewart", seed: $0).breakdown.fractions.timing }
        let without = average { self.sample("", seed: $0, persona: plain).breakdown.fractions.timing }
        XCTAssertEqual(with / without, 1.15, accuracy: 0.03)
    }

    func testCruiseControlNarrowsSpread() {
        var plain = roster.persona(id: "curren-y")!
        plain.signature.kind = .backAgain
        let a = (0..<500).map { sample("curren-y", seed: UInt64($0)).breakdown.fractions.smoothness }
        let b = (0..<500).map { sample("", seed: UInt64($0), persona: plain).breakdown.fractions.smoothness }
        XCTAssertLessThan(FaceoffStats.standardDeviation(a), FaceoffStats.standardDeviation(b) * 0.85)
    }

    func testCloudWallAndLungsOfSteelFloors() {
        for s in 0..<300 {
            let b = sample("b-real", round: 2, seed: UInt64(s)) { $0.bestSmoothnessSoFar = 1.0 }
            XCTAssertGreaterThanOrEqual(b.breakdown.fractions.smoothness, 0.7 - 1e-12)
            let k = sample("chief-keef", .chill, round: 2, seed: UInt64(s))
            XCTAssertGreaterThanOrEqual(k.breakdown.fractions.smoothness, 0.9 - 1e-12)
        }
        let deciding = sample("chief-keef", round: 3, seed: 1) { $0.botWins = 1; $0.playerWins = 1 }
        XCTAssertTrue(deciding.events.contains(.lungsOfSteel))
    }

    func testAfterHours() {
        let sig = roster.persona(id: "kid-cudi")!.signature
        XCTAssertTrue(BotEngine.isAfterHours(23, sig))
        XCTAssertTrue(BotEngine.isAfterHours(2, sig))
        XCTAssertFalse(BotEngine.isAfterHours(12, sig))
        XCTAssertFalse(BotEngine.isAfterHours(21, sig))
        let late = average { self.sample("kid-cudi", seed: $0) { $0.localHour = 23 }.breakdown.total }
        let noon = average { self.sample("kid-cudi", seed: $0) { $0.localHour = 12 }.breakdown.total }
        XCTAssertGreaterThan(late, noon + 3)
    }

    func testStaminaFatigueAndRoadDog() {
        let seth1 = average { self.sample("seth-rogen", round: 1, seed: $0).breakdown.total }
        let seth3 = average { self.sample("seth-rogen", round: 3, seed: $0) { $0.maxRounds = 5 }.breakdown.total }
        XCTAssertGreaterThan(seth1, seth3)
        let willie = sample("willie-nelson", round: 3, seed: 5) { $0.lastRoundBotWon = false }
        XCTAssertFalse(willie.events.contains(.fatigue))
        XCTAssertFalse(willie.events.contains(.momentumDown))
        XCTAssertTrue(sample("tommy-chong", round: 2, seed: 5).events.contains(.oldSchool))
        XCTAssertTrue(sample("tommy-chong", round: 3, seed: 5).events.contains(.fatigue))
    }

    func testTagOutRoundThreeTakesBetterSample() {
        XCTAssertTrue(sample("method-man-redman", round: 3, seed: 3).events.contains(.tagOut))
        XCTAssertFalse(sample("method-man-redman", round: 2, seed: 3).events.contains(.tagOut))
        XCTAssertEqual(sample("method-man-redman", round: 2, seed: 3).presetID, "max-vapor")
    }

    func testKeepItCloseNudgesTowardPlayer() {
        let normal = average { self.sample("chief-keef", seed: $0) { $0.playerAverageScore = 40 }.breakdown.total }
        let close = average {
            self.sample("chief-keef", seed: $0, ctx: { $0.playerAverageScore = 40 }, keepClose: true).breakdown.total
        }
        XCTAssertLessThan(close, normal - 5)
        XCTAssertFalse(FaceoffMatchConfig(mode: .quick, opponent: .bot(id: "berner"), seed: 1).keepItClose)
    }

    func testScriptMatchesResultAndStaysBelowSafetyLimits() {
        for p in roster.personas {
            let r = sample(p.id, seed: 11)
            XCTAssertFalse(r.script.pulls.isEmpty)
            var t = 0.0
            while t < r.script.windowSeconds {
                XCTAssertLessThan(r.script.tempF(at: t), HeatLimits().maxF)
                let level = r.script.drawLevel(at: t)
                XCTAssert(level >= 0 && level <= 1)
                t += 0.25
            }
        }
        let steady = sample("chief-keef", seed: 1).script.pulls[0].wobble
        let swingy = sample("kid-cudi", seed: 1).script.pulls[0].wobble
        XCTAssertLessThan(steady, swingy + 1e-9)
    }
}

final class FaceoffMatchTests: XCTestCase {
    let intent = FaceoffProfileIntent(targetTempF: 500)

    /// A full seeded best-of-3: player sessions are synthetic telemetry (jittered by a
    /// seeded RNG) run through the round engine and scorer; the bot is sampled per round.
    func playQuickMatch(seed: UInt64, bot: String = "kid-cudi")
        throws -> (FaceoffMatch, TerpRating, FaceoffProgress, [String]) {
        var match = try FaceoffMatch(config: FaceoffMatchConfig(
            mode: .quick, opponent: .bot(id: bot), rules: .yourRules, seed: seed, localHour: 23))
        var playerRNG = FaceoffRandom(seed: seed ^ 0xABCD_EF01)
        var lines: [String] = [match.banter(.intro) ?? ""]
        while !match.isFinished {
            let opp = try match.prepareRound()
            XCTAssertEqual(try match.prepareRound(), opp, "prepareRound must be idempotent")
            let pulls = (0..<3).map { k in
                FaceoffSynth.Pull(start: 21 + Double(k) * 11 + playerRNG.uniform(0, 3),
                                  duration: 3.5 + playerRNG.uniform(0, 2),
                                  amplitude: 0.10 + playerRNG.uniform(0, 0.04),
                                  wobble: playerRNG.uniform(0, 0.03))
            }
            let (_, report) = FaceoffSynth.runRound(FaceoffSynth.session(pulls: pulls), intent: intent,
                                                    normalizeHeat: match.normalizeHeat)
            try match.submitPlayerRound(report.breakdown, counted: report.gate.counted)
            lines.append(match.reactionBanter() ?? "")
        }
        var rating = TerpRating()
        rating.apply(match: match, dayKey: "2026-11-10")
        var progress = FaceoffProgress()
        progress.record(match)
        return (match, rating, progress, lines)
    }

    func testSeededBestOfThreeReplaysIdentically() throws {
        let a = try playQuickMatch(seed: 20261110)
        let b = try playQuickMatch(seed: 20261110)
        XCTAssertEqual(a.0, b.0)
        XCTAssertEqual(a.1, b.1)
        XCTAssertEqual(a.2, b.2)
        XCTAssertEqual(a.3, b.3)
        let enc = JSONEncoder()
        enc.outputFormatting = .sortedKeys
        XCTAssertEqual(try enc.encode(a.0), try enc.encode(b.0))

        let m = a.0
        XCTAssertTrue(m.isFinished)
        XCTAssertNotNil(m.outcome)
        XCTAssert((2...3).contains(m.rounds.count))
        XCTAssertTrue(m.isRatedEligible)
        XCTAssertNotEqual(a.1.rating, 1000)
        XCTAssertTrue(m.rounds.allSatisfy { $0.player.total > 0 })
        if m.rounds.count == 3 { XCTAssertTrue(m.rounds[2].botEvents.contains(.clutch)) }
        XCTAssertThrowsError(try { var mm = m; try mm.prepareRound() }())

        // A different seed gives a different bot performance.
        let c = try playQuickMatch(seed: 7)
        XCTAssertNotEqual(c.0.rounds.map(\.opponentScore), m.rounds.map(\.opponentScore))
    }

    func testManySeededMatchesAllTerminate() throws {
        var outcomes: [MatchOutcome: Int] = [:]
        for s in 0..<30 {
            let m = try playQuickMatch(seed: UInt64(s), bot: s % 2 == 0 ? "seth-rogen" : "snoop-dogg").0
            XCTAssertLessThanOrEqual(m.rounds.count, 3)
            outcomes[m.outcome!, default: 0] += 1
        }
        XCTAssertGreaterThan(outcomes.values.reduce(0, +), 0)
    }

    func breakdown(_ x: Double, smooth: Double? = nil) -> RipBreakdown {
        RipBreakdown.make(fractions: ComponentFractions(timing: x, smoothness: smooth ?? x, consistency: x,
                                                        temperatureAdherence: x, efficiency: x), hardPulls: 0)
    }

    func testGhostRaceIsUnratedAndUsesRecordedRounds() throws {
        let ghost = GhostRecord(label: "Best session", breakdowns: [breakdown(0.7)])
        var m = try FaceoffMatch(config: FaceoffMatchConfig(mode: .ghost, opponent: .ghost(ghost), seed: 1))
        XCTAssertEqual(try m.prepareRound().breakdown, ghost.breakdowns[0])
        try m.submitPlayerRound(breakdown(0.8))
        try m.submitPlayerRound(breakdown(0.9))
        XCTAssertEqual(m.outcome, .win)
        XCTAssertFalse(m.isRatedEligible)
        var rating = TerpRating()
        XCTAssertEqual(rating.apply(match: m, dayKey: "d"), 0)
        XCTAssertThrowsError(try FaceoffMatch(config: FaceoffMatchConfig(
            mode: .ghost, opponent: .ghost(GhostRecord(label: "x", breakdowns: [])), seed: 1)))
        XCTAssertThrowsError(try FaceoffMatch(config: FaceoffMatchConfig(mode: .quick, opponent: .bot(id: "nobody"), seed: 1)))
    }

    func testTiesBreakOnSmoothnessThenDraw() throws {
        let ghost = GhostRecord(label: "g", breakdowns: [breakdown(0.7, smooth: 0.7)])
        var m = try FaceoffMatch(config: FaceoffMatchConfig(mode: .ghost, opponent: .ghost(ghost), seed: 1))
        XCTAssertEqual(try m.submitPlayerRound(breakdown(0.7, smooth: 0.7)).winner, .draw)
        // Same total within epsilon is impossible to build exactly with a different smoothness,
        // so check the tie-break path directly via a near-equal total.
        var tight = ScoringConfig.default
        tight.tieEpsilon = 5
        var m2 = try FaceoffMatch(config: FaceoffMatchConfig(mode: .ghost, opponent: .ghost(ghost), seed: 1), scoring: tight)
        XCTAssertEqual(try m2.submitPlayerRound(breakdown(0.69, smooth: 0.75)).winner, .player)
        XCTAssertEqual(try m2.submitPlayerRound(breakdown(0.71, smooth: 0.65)).winner, .opponent)
        // Three draws → drawn match.
        try m.submitPlayerRound(breakdown(0.7, smooth: 0.7))
        try m.submitPlayerRound(breakdown(0.7, smooth: 0.7))
        XCTAssertEqual(m.outcome, .draw)
    }

    func testSteadyHandIsOneRoundOnSmoothness() throws {
        var m = try FaceoffMatch(config: FaceoffMatchConfig(mode: .steadyHand, opponent: .bot(id: "seth-rogen"), seed: 3))
        XCTAssertEqual(m.maxRounds, 1)
        let opp = try m.prepareRound()
        let rec = try m.submitPlayerRound(breakdown(0.2, smooth: 1.0))
        XCTAssertEqual(rec.playerScore, 100)
        XCTAssertEqual(rec.opponentScore, opp.breakdown.modeScore(.steadyHand), accuracy: 1e-9)
        XCTAssertTrue(m.isFinished)
        XCTAssertEqual(m.outcome, .win)
    }

    func testBackAgainRetakesOneLostRoundInEndurance() throws {
        var m = try FaceoffMatch(config: FaceoffMatchConfig(
            mode: .quick, opponent: .bot(id: "wiz-khalifa"), enduranceRules: true, seed: 5))
        XCTAssertEqual(m.maxRounds, 5)
        XCTAssertEqual(m.retakesLeft, 1)
        let perfect = breakdown(1.0)
        XCTAssertTrue(try m.submitPlayerRound(perfect).retaken)
        XCTAssertFalse(try m.submitPlayerRound(perfect).retaken)
        XCTAssertEqual(m.retakesLeft, 0)
        let normal = try FaceoffMatch(config: FaceoffMatchConfig(mode: .quick, opponent: .bot(id: "wiz-khalifa"), seed: 5))
        XCTAssertEqual(normal.retakesLeft, 0)
    }

    func testUncountedRoundMakesMatchUnrated() throws {
        var m = try FaceoffMatch(config: FaceoffMatchConfig(mode: .quick, opponent: .bot(id: "seth-rogen"), seed: 9))
        try m.submitPlayerRound(breakdown(1.0), counted: false)
        try m.submitPlayerRound(breakdown(1.0))
        XCTAssertTrue(m.isFinished)
        XCTAssertFalse(m.isRatedEligible)
        var rating = TerpRating()
        XCTAssertEqual(rating.apply(match: m, dayKey: "2026-11-10"), 0)
        var progress = FaceoffProgress()
        XCTAssertTrue(progress.record(m).isEmpty)
        XCTAssertEqual(progress.records["seth-rogen"]?.wins, 1)
    }

    func testDailyChallengeIsStablePerDate() {
        let a = DailyChallenge.make(year: 2026, month: 11, day: 10)
        XCTAssertEqual(a, DailyChallenge.make(year: 2026, month: 11, day: 10))
        XCTAssertEqual(a.dateKey, "2026-11-10")
        XCTAssertEqual(a.matchConfig().dailyKey, "2026-11-10")
        var days = Set<String>()
        for d in 1...28 {
            let c = DailyChallenge.make(year: 2026, month: 2, day: d)
            XCTAssertNotEqual(c.botID, "chief-keef")
            XCTAssertNotNil(PersonaRoster.builtIn.persona(id: c.botID))
            days.insert("\(c.botID)|\(c.variant)|\(c.difficulty)|\(c.rules)")
        }
        XCTAssertGreaterThan(days.count, 10)
    }
}

final class FaceoffRatingTests: XCTestCase {
    func testEloBasics() {
        XCTAssertEqual(FaceoffElo.expected(player: 1000, opponent: 1000), 0.5)
        XCTAssertEqual(FaceoffElo.delta(player: 1000, opponent: 1000, outcome: .win), 16)
        XCTAssertEqual(FaceoffElo.delta(player: 1000, opponent: 1000, outcome: .loss), -16)
        XCTAssertEqual(FaceoffElo.delta(player: 1000, opponent: 1000, outcome: .draw), 0)
        XCTAssertEqual(FaceoffElo.delta(player: 1000, opponent: 1400, outcome: .win), 32 * (1 - 1 / 11.0), accuracy: 1e-9)
        XCTAssertEqual(TerpRating().rating, 1000)
        XCTAssertEqual(BotTier.allCases.map(\.rating), [900, 1200, 1500, 1800, 2200])
    }

    func testRankTiers() {
        XCTAssertEqual(TerpRank.forRating(899.9), .kief)
        XCTAssertEqual(TerpRank.forRating(900), .hash)
        XCTAssertEqual(TerpRank.forRating(1099), .hash)
        XCTAssertEqual(TerpRank.forRating(1100), .shatter)
        XCTAssertEqual(TerpRank.forRating(1300), .budder)
        XCTAssertEqual(TerpRank.forRating(1500), .sauce)
        XCTAssertEqual(TerpRank.forRating(1700), .diamonds)
        XCTAssertEqual(TerpRank.forRating(1900), .liveRosin)
        XCTAssertEqual(TerpRank.forRating(2100), .lungsOfSteel)
        XCTAssertEqual(TerpRank.forRating(.nan), .kief)
        XCTAssertEqual(TerpRating().rank, .hash)
        XCTAssertEqual(TerpRank.liveRosin.displayName, "Live Rosin")
    }

    func testDailyCapOnNetGains() {
        var r = TerpRating(maxNetGainPerDay: 150)
        for _ in 0..<10 { r.apply(delta: 30, dayKey: "2026-11-10", counted: true) }
        XCTAssertEqual(r.rating, 1150)
        XCTAssertEqual(r.apply(delta: 30, dayKey: "2026-11-10", counted: true), 0)
        // Losses still apply past the cap, and can then be won back.
        XCTAssertEqual(r.apply(delta: -20, dayKey: "2026-11-10", counted: true), -20)
        XCTAssertEqual(r.apply(delta: 30, dayKey: "2026-11-10", counted: true), 20)
        XCTAssertEqual(r.rating, 1150)
        // New day resets the cap.
        XCTAssertEqual(r.apply(delta: 30, dayKey: "2026-11-11", counted: true), 30)
        // Uncounted sessions never move the rating.
        XCTAssertEqual(r.apply(delta: 30, dayKey: "2026-11-11", counted: false), 0)
        XCTAssertEqual(r.rating, 1180)
    }
}

final class FaceoffProgressTests: XCTestCase {
    let roster = PersonaRoster.builtIn

    func win(_ id: String) throws -> FaceoffMatch {
        var m = try FaceoffMatch(config: FaceoffMatchConfig(mode: .ladder, opponent: .bot(id: id), seed: 1))
        let perfect = RipBreakdown.make(fractions: ComponentFractions(timing: 1, smoothness: 1, consistency: 1,
                                                                      temperatureAdherence: 1, efficiency: 1),
                                        hardPulls: 0)
        while !m.isFinished { try m.submitPlayerRound(perfect) }
        return m
    }

    func testLadderUnlocksTierByTierAndFinalBossLast() throws {
        var p = FaceoffProgress()
        XCTAssertEqual(Set(p.unlockedPersonas().map(\.tier)), [1])
        let boss = roster.finalBoss!
        for tier in 1...4 {
            XCTAssertFalse(p.isUnlocked(boss))
            for bot in roster.personas(inTier: tier) {
                XCTAssertTrue(p.isUnlocked(bot), bot.id)
                let m = try win(bot.id)
                // Chief-level perfection is needed; a perfect breakdown beats every bot.
                XCTAssertEqual(m.outcome, .win, bot.id)
                let fresh = p.record(m)
                XCTAssertTrue(fresh.contains(.lightingPreset(bot.unlock.lightingPresetID)))
                XCTAssertTrue(fresh.contains(.accentColor(bot.unlock.accentColorHex)))
            }
            if tier < 4 {
                XCTAssertTrue(roster.personas(inTier: tier + 1).allSatisfy { p.isUnlocked($0) })
            }
        }
        XCTAssertTrue(p.isUnlocked(boss))
        let fresh = p.record(try win(boss.id))
        XCTAssertTrue(fresh.contains(.appIcon("lungs-of-steel")))
        XCTAssertEqual(p.trophies.count, roster.personas.count)
        // Beating a bot again unlocks nothing new but updates the record.
        XCTAssertTrue(p.record(try win("seth-rogen")).isEmpty)
        XCTAssertEqual(p.records["seth-rogen"]?.wins, 2)
        XCTAssertEqual(p.records["seth-rogen"]?.bestRoundScore, 100)
    }

    func testUnlockTableCoversEveryBot() {
        let table = FaceoffProgress.unlockTable()
        XCTAssertEqual(table.count, roster.personas.count)
        XCTAssertEqual(table.values.filter { $0.contains(.appIcon("lungs-of-steel")) }.count, 1)
    }
}
