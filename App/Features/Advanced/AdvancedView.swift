import SwiftUI
import TerpyKit

/// Settings → Advanced (§7.10, hidden behind the "Show advanced" toggle): path browser,
/// read/watch any documented path, allowlisted writes, the raw frame console behind "Unsafe
/// writes" (type TERPY; re-locks on every launch), and diagnostics. Hard-blocked paths
/// (factory reset, heater tuning) are never listed and can't be read or written (§12.1).
struct AdvancedView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var askUnlock = false
    @State private var typed = ""

    var body: some View {
        let settings = M8Hub.settings(model)
        TScreen(id: "advanced", title: "Advanced", subtitle: "For poking at the protocol", showsNavBar: true) {
            TCard {
                SettingsLinkRow(title: "Path browser", detail: "\(AdvancedConsolePolicy.browsablePaths.count) known paths · read, watch, write",
                                systemImage: "list.bullet.rectangle", accessibilityID: "advanced.paths") { PathBrowserView() }
                SettingsLinkRow(title: "Diagnostics", detail: "RSSI, MTU, connection events, frame log, export",
                                systemImage: "waveform.path.ecg", accessibilityID: "advanced.diagnostics") { DiagnosticsView() }
            }

            TSectionLabel(text: "Unsafe writes")
            TCard {
                TToggle("Unsafe writes", isOn: Binding(get: { settings.unsafeWritesUnlocked }, set: { on in
                    if on { typed = ""; askUnlock = true } else { settings.unsafeWritesUnlocked = false }
                }), accessibilityID: "advanced.unsafe")
                SettingsNote("Unlocks the raw frame console until Terpy restarts. Factory-reset, heater-tuning and mode commands stay blocked even then, and temperatures still clamp to the device limits.")
                if settings.unsafeWritesUnlocked {
                    SettingsLinkRow(title: "Raw frame console", systemImage: "chevron.left.forwardslash.chevron.right",
                                    accessibilityID: "advanced.raw") { RawConsoleView() }
                }
            }
            if model.device.isDemo { SettingsNote("Demo mode: everything here talks to the virtual Proxy.") }
        }
        .alert("Type \(AdvancedConsolePolicy.unlockWord) to unlock", isPresented: $askUnlock) {
            TextField(AdvancedConsolePolicy.unlockWord, text: $typed)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button("Unlock", role: .destructive) {
                settings.unsafeWritesUnlocked = AdvancedConsolePolicy.unlockAccepted(typed)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Raw frames go straight to the device. Only use this if you know the protocol.")
        }
    }
}

struct PathBrowserView: View {
    @Environment(\.theme) private var theme
    @State private var query = ""

