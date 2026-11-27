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
                        .font(.body.weight(theme.symbolWeight))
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
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(p.textSecondary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityID ?? "settings.link.\(title)")
    }
}

/// "Title …… value" row.
struct SettingsValueRow: View {
    @Environment(\.theme) private var theme
    var title: String
    var value: String

    init(_ title: String, _ value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(theme.type.body).foregroundStyle(theme.palette.textPrimary)
            Spacer(minLength: 12)
            Text(value)
                .font(theme.type.numeralsSmall)
                .foregroundStyle(theme.palette.textSecondary)
                .multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 40)
        .accessibilityElement(children: .combine)
    }
}

/// Small caption text in the theme's secondary color (or danger/success).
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
        Text(text)
            .font(theme.type.caption)
            .foregroundStyle(tone == .danger ? p.danger : tone == .success ? p.success : p.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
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
