import SwiftUI
import TerpyKit

/// Settings → 1v1 → Roster (§7.8.6): rename bots and the "parody aliases" switch.
/// Reachable from the 1v1 lobby now; M8 links it from Settings with
/// `FaceoffRosterSettingsView(store: FaceoffHub.store(for: model))`.
struct FaceoffRosterSettingsView: View {
    @Environment(\.theme) private var theme
    var store: FaceoffStore
    @State private var editing: BotPersona?
    @State private var draft = ""
    @AppStorage(BotPhotos.enabledKey) private var photosOn = true

    var body: some View {
        let p = theme.palette
        TScreen(id: "settings.faceoff.roster", title: "Roster", subtitle: "Names the bots go by", showsNavBar: true, mode: .laboratory) {
            TCard {
                TToggle("Bot photos", isOn: $photosOn, accessibilityID: "faceoff.botPhotos")
                Text("Shows each bot's credited photo instead of its monogram. Credits: Settings → About.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                TToggle("Parody aliases", isOn: Binding(
                    get: { store.prefs.parodyAliases },
                    set: { on in
                        store.prefs.parodyAliases = on
                        if on { photosOn = false }   // sharing mode: no real names or photos
                    }),
                        accessibilityID: "faceoff.parodyAliases")
                Text("Shows made-up alias names and turns bot photos off (handy if you ever share the app). Your renames still win.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }

            TSectionLabel(text: "Rename")
            VStack(spacing: Space.m) {
                ForEach(store.roster.personas) { bot in
                    Button {
                        draft = store.prefs.renames[bot.id] ?? ""
                        editing = bot
                    } label: {
                        HStack(spacing: Space.m) {
                            PersonaEmblem(persona: bot, size: 36)
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text(store.name(bot))
                                    .font(theme.type.body.weight(.semibold))
                                    .foregroundStyle(p.textPrimary)
                                Text(store.prefs.renames[bot.id] != nil ? "Renamed · \(bot.title)" : bot.title)
                                    .font(theme.type.caption)
                                    .foregroundStyle(p.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "pencil")
                                .foregroundStyle(p.textSecondary)
                        }
                        .padding(.horizontal, Space.m)
                        .frame(minHeight: 54)
                        .contentShape(Rectangle())
                        .themedSurface(.control)
                    }
                    .buttonStyle(TTapStyle())
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Rename")
                }
            }

            Text(store.disclaimer)
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
        }
        .tSheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }),
                title: "Rename") {
            if let bot = editing {
                Text("Default: \(store.prefs.parodyAliases ? bot.parodyAlias : bot.displayName)")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                TextField("Display name", text: $draft)
                    .font(theme.type.body)
                    .foregroundStyle(p.textPrimary)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .padding(.horizontal, Space.m)
                    .frame(minHeight: 48)
                    .themedSurface(.control)
                    .onSubmit { save(bot) }
                HStack {
                    TButton("Save", systemImage: "checkmark", kind: .primary) { save(bot) }
                    TButton("Reset", systemImage: "arrow.counterclockwise") {
                        store.rename(bot.id, to: "")
                        editing = nil
                    }
                }
            }
        }
    }

    private func save(_ bot: BotPersona) {
        store.rename(bot.id, to: draft)
        editing = nil
    }
}
