import Foundation
import TerpyKit

/// Facts for the Diagnostics "Check connection" list, derived from state the app already holds
/// (link status, dashboard, last draw reading). Reads only: no BLE traffic, no writes.
extension DeviceStore {
    var connectionFacts: ConnectionFacts {
        let demo = isDemo
        let up: Bool
        switch link {
        case .connected, .unlocking, .readingDevice: up = true
        default: up = false
        }
        var f = ConnectionFacts(isDemo: demo)
        f.bluetoothOn = bluetoothIsOn
        switch link {
        case .connecting, .unlocking, .readingDevice, .connected: f.deviceFound = true
        case .waitingForDevice, .reconnecting: f.deviceFound = false
        default: f.deviceFound = nil
        }
        switch link {
        case .connected, .unlocking, .readingDevice: f.connected = true
        case .connecting: f.connected = nil
        case .none, .waitingForDevice, .reconnecting, .failed: f.connected = false
        case .keyMissing: f.connected = nil
        }
        if demo && link == .connected {
            f.unlocked = true
        } else if link == .keyMissing || !hasAccessKey {
            f.unlocked = false
        } else if link == .connected || link == .readingDevice {
            f.unlocked = true
        }
        if up && link == .connected {
            f.stateReadable = dashboard.operatingState != nil
            f.temperatureReadable = dashboard.tempC != nil
        }
        if latestDrawRaw != nil {
            f.drawReadingPresent = true
        } else if up && drawReadingMissing {
            f.drawReadingPresent = false
        }
        return f
    }

    var connectionStages: [ConnectionStage] { ConnectionCheck.evaluate(connectionFacts) }
}
