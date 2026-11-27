import SwiftUI
import TerpyKit

/// A navigation row inside a `TCard` (title, optional detail, chevron).
struct SettingsLinkRow<Destination: View>: View {
    @Environment(\.theme) private var theme
    var title: String
    var detail: String?
    var systemImage: String?
    var accessibilityID: String?
    @ViewBuilder var destination: () -> Destination

    var body: some View {
        let p = theme.palette
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: Space.m) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(theme.type.body.weight(theme.symbolWeight))
                        .foregroundStyle(p.accentText)
                        .frame(width: 24)
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(title).font(theme.type.body).foregroundStyle(p.textPrimary)
                    if let detail {
                        Text(detail).font(theme.type.caption).foregroundStyle(p.textSecondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(theme.type.caption.weight(.bold))
                    .foregroundStyle(p.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(TTapStyle())
        .accessibilityIdentifier(accessibilityID ?? "settings.link.\(title)")
    }
}

/// "Title …… value" row: the one implementation for Settings, Progression, Stats, Care and the
/// diagnostics screens (v2 R1 C2). At least 44 pt tall; label and value stack at accessibility text
/// sizes (`AdaptiveRow`) so neither is squeezed or clipped.
struct SettingsValueRow: View {
    @Environment(\.theme) private var theme
    var title: String
    var value: String
    /// Monospaced, selectable value (diagnostics bytes and counters).
    var monospaced = false

    init(_ title: String, _ value: String, monospaced: Bool = false) {
        self.title = title
        self.value = value
        self.monospaced = monospaced
    }

    var body: some View {
        let p = theme.palette
        AdaptiveRow(spacing: Space.m, alignment: .firstTextBaseline) {
            Text(title)
                .font(monospaced ? theme.type.callout : theme.type.body)
                .foregroundStyle(monospaced ? p.textSecondary : p.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            valueText
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var valueText: some View {
        let p = theme.palette
        if monospaced {
            Text(value)
                .font(theme.surface == .plate ? theme.type.callout : .system(.callout, design: .monospaced))
                .foregroundStyle(p.textPrimary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        } else {
            Text(value)
                .font(theme.type.numeralsSmall)
                .foregroundStyle(p.textSecondary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Small caption text in the theme's secondary color. Danger and success carry an icon as well as the
/// colour, so the tone is never colour alone (v2 R1 C5).
struct SettingsNote: View {
    @Environment(\.theme) private var theme
    enum Tone { case plain, danger, success }
    var text: String
    var tone: Tone = .plain

    init(_ text: String, tone: Tone = .plain) {
        self.text = text
        self.tone = tone
    }

    var body: some View {
        let p = theme.palette
        let color: Color = tone == .danger ? p.danger : tone == .success ? p.success : p.textSecondary
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            switch tone {
            case .danger:
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(color).accessibilityHidden(true)
            case .success:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(color).accessibilityHidden(true)
            case .plain:
                EmptyView()
            }
            Text(text)
                .foregroundStyle(color)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(theme.type.caption)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tone == .danger ? "Problem: " + text : tone == .success ? "Done: " + text : text)
    }
}

/// A file to hand to the share sheet.
struct SharedFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

extension View {
    /// Present `ShareSheet` (from DiagnosticsView) for a file.
    func shareFile(_ file: Binding<SharedFile?>) -> some View {
        sheet(item: file) { item in ShareSheet(items: [item.url]) }
    }
}

/// Temperature text in the owner's unit.
enum M8Format {
    static func temp(_ f: Double, _ unit: TempUnit) -> String {
        unit == .celsius ? "\(Int(Temperature.fToC(f).rounded())) °C" : "\(Int(f.rounded())) °F"
    }

    static func duration(_ s: Double) -> String {
        let t = Int(s.rounded())
        if t >= 3600 { return "\(t / 3600) h \((t % 3600) / 60) min" }
        if t >= 60 { return "\(t / 60) min \(t % 60) s" }
        return "\(t) s"
    }

    static func date(_ d: Date) -> String { d.formatted(date: .abbreviated, time: .shortened) }
}
