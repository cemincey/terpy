import SwiftUI
import TerpyKit
import UIKit

/// "Last writes": the lighting ledger (path, bytes, result, errno, read-back, format) and the
/// Test lantern self-test. Collapsed by default; the same lines go into the diagnostics export.
struct LightsWritesContent: View {
    @Environment(\.theme) private var theme
    @Bindable var store: LightingStore

    var body: some View {
        let p = theme.palette
        VStack(alignment: .leading, spacing: theme.space.rowGap) {
            selfTestBlock
            Divider().overlay(p.stroke)
            if let f = store.rememberedFormat {
                Label("This device took colour as: \(f.displayName)", systemImage: "memorychip")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
            let entries = Array(store.ledgerEntries.prefix(20))
            if entries.isEmpty {
                Text("No lighting reads or writes yet.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
            }
            ForEach(entries) { e in row(e) }
            AdaptiveRow(spacing: Space.s) {
                TButton("Copy", systemImage: "doc.on.doc", kind: .chip) {
                    UIPasteboard.general.string = store.ledger.exportLines().joined(separator: "\n")
                }
                TButton("Clear", systemImage: "trash", kind: .chip) { store.ledger.clear(); store.noteLedgerChanged() }
            }
            Text("Also included in Settings → Advanced → Diagnostics → Export log.")
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
        }
    }

    // MARK: Test lantern

    @ViewBuilder private var selfTestBlock: some View {
        let p = theme.palette
        Text("Test lantern")
            .font(theme.type.headline)
            .foregroundStyle(p.textPrimary)
        Text("Shows red, green, blue and white in turn, says what the device answered at each step, then puts the lantern back how it was.")
            .font(theme.type.caption)
            .foregroundStyle(p.textSecondary)
        switch store.selfTest {
        case .idle:
            EmptyView()
        case .running:
            HStack(spacing: Space.s) {
                TLoader(small: true)
                Text("Cycling red, green, blue, white…").font(theme.type.callout).foregroundStyle(p.textSecondary)
            }
            .accessibilityElement(children: .combine)
        case .done(let report):
            ForEach(Array(report.steps.enumerated()), id: \.offset) { _, s in
                let (symbol, tint): (String, Color) = {
                    switch s.confirmation {
                    case .confirmed: ("checkmark.circle.fill", p.success)
                    case .sentUnconfirmed: ("questionmark.circle", p.warning)
                    case .failed: ("xmark.octagon.fill", p.danger)
                    }
                }()
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(s.label).font(theme.type.body).foregroundStyle(p.textPrimary)
                        Text(s.answer).font(theme.type.caption).foregroundStyle(p.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            Text(report.restoreNote).font(theme.type.caption).foregroundStyle(p.textSecondary)
            TButton("Dismiss", kind: .chip) { store.dismissSelfTest() }
        }
        TButton(store.selfTest == .running ? "Testing…" : "Test lantern", systemImage: "wand.and.stars", kind: .secondary, fullWidth: true) {
            store.runSelfTest()
        }
        .disabled(!store.canWrite || store.heating || store.selfTest == .running)
        .accessibilityIdentifier("lights.selfTest")
        if store.heating { DisabledReason("Not during a heat cycle.") }
    }

    // MARK: Ledger row

    private func row(_ e: LightingLedgerEntry) -> some View {
        let p = theme.palette
        let (symbol, tint): (String, Color) = {
            switch e.result {
            case .ok: ("checkmark.circle", p.textSecondary)
            case .warning: ("exclamationmark.triangle.fill", p.warning)
            case .failed: ("xmark.octagon.fill", p.danger)
            }
        }()
        let stamp = e.time.formatted(date: .omitted, time: .standard)
        return HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("\(stamp)  \(e.kind == .write ? "Write" : "Read") \(e.path)")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textPrimary)
                Text(detail(e))
                    .font(theme.surface == .plate ? theme.type.caption : .system(.caption2, design: .monospaced))
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(e.result == .failed ? "Failed. " : e.result == .warning ? "Warning. " : "")\(stamp) \(e.kind == .write ? "write" : "read") \(e.path). \(detail(e))")
    }

    private func detail(_ e: LightingLedgerEntry) -> String {
        var parts = ["\(e.byteCount) B " + (e.bytesHex.isEmpty ? "-" : e.bytesHex), e.result.rawValue]
        if let n = e.errno { parts.append("errno \(n)") }
        if let r = e.readBack { parts.append("read-back \(r)") }
        if let f = e.format { parts.append("format \(f)") }
        if let n = e.note { parts.append(n) }
        return parts.joined(separator: " · ")
    }

    static func summary(_ store: LightingStore) -> String {
        guard let last = store.ledgerEntries.first else { return "Nothing written yet" }
        return "\(last.result == .failed ? "Failed" : last.result == .warning ? "Warning" : "OK"): \(last.path)"
    }
}
