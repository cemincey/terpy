import SwiftUI
import TerpyKit

/// Sticker book (§5.3): five groups of vector emblems in the active theme's style. Hidden stickers stay
/// silhouettes until earned; every other sticker shows how to earn it. Tap one for the detail sheet.
struct StickerBookView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var selected: StickerInfo?

    var body: some View {
        let store = ProgressionHub.store(for: model)
        let earned: Set<String> = store.earnedStickerIDs
        TScreen(id: "progression.stickers", title: "Sticker book",
                subtitle: "\(earned.count) of \(StickerBook.all.count) earned" + (store.isDemo ? " · Demo" : ""),
                showsNavBar: true, mode: .laboratory) {
            if store.isDemo {
                TBadge("Demo: these stickers are separate from your real ones", systemImage: "play.circle.fill", tone: .accent)
            }
            ForEach(StickerGroup.allCases, id: \.self) { group in
                StickerGroupSection(group: group, earned: earned, columns: columns) { selected = $0 }
            }
        }
        .tSheet(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
                title: "Sticker") {
            if let info = selected {
                StickerDetail(info: info, earned: earned.contains(info.id),
                              earnedDay: store.stickerEarnedDay(info.id),
                              cosmeticNames: store.catalog.items(forSticker: info.id).map(\.name))
            }
        }
    }

    private var columns: [GridItem] {
        let minimum: CGFloat = dynamicType.isAccessibilitySize ? 150 : 96
        return [GridItem(.adaptive(minimum: minimum), spacing: Space.m)]
    }
}

struct StickerGroupSection: View {
    @Environment(\.theme) private var theme
    var group: StickerGroup
    var earned: Set<String>
    var columns: [GridItem]
    var onSelect: (StickerInfo) -> Void

    private var infos: [StickerInfo] { StickerBook.all.map(\.info).filter { $0.group == group } }
    private var earnedCount: Int { infos.filter { earned.contains($0.id) }.count }

    var body: some View {
        let p = theme.palette
        VStack(alignment: .leading, spacing: Space.m) {
            TSectionLabel(text: "\(ProgressionCopy.groupTitle(group)) · \(earnedCount) of \(infos.count)")
            Text(ProgressionCopy.groupBlurb(group))
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
                .padding(.horizontal, Space.xs)
            LazyVGrid(columns: columns, spacing: Space.m) {
                ForEach(infos) { info in
                    StickerCell(info: info, earned: earned.contains(info.id)) { onSelect(info) }
                }
            }
        }
    }
}

struct StickerCell: View {
    @Environment(\.theme) private var theme
    var info: StickerInfo
    var earned: Bool
    var action: () -> Void

    private var state: StickerEmblemState {
        if earned { return .earned }
        return info.hidden ? .silhouette : .locked
    }

    private var shownName: String { (info.hidden && !earned) ? "Hidden" : info.name }

    private var stateText: String {
        if earned { return "Earned" }
        return info.hidden ? "Hidden" : "Not yet"
    }

    private var spoken: String {
        if earned { return "\(info.name), \(ProgressionCopy.groupTitle(info.group)) sticker, earned." }
        if info.hidden { return "Hidden \(ProgressionCopy.groupTitle(info.group)) sticker, not earned yet." }
        return "\(info.name), \(ProgressionCopy.groupTitle(info.group)) sticker, not earned yet. \(info.howTo)"
    }

    var body: some View {
        let p = theme.palette
        Button(action: action) {
            VStack(spacing: Space.xs) {
                StickerEmblem(id: info.id, group: info.group, state: state, size: 64)
                Text(shownName)
                    .font(theme.type.caption.weight(.semibold))
                    .foregroundStyle(p.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Label(stateText, systemImage: earned ? "checkmark.circle.fill" : (info.hidden ? "questionmark.circle" : "lock.fill"))
                    .font(theme.type.caption)
                    .foregroundStyle(earned ? p.success : p.textSecondary)
                    .labelStyle(.titleAndIcon)
            }
            .padding(Space.m)
            .frame(maxWidth: .infinity, minHeight: 44)
            .themedSurface(.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(TTapStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityHint("Opens details")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("sticker.\(info.id)")
    }
}

/// The detail sheet. How-to is shown for every sticker that isn't hidden; a hidden one keeps its secret
/// until it is earned.
struct StickerDetail: View {
    @Environment(\.theme) private var theme
    var info: StickerInfo
    var earned: Bool
    var earnedDay: String?
    var cosmeticNames: [String]

    private var emblemState: StickerEmblemState {
        if earned { return .earned }
        return info.hidden ? .silhouette : .locked
    }

    private var showsHowTo: Bool { earned || !info.hidden }

    var body: some View {
        let p = theme.palette
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(spacing: Space.l) {
                    StickerEmblem(id: info.id, group: info.group, state: emblemState, size: 104)
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text(showsHowTo ? info.name : "Hidden sticker")
                            .font(theme.type.title)
                            .foregroundStyle(p.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        TBadge(ProgressionCopy.groupTitle(info.group), systemImage: "rosette")
                    }
                }
                stateLine
                if showsHowTo {
                    detailBlock(title: "How to earn it", text: info.howTo)
                } else {
                    detailBlock(title: "A surprise", text: "This one stays a silhouette until you earn it. No hints.")
                }
                if earned, !cosmeticNames.isEmpty {
                    detailBlock(title: "Came with", text: cosmeticNames.joined(separator: ", "))
                }
            }
        }
        .accessibilityIdentifier("sticker.detail.\(info.id)")
    }

    private var stateLine: some View {
        let p = theme.palette
        let text: String = earned
            ? "Earned" + (earnedDay.map { " on \(ProgressionCopy.dayLabel($0))" } ?? "")
            : "Not earned yet"
        return Label(text, systemImage: earned ? "checkmark.circle.fill" : "lock.fill")
            .font(theme.type.callout.weight(.semibold))
            .foregroundStyle(earned ? p.success : p.textSecondary)
    }

    private func detailBlock(title: String, text: String) -> some View {
        let p = theme.palette
        return VStack(alignment: .leading, spacing: Space.xs) {
            Text(title)
                .font(theme.type.caption.weight(.semibold))
                .foregroundStyle(p.textSecondary)
            Text(text)
                .font(theme.type.body)
                .foregroundStyle(p.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
