import Foundation
import TerpyKit

/// Lighting's view of the device (M6). Kept out of `DeviceStore.swift` so the M4/M7 sessions can
/// edit that file in parallel.
extension DeviceStore {
    /// Which lighting encoding to use. Proxy CBOR when any strong signal says Proxy (chamber 4/5, the
    /// device's own colours are CBOR, "Proxy" in its name), else legacy 8-byte (§6.7, R7). The chamber
    /// code alone is not trusted. Demo mode and screenshots are a Proxy.
    var lightingCapability: LightingCapability {
        if isDemo { return .proxyCBOR }
        guard let info else { return .legacy8Byte }
        return LightingCapability.detect(info.lightingSignals).capability
    }

    /// The session lighting may write to: only while fully connected (never mid-connect/unlock).
    var lightingSession: DeviceSession? { link.isConnected ? session : nil }

    /// The current heat phase as a lighting phase (same raw values).
    var lightingPhase: LightingPhase { LightingPhase(rawValue: phase.rawValue) ?? .idle }

    /// The app-wide lighting store bound to this device.
    var lighting: LightingStore { LightingStore.shared(for: self) }
}
