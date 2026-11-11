import Foundation
import TerpyKit

/// Lighting's view of the device (M6). Kept out of `DeviceStore.swift` so the M4/M7 sessions can
/// edit that file in parallel.
extension DeviceStore {
    /// Which lighting encoding to use: Proxy CBOR for chamber type 4/5, else legacy 8-byte (§6.7).
    /// Demo mode (MockPuffco reports chamber 4) and screenshots are a Proxy.
    var lightingCapability: LightingCapability {
        if let raw = info?.chamber?.raw { return LightingCapability.from(chamberType: raw) }
        if isDemo { return .proxyCBOR }
        return info?.isProxy == true ? .proxyCBOR : .legacy8Byte
    }

    /// The session lighting may write to: only while fully connected (never mid-connect/unlock).
    var lightingSession: DeviceSession? { link.isConnected ? session : nil }

    /// The current heat phase as a lighting phase (same raw values).
    var lightingPhase: LightingPhase { LightingPhase(rawValue: phase.rawValue) ?? .idle }

    /// The app-wide lighting store bound to this device.
    var lighting: LightingStore { LightingStore.shared(for: self) }
}
