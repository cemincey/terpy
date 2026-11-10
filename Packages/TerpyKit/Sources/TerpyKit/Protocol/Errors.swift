import Foundation

/// Reply status byte: errno-style, 0 = OK (research 02 §3.7).
public enum DeviceStatus: Sendable, Equatable {
    case ok
    case permissionDenied      // 1
    case pathNotFound          // 2
    case badFileHandle         // 9
    case fileExists            // 17
    case invalidValue          // 22
    case tooManyOpenFiles      // 23
    case fileTooLarge          // 27
    case targetDisconnected    // 32
    case protocolError         // 71
    case notSupported          // 134
    case other(UInt8)

    public init(code: UInt8) {
        switch code {
        case 0: self = .ok
        case 1: self = .permissionDenied
        case 2: self = .pathNotFound
        case 9: self = .badFileHandle
        case 17: self = .fileExists
        case 22: self = .invalidValue
        case 23: self = .tooManyOpenFiles
        case 27: self = .fileTooLarge
        case 32: self = .targetDisconnected
        case 71: self = .protocolError
        case 134: self = .notSupported
        default: self = .other(code)
        }
    }

    public var code: UInt8 {
        switch self {
        case .ok: 0
        case .permissionDenied: 1
        case .pathNotFound: 2
        case .badFileHandle: 9
        case .fileExists: 17
        case .invalidValue: 22
        case .tooManyOpenFiles: 23
        case .fileTooLarge: 27
        case .targetDisconnected: 32
        case .protocolError: 71
        case .notSupported: 134
        case .other(let c): c
        }
    }

    public var meaning: String {
        switch self {
        case .ok: "OK"
        case .permissionDenied: "Permission denied"
        case .pathNotFound: "Path not found"
        case .badFileHandle: "Bad file handle"
        case .fileExists: "File exists"
        case .invalidValue: "Invalid value"
        case .tooManyOpenFiles: "Too many open files"
        case .fileTooLarge: "File too large"
        case .targetDisconnected: "Target is disconnected"
        case .protocolError: "Protocol error"
        case .notSupported: "Operation not supported"
        case .other(let c): "Device error \(c)"
        }
    }
}

/// Typed errors (§5.6). Every case has plain-language text and a next step.
public enum TerpyError: Error, Sendable, Equatable {
    case transport(String)
    case timeout(String)
    case auth(String)
    case protocolError(code: UInt8, context: String)
    case outOfRange(String)
    case notSupported(String)
    case unsafeWrite(String)
    case interlock(String)
    case notConnected

    public var userMessage: String {
        switch self {
        case .transport(let d):
            "Bluetooth problem (\(d)). Move closer to the device and try again."
        case .timeout(let what):
            "The device didn't answer (\(what)). Check it's awake and nearby, then retry."
        case .auth(let d):
            "Couldn't unlock the device (\(d)). Disconnect, wait a few seconds, and reconnect."
        case .protocolError(let code, let ctx):
            "The device refused \(ctx): \(DeviceStatus(code: code).meaning). Try again; if it repeats, export diagnostics."
        case .outOfRange(let d):
            "That value is out of range: \(d). Pick a value inside the allowed limits."
        case .notSupported(let d):
            "Not supported on this device: \(d)."
        case .unsafeWrite(let d):
            "Blocked for safety: \(d). Terpy never sends this."
        case .interlock(let d):
            "Can't do that right now: \(d)."
        case .notConnected:
            "Not connected. Connect to your device first."
        }
    }
}
