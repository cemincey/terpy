import Foundation

/// One recorded heat cycle as stored in history and backups (§7.3 recorder, §7.9).
///
/// `counted` is the §7.3 quality gate (≥ 20 s and ≥ 450 °F); care cycles (Warm Q-tip) are never
/// counted. Stats use only counted sessions; the history list shows everything.
public struct SessionHistoryRecord: Codable, Sendable, Equatable, Identifiable {
    public enum Source: String, Codable, Sendable { case terpy, deviceButton, faceoff, unknown }

    public struct TelemetryPoint: Codable, Sendable, Equatable {
        /// Seconds from session start.
        public var t: Double
        public var tempF: Double
        /// Normalized draw 0…1, if sampled.
        public var draw: Double?
        public init(t: Double, tempF: Double, draw: Double? = nil) {
            self.t = t
            self.tempF = tempF
            self.draw = draw
        }
    }

    public var id: String
    public var startedAt: Date
    public var durationS: Double
    /// Heater-on time if known separately from the cycle length (else `durationS`).
    public var heatTimeS: Double?
    public var source: Source
    public var profileID: String?
    public var profileName: String
    public var presetID: String?
    public var targetTempF: Double
    public var peakTempF: Double
    public var averageTempF: Double?
    public var boostCount: Int
    public var drawCount: Int
    public var ripScore: Double?
    public var counted: Bool
    public var notCountedReasons: [SessionQualityGate.Reason]
    /// Care cycles (Warm Q-tip) — logged, never counted.
    public var isCare: Bool
    public var batteryStartPercent: Double?
    public var batteryEndPercent: Double?
    public var faceoffMatchID: String?
    public var opponentID: String?
    public var notes: String
    public var telemetry: [TelemetryPoint]

    public init(id: String = UUID().uuidString, startedAt: Date, durationS: Double, heatTimeS: Double? = nil,
                source: Source = .terpy, profileID: String? = nil, profileName: String, presetID: String? = nil,
                targetTempF: Double, peakTempF: Double, averageTempF: Double? = nil, boostCount: Int = 0,
                drawCount: Int = 0, ripScore: Double? = nil, isCare: Bool = false,
                batteryStartPercent: Double? = nil, batteryEndPercent: Double? = nil,
                faceoffMatchID: String? = nil, opponentID: String? = nil, notes: String = "",
                telemetry: [TelemetryPoint] = [], gate: SessionQualityGate = SessionQualityGate()) {
        self.id = id
        self.startedAt = startedAt
        self.durationS = durationS.isFinite ? Swift.max(0, durationS) : 0
        self.heatTimeS = heatTimeS.flatMap { $0.isFinite ? Swift.max(0, $0) : nil }
        self.source = source
        self.profileID = profileID
        self.profileName = profileName
        self.presetID = presetID
        self.targetTempF = targetTempF
        self.peakTempF = peakTempF
        self.averageTempF = averageTempF
        self.boostCount = Swift.max(0, boostCount)
        self.drawCount = Swift.max(0, drawCount)
        self.ripScore = ripScore.flatMap { $0.isFinite ? $0 : nil }
        self.isCare = isCare
        self.batteryStartPercent = batteryStartPercent
        self.batteryEndPercent = batteryEndPercent
        self.faceoffMatchID = faceoffMatchID
        self.opponentID = opponentID
        self.notes = notes
        self.telemetry = telemetry
        let verdict = gate.evaluate(durationSeconds: self.durationS, peakTempF: peakTempF)
        self.counted = verdict.counted && !isCare
        self.notCountedReasons = verdict.reasons
    }

    public var endedAt: Date { startedAt.addingTimeInterval(durationS) }
    public var effectiveHeatTimeS: Double { heatTimeS ?? durationS }
    public var batteryUsedPercent: Double? {
        guard let a = batteryStartPercent, let b = batteryEndPercent, a.isFinite, b.isFinite else { return nil }
        return Swift.max(0, a - b)
    }

    private enum CodingKeys: String, CodingKey {
        case id, startedAt, durationS, heatTimeS, source, profileID, profileName, presetID, targetTempF, peakTempF,
             averageTempF, boostCount, drawCount, ripScore, counted, notCountedReasons, isCare,
             batteryStartPercent, batteryEndPercent, faceoffMatchID, opponentID, notes, telemetry
    }

    /// Tolerant decode: optional fields may be missing in older or hand-trimmed backups.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        startedAt = try c.decode(Date.self, forKey: .startedAt)
        durationS = try c.decode(Double.self, forKey: .durationS)
        heatTimeS = try c.decodeIfPresent(Double.self, forKey: .heatTimeS)
        source = (try? c.decodeIfPresent(Source.self, forKey: .source)) ?? .unknown
        profileID = try c.decodeIfPresent(String.self, forKey: .profileID)
        profileName = try c.decodeIfPresent(String.self, forKey: .profileName) ?? ""
        presetID = try c.decodeIfPresent(String.self, forKey: .presetID)
        targetTempF = try c.decode(Double.self, forKey: .targetTempF)
        peakTempF = try c.decode(Double.self, forKey: .peakTempF)
        averageTempF = try c.decodeIfPresent(Double.self, forKey: .averageTempF)
        boostCount = try c.decodeIfPresent(Int.self, forKey: .boostCount) ?? 0
        drawCount = try c.decodeIfPresent(Int.self, forKey: .drawCount) ?? 0
        ripScore = try c.decodeIfPresent(Double.self, forKey: .ripScore)
        isCare = try c.decodeIfPresent(Bool.self, forKey: .isCare) ?? false
        notCountedReasons = try c.decodeIfPresent([SessionQualityGate.Reason].self, forKey: .notCountedReasons) ?? []
        // Re-derive rather than trust: a stored `counted: true` for a care cycle is ignored.
        let stored = try c.decodeIfPresent(Bool.self, forKey: .counted)
        counted = (stored ?? notCountedReasons.isEmpty) && !isCare
        batteryStartPercent = try c.decodeIfPresent(Double.self, forKey: .batteryStartPercent)
        batteryEndPercent = try c.decodeIfPresent(Double.self, forKey: .batteryEndPercent)
        faceoffMatchID = try c.decodeIfPresent(String.self, forKey: .faceoffMatchID)
        opponentID = try c.decodeIfPresent(String.self, forKey: .opponentID)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        telemetry = try c.decodeIfPresent([TelemetryPoint].self, forKey: .telemetry) ?? []
    }
}
