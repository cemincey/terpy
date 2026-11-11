import Foundation
import Observation
import SwiftUI

/// App-side heat phase used by the shell UI. M3/M4 map TerpyKit's state machine onto this.
enum HeatPhase: String, CaseIterable, Sendable {
    case idle, preheat, ready, active, cooldown

    var label: String {
        switch self {
        case .idle: "Idle"
        case .preheat: "Preheat"
        case .ready: "Ready"
        case .active: "Active"
        case .cooldown: "Cooldown"
        }
    }

    /// Ring segments drawn on the dial (idle has none).
    static let ring: [HeatPhase] = [.preheat, .ready, .active, .cooldown]

    var isRunning: Bool { self != .idle }
}

struct DemoProfile: Identifiable, Hashable, Sendable {
    var id: Int
    var name: String
    var tempF: Int
    var seconds: Int
    var colorHex: UInt32

    var color: Color { Color(hex: colorHex) }
}

/// Canned / animated device values for Demo mode and screenshots.
///
/// Deliberately independent of TerpyKit for M2: a later milestone swaps this for TerpyKit's
/// `MockPuffco` behind the same store surface. Nothing here touches Bluetooth; "heat" only
/// animates numbers, and it only starts from a direct tap (§12.1 still applies to the UI flow).
@MainActor
@Observable
final class DemoDeviceSource {
    // Status rail
    var deviceName = "Proxy"
    var model = "Puffco Proxy"
    var isConnected = true
    var battery: Double = 0.78
    var isCharging = false
    var signalBars = 3

    // Heat
    var phase: HeatPhase = .idle
    var heaterF: Double = 74
    var timeRemaining: Int = 0
    var boostCount = 0

    // Profiles
    var profiles: [DemoProfile] = [
        DemoProfile(id: 0, name: "Flavor", tempF: 485, seconds: 45, colorHex: 0x7FE3FF),
        DemoProfile(id: 1, name: "Balanced", tempF: 525, seconds: 40, colorHex: 0xFFC46B),
        DemoProfile(id: 2, name: "Max Vapor", tempF: 565, seconds: 35, colorHex: 0xFF8A3D),
        DemoProfile(id: 3, name: "Care", tempF: 410, seconds: 60, colorHex: 0x9B8CFF),
    ]
    var activeProfileID = 1

    // Today strip
    var todayDabs = 3
    var bestRipScore = 87
    var faceoffWins = 4
    var faceoffLosses = 2

    /// Demo safety clamp (mirrors the device envelope used by TerpyKit's HeatLimits later).
    static let tempRangeF: ClosedRange<Double> = 400...620

    private var loop: Task<Void, Never>?
    private(set) var frozen = false

    var activeProfile: DemoProfile {
        profiles.first { $0.id == activeProfileID } ?? profiles[0]
    }

    var targetF: Double {
        get { Double(activeProfile.tempF) }
        set {
            let clamped = min(max(newValue, Self.tempRangeF.lowerBound), Self.tempRangeF.upperBound)
            if let i = profiles.firstIndex(where: { $0.id == activeProfileID }) {
                profiles[i].tempF = Int((clamped / 5).rounded() * 5)
            }
        }
    }

    var cycleSeconds: Int { activeProfile.seconds + boostCount * 10 }

    /// Fraction of the cycle that has elapsed while active (0…1).
    var progress: Double {
        switch phase {
        case .idle: 0
        case .preheat: min(max((heaterF - 74) / max(targetF - 74, 1), 0), 1) * 0.25
        case .ready: 0.25
        case .active: 0.25 + 0.75 * (1 - Double(timeRemaining) / Double(max(cycleSeconds, 1)))
        case .cooldown: 1
        }
    }

    // MARK: Freezing for screenshots

    /// A fixed, representative "mid-session" state for deterministic screenshots.
    func freezeForScreenshots() {
        stopLoop()
        frozen = true
        activeProfileID = 2
        phase = .active
        heaterF = 561
        timeRemaining = 24
        boostCount = 1
        battery = 0.78
        isCharging = false
    }

    // MARK: User actions (direct taps only)

    func startHeat() {
        guard !phase.isRunning else { return }
        phase = .preheat
        boostCount = 0
        timeRemaining = cycleSeconds
        startLoop()
    }

    func stopHeat() {
        guard phase.isRunning else { return }
        phase = .cooldown
        timeRemaining = 0
        startLoop()
    }

    func boost() {
        guard phase == .active || phase == .ready else { return }
        boostCount += 1
        timeRemaining += 10
    }

    func selectProfile(_ id: Int) {
        guard !phase.isRunning else { return }
        activeProfileID = id
    }

    // MARK: Animation loop

    private func startLoop() {
        guard !frozen, loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self else { return }
                if !self.tick() { break }
            }
            self?.loop = nil
        }
    }

    private func stopLoop() {
        loop?.cancel()
        loop = nil
    }

    private var tickCount = 0

    /// Returns false when the cycle is over and the loop can stop.
    private func tick() -> Bool {
        tickCount += 1
        let wholeSecond = tickCount % 4 == 0
        switch phase {
        case .idle:
            return false
        case .preheat:
            heaterF = min(heaterF + 18, targetF)
            if heaterF >= targetF { phase = .ready }
        case .ready:
            if wholeSecond { phase = .active }
        case .active:
            heaterF = targetF + sin(Double(tickCount) / 3) * 4
            if wholeSecond { timeRemaining -= 1 }
            if timeRemaining <= 0 { phase = .cooldown; timeRemaining = 0 }
        case .cooldown:
            heaterF = max(heaterF - 12, 74)
            if heaterF <= 74 { phase = .idle; return false }
        }
        return true
    }
}