    var body: some View {
        let p = theme.palette
        let q = query.lowercased()
        let specs = AdvancedConsolePolicy.browsablePaths.filter {
            q.isEmpty || $0.path.lowercased().contains(q) || $0.name.lowercased().contains(q) || $0.meaning.lowercased().contains(q)
        }
        TScreen(id: "advanced.paths", title: "Paths", showsNavBar: true) {
            TextField("Search paths", text: $query)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(Space.m).themedSurface(.control).foregroundStyle(p.textPrimary)
            TCard {
                ForEach(specs, id: \.path) { spec in
                    NavigationLink { PathDetailView(spec: spec) } label: {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(spec.path).font(.system(.callout, design: .monospaced)).foregroundStyle(p.textPrimary)
                            Text("\(spec.name) · \(PathDetailView.accessText(spec.access)) · \(spec.meaning)")
                                .font(theme.type.caption).foregroundStyle(p.textSecondary).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct PathDetailView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var spec: PathSpec
    @State private var value: [UInt8]?
    @State private var errorText: String?
    @State private var watching = false
    @State private var hexDraft = ""
    @State private var note: String?

    static func accessText(_ a: PathAccess) -> String {
        var parts: [String] = []
        if a.contains(.read) { parts.append("R") }
        if a.contains(.write) { parts.append("W") }
        if a.contains(.watch) { parts.append("watch") }
        return parts.joined(separator: "/")
    }

    var body: some View {
        let p = theme.palette
        let writable = AdvancedConsolePolicy.writeAllowlist.contains(spec.path)
        TScreen(id: "advanced.path", title: spec.name, subtitle: spec.path, showsNavBar: true) {
            TCard {
                SettingsValueRow("Access", Self.accessText(spec.access))
                SettingsValueRow("Encoding", "\(spec.encoding)")
                SettingsNote(spec.meaning)
            }
            TCard {
                HStack {
                    TButton("Read", systemImage: "arrow.down.circle", kind: .primary) { Task { await read() } }
                    TToggle("Watch", isOn: $watching)
                }
                SettingsNote("Watch re-reads every 0.5 s while this screen is open.")
                if let value {
                    ForEach(AdvancedConsolePolicy.interpretations(value), id: \.self) { line in
                        Text(line).font(.system(.caption, design: .monospaced)).foregroundStyle(p.textPrimary).textSelection(.enabled)
                    }
                }
                if let errorText { SettingsNote(errorText, tone: .danger) }
            }
            if writable {
                TSectionLabel(text: "Write (allowlisted)")
                TCard {
                    TextField("Hex bytes, e.g. 01 or 00 00 c8 42", text: $hexDraft)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(Space.m).themedSurface(.control).foregroundStyle(p.textPrimary)
                    TButton("Write and read back", systemImage: "arrow.up.circle", fullWidth: true) { Task { await write() } }
                    if let note { SettingsNote(note, tone: .success) }
                    SettingsNote("Goes through the device-safety floor: temperatures and times are range-checked; times need a proven unit.")
                }
            } else {
                SettingsNote("Not on the write allowlist. Read-only here.")
            }
        }
        .task(id: watching) {
            guard watching else { return }
            while !Task.isCancelled && watching {
                await read()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func read() async {
        do {
            value = try await model.device.advancedRead(spec.path)
            errorText = nil
        } catch {
            errorText = m8ErrorText(error)
        }
    }

    private func write() async {
        note = nil
        guard let bytes = AdvancedConsolePolicy.parseHex(hexDraft) else { errorText = "That isn't valid hex."; return }
        do {
            let back = try await model.device.advancedWrite(spec.path, value: bytes)
            value = back
            errorText = nil
            note = back == bytes ? "Written and read back identically." : "Written; the device reads back " + AdvancedConsolePolicy.hexString(back) + "."
        } catch {
            errorText = m8ErrorText(error)
        }
    }
}

struct RawConsoleView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var opcode: Opcode = .readShort
    @State private var payloadHex = ""
    @State private var pathHelper = ""
    @State private var lines: [String] = []

    var body: some View {
        let p = theme.palette
        let unlocked = M8Hub.settings(model).unsafeWritesUnlocked
        TScreen(id: "advanced.raw", title: "Raw frames", subtitle: unlocked ? "Unlocked until restart" : "Locked", showsNavBar: true) {
            if !unlocked {
                SettingsNote("Unsafe writes is off. Turn it on in Advanced (type TERPY).", tone: .danger)
            } else {
                TCard {
                    Picker("Opcode", selection: $opcode) {
                        ForEach(AdvancedConsolePolicy.rawOpcodes, id: \.self) { op in
                            Text("\(AdvancedConsolePolicy.hex(op.rawValue)) \(String(describing: op))").tag(op)
                        }
                    }
                    .pickerStyle(.menu).tint(p.accentText)
                    TextField("Path helper (fills the payload)", text: $pathHelper)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(Space.m).themedSurface(.control).foregroundStyle(p.textPrimary)
                    TButton("Build payload from path", systemImage: "hammer") { buildPayload() }
                    TextField("Payload hex", text: $payloadHex, axis: .vertical)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(Space.m).themedSurface(.control).foregroundStyle(p.textPrimary)
                    TButton("Send", systemImage: "paperplane", kind: .primary, fullWidth: true) { Task { await send() } }
                    SettingsNote("Sequence numbers are added for you. Handle writes, auth, watch and mode frames aren't available; hard-blocked paths are refused.")
                }
                TSectionLabel(text: "Log")
                TCard {
                    if lines.isEmpty { SettingsNote("Nothing sent yet.") }
                    ForEach(Array(lines.enumerated().reversed()), id: \.offset) { _, l in
                        Text(l).font(.system(.caption2, design: .monospaced)).foregroundStyle(p.textPrimary).textSelection(.enabled)
                    }
                }
            }
        }
    }

    private func buildPayload() {
        let path = pathHelper.trimmingCharacters(in: .whitespaces)
        guard !path.isEmpty else { return }
        let bytes: [UInt8]
        switch opcode {
        case .readShort: bytes = Payload.readShort(path: path, maxLength: 64)
        case .statShort: bytes = Payload.statShort(path: path)
        case .open: bytes = Payload.open(path: path)
        case .writeShort: bytes = Payload.writeShort(path: path, value: [])
        default: bytes = []
        }
        payloadHex = AdvancedConsolePolicy.hexString(bytes)
    }

    private func send() async {
        guard M8Hub.settings(model).unsafeWritesUnlocked else { return }
        guard let payload = AdvancedConsolePolicy.parseHex(payloadHex) else { lines.append("✗ payload isn't valid hex"); return }
        let head = "→ \(AdvancedConsolePolicy.hex(opcode.rawValue)) " + AdvancedConsolePolicy.hexString(payload)
        do {
            let reply = try await model.device.advancedRawFrame(opcode: opcode.rawValue, payload: payload)
            lines.append(head + "\n← ok " + AdvancedConsolePolicy.hexString(reply))
        } catch {
            lines.append(head + "\n✗ " + m8ErrorText(error))
        }
        if lines.count > 200 { lines.removeFirst(lines.count - 200) }
    }
}
