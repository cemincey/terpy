import Foundation

/// Technique stats, 0–100 (§7.8.4, Appendix A).
public struct PersonaStats: Codable, Sendable, Equatable {
    /// How long they hold one steady, controlled draw.
    public var lungs: Int
    /// How well they keep form across rounds.
    public var stamina: Int
    /// Preferred temperature band (higher = hotter profile). Not a skill.
    public var heat: Int
    /// Low variance.
    public var consistency: Int
    /// Final-round lift.
    public var clutch: Int
    /// How quickly they're ready again.
    public var pace: Int

    public init(lungs: Int, stamina: Int, heat: Int, consistency: Int, clutch: Int, pace: Int) {
        self.lungs = lungs
        self.stamina = stamina
        self.heat = heat
        self.consistency = consistency
        self.clutch = clutch
        self.pace = pace
    }

    /// The preferred profile target implied by `heat` (450–580 °F), used for
    /// heat-difficulty normalization in "Your Rules" matches.
    public var preferredTargetF: Double {
        Swift.min(450 + 1.3 * Double(heat), 580)
    }
}

public enum SignatureKind: String, Codable, Sendable, CaseIterable {
    case perfectPresentation, laughFit, afterHours, cruiseControl, qualityControl, oldSchool
    case firstRoundKnockout, cloudWall, backAgain, roadDog, neverCoughs, tagOut, lungsOfSteel
}

/// A persona's signature mechanic. `params` holds tunables; the engine has defaults for each.
public struct SignatureMechanic: Codable, Sendable, Equatable {
    public var kind: SignatureKind
    public var name: String
    public var description: String
    public var params: [String: Double]

    public func param(_ key: String, default value: Double) -> Double {
        params[key] ?? value
    }
}

public enum BanterMoment: String, Codable, Sendable, CaseIterable {
    case intro, leading, trailing, win, loss
}

/// Original banter lines (§7.8.6): no lyrics, no real quotes or catchphrases, cannabis-only humor.
public struct PersonaBanter: Codable, Sendable, Equatable {
    public var intro: [String]
    public var leading: [String]
    public var trailing: [String]
    public var win: [String]
    public var loss: [String]

    public func lines(_ moment: BanterMoment) -> [String] {
        switch moment {
        case .intro: return intro
        case .leading: return leading
        case .trailing: return trailing
        case .win: return win
        case .loss: return loss
        }
    }

    public var all: [String] { intro + leading + trailing + win + loss }
}

/// What beating this bot unlocks (§7.8.5).
public struct PersonaUnlock: Codable, Sendable, Equatable {
    public var lightingPresetID: String
    public var accentColorHex: String
    /// Only the Final Boss unlocks an app icon variant.
    public var appIconID: String?
}

public struct BotPersona: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    /// Default display name; editable in Settings → 1v1 → Roster (the app stores overrides).
    public var displayName: String
    /// Parody alias shown when the "parody aliases" switch is on.
    public var parodyAlias: String
    public var title: String
    public var tier: Int
    public var playStyle: String
    public var stats: PersonaStats
    /// Preset IDs, in round order; a single entry means the same preset every round.
    /// The Tag Team alternates. IDs are mapped to real presets by the app (M5/M7 integration).
    public var preferredPresets: [String]
    public var signature: SignatureMechanic
    /// Two hex colors for the original vector monogram avatar (no photos or likenesses).
    public var palette: [String]
    public var monogram: String
    public var isFinalBoss: Bool
    public var unlock: PersonaUnlock
    public var banter: PersonaBanter

    /// Fixed rating by tier (§7.8.5).
    public var rating: Double { BotTier(rawValue: tier)?.rating ?? 1000 }

    /// Preset for a 1-based round number.
    public func preset(forRound round: Int) -> String {
        guard !preferredPresets.isEmpty else { return "balanced" }
        return preferredPresets[(Swift.max(round, 1) - 1) % preferredPresets.count]
    }
}

/// The bot roster, decoded from `Personas.json` (or the embedded copy).
public struct PersonaRoster: Codable, Sendable, Equatable {
    public var version: Int
    public var disclaimer: String
    public var personas: [BotPersona]

    public static func load(from data: Data) throws -> PersonaRoster {
        try JSONDecoder().decode(PersonaRoster.self, from: data)
    }

    /// The embedded default roster (Appendix A).
    public static let builtIn: PersonaRoster = {
        do {
            return try load(from: Data(PersonaRoster.embeddedJSON.utf8))
        } catch {
            preconditionFailure("Embedded Personas JSON failed to decode: \(error)")
        }
    }()

