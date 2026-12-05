import SwiftUI
import TerpyKit

/// Edits one library profile's ramp (v2 R2). Reached from the Ramp page (curve, My ramps) and from the
/// profile editor, so it works inside any stack. Saving writes the library only: nothing goes to the
/// device and no heat starts; the ramp runs on the next owner-started cycle on a slot bound to this profile.
struct RampEditorScreen: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let profileID: String

    @State private var curve = RampCurve.flat(500, durationS: 40)
    @State private var loaded = false
    @State private var note: RampNote?
    @State private var confirmRemove = false
    @State private var confirmDiscard = false

    private var store: ProfileStore { ProfilesHub.store(for: model) }
    private var profile: Profile? { store.profile(id: profileID) }
    private var dirty: Bool { loaded && (profile?.ramp ?? Self.starter(for: profile)) != curve }

    static func starter(for p: Profile?) -> RampCurve {
        let base = p?.tempF ?? 500
        let time = Swift.max(p?.timeS ?? 40, 15)
        return RampCurve(interpolation: .linear, keyframes: [RampKeyframe(0, base - 15), RampKeyframe(time, base + 15)])
    }

    var body: some View {
        let p = theme.palette
        TScreen(id: "rampEditor", title: "Edit ramp", subtitle: profile?.name, showsNavBar: true, mode: .laboratory) {
            if let profile {
                TCard {
                    RampCurveEditor(curve: $curve, durationS: profile.timeS, limits: store.limits)
                }
                Text("Saved to your library only. Terpy runs it on the next cycle you start on a slot that uses this profile; it never starts heat or writes the slot.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let note { RampNoteView(note: note) { self.note = nil } }
                TButton(dirty ? "Save ramp" : "Saved", systemImage: "checkmark", kind: .primary, fullWidth: true) { save(profile) }
                    .disabled(!dirty)
                if profile.ramp != nil {
                    TButton("Remove ramp from this profile", systemImage: "trash", fullWidth: true) { confirmRemove = true }
                }
            } else {
                TNote("This profile no longer exists.", tone: .warning)
                TButton("Back", fullWidth: true) { dismiss() }
            }
        }
        .onAppear {
            guard !loaded else { return }
            curve = profile?.ramp ?? Self.starter(for: profile)
            loaded = true
        }
        .confirmationDialog("Remove this ramp?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove ramp", role: .destructive) { remove() }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("The profile stays in your library without a ramp.")
        }
        .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
        .navigationBarBackButtonHidden(dirty)
        .toolbar {
            if dirty {
                ToolbarItem(placement: .topBarLeading) {
                    Button { confirmDiscard = true } label: { Label("Back", systemImage: "chevron.left") }
                        .accessibilityIdentifier("rampEditor.back")
                }
            }
        }
    }

    private func save(_ profile: Profile) {
        var p = profile
        p.ramp = curve
        let v = store.save(p)
        guard v.isValid, let saved = store.profile(id: profileID), let ramp = saved.ramp else {
            note = RampNote(place: .status, text: "That curve can't be saved. It needs at least two points inside your device limits.", tone: .error)
            FeedbackCenter.send(.error)
            return
        }
        ProfilesHub.ramps(for: model).clearArmedRecord(forProfile: profileID)
        curve = ramp
        let clamps = v.adjustments.count
        note = RampNote(place: .status,
                        text: clamps == 0 ? "Saved." : "Saved. \(clamps) value\(clamps == 1 ? " was" : "s were") adjusted to fit your device limits.",
                        tone: clamps == 0 ? .success : .warning)
        FeedbackCenter.send(.confirmed)
    }

    private func remove() {
        guard var p = profile, let before = p.ramp else { return }
        p.ramp = nil
        store.save(p)
        ProfilesHub.ramps(for: model).clearArmedRecord(forProfile: profileID)
        curve = Self.starter(for: p)
        note = RampNote(place: .status, text: "Removed the ramp. The profile is still in your library.", tone: .success) {
            if var q = store.profile(id: profileID) { q.ramp = before; store.save(q); curve = before }
        }
    }
}