    public func persona(id: String) -> BotPersona? {
        personas.first { $0.id == id }
    }

    public func personas(inTier tier: Int) -> [BotPersona] {
        personas.filter { $0.tier == tier }
    }

    public var finalBoss: BotPersona? { personas.first { $0.isFinalBoss } }

    /// Matches the future `Resources/Personas.json`. Keep in sync with Appendix A.
    public static let embeddedJSON = #"""
    {
      "version": 1,
      "disclaimer": "Parody bots for entertainment. Not affiliated with or endorsed by these people or by Puffco.",
      "personas": [
        {
          "id": "martha-stewart", "displayName": "Martha Stewart", "parodyAlias": "Marta Steward",
          "title": "The Hostess", "tier": 1,
          "playStyle": "Immaculate technique, small refined pulls, low temps.",
          "stats": { "lungs": 45, "stamina": 70, "heat": 35, "consistency": 95, "clutch": 60, "pace": 40 },
          "preferredPresets": ["flavor"],
          "signature": { "kind": "perfectPresentation", "name": "Perfect Presentation",
            "description": "Precision components (Timing and Temperature adherence) x1.15.",
            "params": { "multiplier": 1.15 } },
          "palette": ["#7FA88B", "#F4EFE6"], "monogram": "MS", "isFinalBoss": false,
          "unlock": { "lightingPresetID": "persona.martha-stewart", "accentColorHex": "#7FA88B" },
          "banter": {
            "intro": [
              "Welcome in. I've warmed the chamber and folded the napkins into little swans.",
              "A low temperature and a gentle pull. Presentation starts long before the first rip.",
              "Shall we? I've already chosen a lovely terpene pairing for this round."
            ],
            "leading": [
              "Notice how I didn't rush. Good things, like good terps, take a moment.",
              "That pull was a little crooked, dear. Like a centerpiece left in the sun."
            ],
            "trailing": [
              "Fine. Every great host recovers from a fallen souffle.",
              "Don't get comfortable. I garnish my comebacks."
            ],
            "win": [
              "Impeccably plated, if I do say so myself.",
              "Thank you for coming. The parting gift is a lesson in restraint.",
              "Low and lovely beats loud and messy. Every single time."
            ],
            "loss": [
              "Well. I'll be sending a handwritten note of congratulations.",
              "Gracious in defeat. Next time I'm bringing my good carb cap."
            ]
          }
        },
        {
          "id": "seth-rogen", "displayName": "Seth Rogen", "parodyAlias": "Seth Rojan",
          "title": "The Ceramicist", "tier": 1,
          "playStyle": "Daily casual, mid temps, laughs mid-rip.",
          "stats": { "lungs": 70, "stamina": 78, "heat": 60, "consistency": 62, "clutch": 60, "pace": 75 },
          "preferredPresets": ["balanced"],
          "signature": { "kind": "laughFit", "name": "Laugh Fit",
            "description": "20% chance per round to lose 25% of one component.",
            "params": { "chance": 0.2, "loss": 0.25 } },
          "palette": ["#C9774B", "#2F4858"], "monogram": "SR", "isFinalBoss": false,
          "unlock": { "lightingPresetID": "persona.seth-rogen", "accentColorHex": "#C9774B" },
          "banter": {
            "intro": [
              "Hey! I made this carb cap myself. It's lopsided, but it has character.",
              "Mid temp, easy pull, good vibes. That's the whole recipe.",
              "Okay, okay, I'm focused. Mostly. Like seventy percent focused."
            ],
            "leading": [
              "Ha! Sorry, I'm not laughing at you. I'm laughing near you.",
              "Smooth like a fresh glaze on the wheel, buddy."
            ],
            "trailing": [
              "Wait, I laughed mid-pull. That one doesn't count, right?",
              "This is fine. I've survived way worse kiln disasters."
            ],
            "win": [
              "Let's go! I'm firing this moment in the kiln forever.",
              "Good game, man. Seriously. You almost had me.",
              "Chill and steady wins it. Who knew?"
            ],
            "loss": [
              "Ha, you got me. That was a beautiful rip, honestly.",
              "Respect. I'm gonna go throw a pot about this."
            ]
          }
        },
        {
          "id": "kid-cudi", "displayName": "Kid Cudi", "parodyAlias": "Kid Kudo",
          "title": "The Night Rider", "tier": 2,
          "playStyle": "Flavor-first, moody, swingy; strongest late.",
          "stats": { "lungs": 74, "stamina": 70, "heat": 58, "consistency": 50, "clutch": 90, "pace": 62 },
          "preferredPresets": ["rosin"],
          "signature": { "kind": "afterHours", "name": "After Hours",
            "description": "+10% after 10 pm local time; Clutch doubled in round 3.",
            "params": { "bonus": 0.10, "fromHour": 22, "untilHour": 4, "clutchMultiplier": 2 } },
          "palette": ["#3B2E5A", "#9AD1D4"], "monogram": "KC", "isFinalBoss": false,
          "unlock": { "lightingPresetID": "persona.kid-cudi", "accentColorHex": "#9AD1D4" },
          "banter": {
            "intro": [
              "Late-night session, low lights, rosin on deck. I do my best work after dark.",
              "Flavor first. Everything else is just noise.",
              "Let the night set the pace. I'm in no hurry."
            ],
            "leading": [
              "Told you. I come alive when the room goes quiet.",
              "You hear that? That's the sound of a clean rosin pull."
            ],
            "trailing": [
              "Round's not over till the last light goes out.",
              "I'm a slow burn. Watch the third round."
            ],
            "win": [
              "Night rides always end the same way. Me, ahead.",
              "That flavor still lingering? That's the taste of a win.",
              "Smooth through the dark. Good run."
            ],
            "loss": [
              "Respect. You rode the night better than me.",
              "Okay. I'll be back when the stars are out."
            ]
          }
        },
        {
          "id": "curren-y", "displayName": "Curren$y", "parodyAlias": "Currency",
          "title": "The Smooth Pilot", "tier": 2,
          "playStyle": "Laid-back, never rushes, steady mid temps.",
          "stats": { "lungs": 76, "stamina": 85, "heat": 62, "consistency": 90, "clutch": 68, "pace": 55 },
          "preferredPresets": ["balanced"],
          "signature": { "kind": "cruiseControl", "name": "Cruise Control",
            "description": "Variance halved.",
            "params": { "varianceMultiplier": 0.5 } },
          "palette": ["#1F6F8B", "#E8C547"], "monogram": "C$", "isFinalBoss": false,
          "unlock": { "lightingPresetID": "persona.curren-y", "accentColorHex": "#1F6F8B" },
          "banter": {
            "intro": [
              "Seatbelt sign's off. We're cruising at a steady mid temp.",
              "No turbulence today. Just a slow, even pull.",
              "I never rush a session. The rip shows up when it shows up."
            ],
            "leading": [
              "Autopilot engaged. You're just watching the clouds go by.",
              "Smooth air up here. You should try it."
            ],
            "trailing": [
              "Little bump. Pilot's not worried.",
              "Still cruising. The landing is what counts."
            ],
            "win": [
              "Smooth landing. Thanks for flying with me.",
              "Never touched the throttle. Didn't need to.",
              "Steady wins the long flight."
            ],
            "loss": [
              "Clean flying, my friend. Respect.",
              "I'll refuel and circle back."
            ]
          }
        },
        {
          "id": "berner", "displayName": "Berner", "parodyAlias": "Burner",
          "title": "The Connoisseur", "tier": 2,
          "playStyle": "Quality over volume; balanced heat, clean finishes.",
          "stats": { "lungs": 80, "stamina": 84, "heat": 70, "consistency": 92, "clutch": 78, "pace": 72 },
          "preferredPresets": ["diamonds"],
          "signature": { "kind": "qualityControl", "name": "Quality Control",
            "description": "Clean Finish (Efficiency) x1.25.",
            "params": { "multiplier": 1.25 } },
          "palette": ["#2E6B4F", "#D9C7A3"], "monogram": "BN", "isFinalBoss": false,
          "unlock": { "lightingPresetID": "persona.berner", "accentColorHex": "#2E6B4F" },
          "banter": {
            "intro": [
              "I only bring top-shelf technique. Let's see what you've got curated.",
              "Diamonds in the chamber, terps on the nose. This is a tasting, not a race.",
              "Quality over quantity. Always."
            ],
            "leading": [
              "Notice the clean finish? That's the whole point.",
              "You're chasing volume. I'm chasing flavor."
            ],
            "trailing": [
              "Even the best batch needs a minute to cure.",
              "One round doesn't grade a harvest."
            ],
            "win": [
              "Top shelf, start to finish.",
              "Clean finish, clean win. That's quality control.",
              "Appreciate the session. Bring better terps next time."
            ],
            "loss": [
              "That was genuinely well done. I'd put it on the top shelf.",
              "Respect the craft. I'll be back with a fresh batch."
            ]
          }
        },
        {
          "id": "tommy-chong", "displayName": "Tommy Chong", "parodyAlias": "Tommy Chung",
          "title": "The Original", "tier": 3,
          "playStyle": "Decades of technique; steady, long sessions.",
          "stats": { "lungs": 78, "stamina": 92, "heat": 58, "consistency": 90, "clutch": 72, "pace": 52 },
          "preferredPresets": ["low-and-slow"],
          "signature": { "kind": "oldSchool", "name": "Old School",
            "description": "Immune to fatigue in rounds 1-2.",
            "params": { "throughRound": 2 } },
          "palette": ["#8C6D46", "#E3D5B8"], "monogram": "TC", "isFinalBoss": false,
          "unlock": { "lightingPresetID": "persona.tommy-chong", "accentColorHex": "#8C6D46" },
          "banter": {
            "intro": [
              "I was perfecting a steady pull before your device was a sketch on a napkin.",
              "Low and slow, man. Patience is the oldest trick there is.",
              "Pull up a chair. These sessions go long with me."
            ],
            "leading": [
              "See? Old school still hits the ready window.",
              "Relax, man. You're gripping that pull too tight."
            ],
            "trailing": [
              "Eh, I'm just warming up. Takes a few decades.",
              "No stress. The groove comes back around."
            ],
            "win": [
              "Experience, man. Can't rush it, can't fake it.",
              "Good session. You've got the spirit, just add a few more years.",
              "Steady as she goes. That's how it's always been done."
            ],
            "loss": [
              "Far out. You've got real technique.",
              "Nice one. The student teaches the teacher today."
            ]
          }
        },
        {
          "id": "mike-tyson", "displayName": "Mike Tyson", "parodyAlias": "Mike Tysen",
          "title": "Iron Lungs", "tier": 3,
          "playStyle": "Explosive opening rips, fades late.",
          "stats": { "lungs": 95, "stamina": 60, "heat": 85, "consistency": 68, "clutch": 70, "pace": 88 },
          "preferredPresets": ["max-vapor"],
          "signature": { "kind": "firstRoundKnockout", "name": "First-Round Knockout",
            "description": "+15% in round 1, -10% in rounds 2-3.",
            "params": { "roundOneBonus": 0.15, "laterPenalty": 0.10 } },
          "palette": ["#B22222", "#1C1C1C"], "monogram": "MT", "isFinalBoss": false,
          "unlock": { "lightingPresetID": "persona.mike-tyson", "accentColorHex": "#B22222" },
          "banter": {
            "intro": [
              "Bell rings, I come out swinging. First round is mine.",
              "I don't do warm-ups. The chamber's hot and so am I.",
              "Hope you trained for this. I open strong."
            ],
            "leading": [
              "That's a first-round combination right there.",
              "You're on the ropes and the chamber hasn't even cooled."
            ],
            "trailing": [
              "Later rounds are a grind. I'm still standing.",
              "Okay, you landed one. Keep your guard up."
            ],
            "win": [
              "Clean rip, clean win. Ring the bell.",
              "Explosive start, solid finish. That's championship form.",
              "Good fight. You threw some sharp pulls."
            ],
            "loss": [
              "You outlasted me. That's real ring craft.",
              "Respect. I'm back in the gym tomorrow."
            ]
          }
        },
        {
          "id": "b-real", "displayName": "B-Real", "parodyAlias": "Bee-Reel",
          "title": "The Cloud Architect", "tier": 3,
          "playStyle": "Consistent high-temp technique; rarely off his mark.",
          "stats": { "lungs": 92, "stamina": 84, "heat": 90, "consistency": 80, "clutch": 78, "pace": 82 },
          "preferredPresets": ["max-vapor"],
          "signature": { "kind": "cloudWall", "name": "Cloud Wall",
            "description": "Smoothness never drops below 70% of his best.",
            "params": { "floor": 0.7 } },
          "palette": ["#4A6FA5", "#C0C0C0"], "monogram": "BR", "isFinalBoss": false,
          "unlock": { "lightingPresetID": "persona.b-real", "accentColorHex": "#4A6FA5" },
          "banter": {
            "intro": [
              "I draw up the blueprint before I draw the rip.",
              "High heat, steady hands, solid foundation. Let's build.",
              "Every cloud I make is load-bearing."
            ],
            "leading": [
              "Right on the mark. Blueprint's holding.",
              "You're building on sand. I'm building on terps."
            ],
            "trailing": [
              "Small crack in the foundation. Easy patch.",
              "Architects revise. Watch the next draft."
            ],
            "win": [
              "Structure, consistency, clean lines. Built to last.",
              "That's a cloud with a permit. Signed and stamped.",
              "Solid session. Your framework needs work."
            ],
            "loss": [
              "That's a clean build. I'm impressed.",
              "Back to the drafting table. Good game."
            ]
          }
        },
        {
          "id": "wiz-khalifa", "displayName": "Wiz Khalifa", "parodyAlias": "Whiz Kalifa",
          "title": "The Quick-Draw", "tier": 4,
          "playStyle": "Fast pace and high heat; quick, repeatable rounds with clean form.",
          "stats": { "lungs": 90, "stamina": 88, "heat": 88, "consistency": 80, "clutch": 78, "pace": 96 },
          "preferredPresets": ["max-vapor"],
          "signature": { "kind": "backAgain", "name": "Back Again",
            "description": "An extra round in Endurance-style rules: retakes one lost round per match.",
            "params": { "retakes": 1 } },
          "palette": ["#F2C14E", "#2B2B2B"], "monogram": "WK", "isFinalBoss": false,
          "unlock": { "lightingPresetID": "persona.wiz-khalifa", "accentColorHex": "#F2C14E" },
          "banter": {
            "intro": [
              "I'm ready again before your chamber cools. Let's keep it moving.",
              "Quick rounds, high heat, clean form. That's the routine.",
              "Blink and I'm loaded for the next one."
            ],
            "leading": [
              "Fast and clean. Still waiting on you.",
              "I already reset. You're still exhaling."
            ],
            "trailing": [
              "Quick reset. Next round's mine.",
              "Speed's nothing without form. Tightening up."
            ],
            "win": [
              "Fast hands, clean pulls, done. Next.",
              "Good pace. Mine was just quicker.",
              "Repeatable form wins every time."
            ],
            "loss": [
              "You had the faster rhythm today. Respect.",
              "Okay, a quick-draw tip of the hat to you."
            ]
          }
        },
        {
          "id": "willie-nelson", "displayName": "Willie Nelson", "parodyAlias": "Billy Nelsen",
          "title": "The Outlaw OG", "tier": 4,
          "playStyle": "Low and slow forever; unmatched endurance; never tilts.",
          "stats": { "lungs": 82, "stamina": 99, "heat": 55, "consistency": 96, "clutch": 82, "pace": 58 },
          "preferredPresets": ["low-and-slow"],
          "signature": { "kind": "roadDog", "name": "Road Dog",
            "description": "No fatigue, ever; immune to momentum swings.",
            "params": {} },
          "palette": ["#6B4226", "#D4A373"], "monogram": "WN", "isFinalBoss": false,
          "unlock": { "lightingPresetID": "persona.willie-nelson", "accentColorHex": "#D4A373" },
          "banter": {
            "intro": [
              "Pull up a stool. I've been doing low and slow longer than this tune's been playing.",
              "No hurry out here. The session lasts as long as the road does.",
              "Easy draw, easy mind. Let's take our time."
            ],
            "leading": [
              "Slow and steady, partner. That's the only speed I own.",
              "You're rushing the chorus, friend."
            ],
            "trailing": [
              "Long road. One bad mile doesn't change the trip.",
              "I don't tilt. I just tune up."
            ],
            "win": [
              "Steady all the way home. Good picking, partner.",
              "Endurance never goes out of style.",
              "That's a long, easy session the way it ought to be."
            ],
            "loss": [
              "Well, you played that one sweet. Tip of the hat.",
              "Fine session, friend. I'll catch you down the line."
            ]
          }
        },
        {
          "id": "snoop-dogg", "displayName": "Snoop Dogg", "parodyAlias": "Smoop Dogg",
          "title": "The Smooth Operator", "tier": 4,
          "playStyle": "Smooth, unhurried long pulls; never breaks form.",
          "stats": { "lungs": 93, "stamina": 97, "heat": 80, "consistency": 95, "clutch": 88, "pace": 86 },
          "preferredPresets": ["balanced-hot"],
          "signature": { "kind": "neverCoughs", "name": "Never Coughs",
            "description": "Immune to random negative events; smoothness bonus x1.1.",
            "params": { "smoothnessMultiplier": 1.1 } },
          "palette": ["#5B3A8C", "#7BC67E"], "monogram": "SD", "isFinalBoss": false,
          "unlock": { "lightingPresetID": "persona.snoop-dogg", "accentColorHex": "#5B3A8C" },
          "banter": {
            "intro": [
              "Easy now. We do this smooth, long and unbothered.",
              "I don't rush a rip. The rip comes to me.",
              "Relax your shoulders. This is gonna be a smooth one."
            ],
            "leading": [
              "Steady draw, no wasted motion. That's the operation.",
              "You're working way too hard over there."
            ],
            "trailing": [
              "Cool, calm, collected. The lead comes back around.",
              "No sweat. Smooth always catches up."
            ],
            "win": [
              "Long, steady, effortless. That's the style.",
              "Never broke form once. Good session though.",
              "Smooth wins it. Stay easy."
            ],
            "loss": [
              "That was smooth. I gotta give you that.",
              "Respect the steady hand. Run it back sometime."
            ]
          }
        },
        {
          "id": "method-man-redman", "displayName": "Method Man & Redman", "parodyAlias": "Method & Red",
          "title": "The Tag Team", "tier": 4,
          "playStyle": "Two styles, alternating rounds.",
          "stats": { "lungs": 88, "stamina": 86, "heat": 84, "consistency": 82, "clutch": 85, "pace": 85 },
          "preferredPresets": ["balanced", "max-vapor"],
          "signature": { "kind": "tagOut", "name": "Tag Out",
            "description": "Round 3 takes the better of two sampled performances.",
            "params": { "round": 3 } },
          "palette": ["#D62828", "#FCBF49"], "monogram": "MR", "isFinalBoss": false,
          "unlock": { "lightingPresetID": "persona.method-man-redman", "accentColorHex": "#FCBF49" },
          "banter": {
            "intro": [
              "Two of us, two styles. Good luck guessing which one shows up.",
              "One of us goes balanced, the other goes cloud. You get both.",
              "Tag team rules: we cover each other's weak spots."
            ],
            "leading": [
              "Clean handoff, clean pull. Teamwork.",
              "You're facing a double act and it shows."
            ],
            "trailing": [
              "Hold up, swapping in the other guy.",
              "Tag out, fresh legs, fresh rip."
            ],
            "win": [
              "Double the style, one result.",
              "Tag team takes it. Good effort, though.",
              "We picked the best of both. Always do."
            ],
            "loss": [
              "You beat both of us. That's a two-for-one, respect.",
              "Okay, regroup in the corner. Good game."
            ]
          }
        },
        {
          "id": "chief-keef", "displayName": "Chief Keef", "parodyAlias": "Chief Leaf",
          "title": "Lungs of Steel", "tier": 5,
          "playStyle": "The technical ceiling: flawless timing and ice-steady draws at high heat, round after round, without ever losing form.",
          "stats": { "lungs": 99, "stamina": 96, "heat": 99, "consistency": 85, "clutch": 95, "pace": 99 },
          "preferredPresets": ["hot-cloud"],
          "signature": { "kind": "lungsOfSteel", "name": "Lungs of Steel",
            "description": "Holds a long, perfectly steady draw every round and never breaks form; +8% in a deciding round 3.",
            "params": { "smoothnessFloor": 0.9, "decidingBonus": 0.08 } },
          "palette": ["#A8B2BD", "#0D1B2A"], "monogram": "CK", "isFinalBoss": true,
          "unlock": { "lightingPresetID": "persona.chief-keef", "accentColorHex": "#A8B2BD", "appIconID": "lungs-of-steel" },
          "banter": {
            "intro": [
              "You made it to the top of the ladder. Now try holding a draw like mine.",
              "Hot cloud profile, perfect timing, zero wobble. That's the standard.",
              "Every round, same form. I don't have off days."
            ],
            "leading": [
              "Steel steady. Your meter's shaking.",
              "Flawless window, flawless pull. Keep up."
            ],
            "trailing": [
              "Interesting. Most people don't get this close.",
              "Round three is where the ceiling shows."
            ],
            "win": [
              "The ceiling's still mine. Come back stronger.",
              "Perfect draw, perfect round. That's the final boss.",
              "Good climb. The top is a different altitude."
            ],
            "loss": [
              "You held a steadier draw than me. That's a first.",
              "Lungs of steel, and you matched them. Respect."
            ]
          }
        }
      ]
    }
    """#
}
