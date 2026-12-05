import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import UniformTypeIdentifiers
import TerpyKit

/// Offline ramp sharing (v2 R6-B): Share (link text, file, QR) and Import (paste, file, `terpy://` link).
/// Sharing and importing only move a curve between libraries. An import is previewed and saved to My ramps
/// only on an explicit tap; it never binds a slot, arms a ramp, writes to the device or starts heat.

// MARK: - Share file

/// A shared ramp as a small text file (the same `terpy://ramp?d=…` link).
struct RampShareFile: Transferable {
    let text: String
    let fileName: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .plainText) { Data($0.text.utf8) }
            .suggestedFileName { "\($0.fileName).terpyramp.txt" }
    }
}

// MARK: - QR

enum RampQR {
    /// A QR code for `text` (CIQRCodeGenerator, error correction M), scaled to whole pixels so modules
    /// stay crisp. nil if the text can't be encoded.
    static func image(for text: String, scale: CGFloat = 8) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let out = filter.outputImage else { return nil }
        let scaled = out.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cg = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - Share sheet

struct RampShareSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    let name: String
    let curve: RampCurve

    var body: some View {
        let limits = ProfilesHub.store(for: model).limits
        let link = try? RampShare.link(name: name, curve: curve, limits: limits)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: theme.space.blockGap) {
                    Text(name).font(theme.type.headline).foregroundStyle(theme.palette.textPrimary)
                    TCard {
                        RampCurveChart(curve: curve, baseF: nil, celsius: model.units == .celsius, markerS: nil)
                        Text(ProfileFormat.rampSummary(curve, celsius: model.units == .celsius))
                            .font(theme.type.caption).foregroundStyle(theme.palette.textSecondary)
                    }
                    if let link {
                        TCard {
                            Text("Anyone with Terpy can open this link or scan the code to preview the ramp. Nothing runs until they save it and arm it themselves.")
                                .font(theme.type.caption).foregroundStyle(theme.palette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            qr(link)
                            ShareLink(item: link, subject: Text(name), message: Text("Terpy ramp: \(name)")) {
                                Label("Share link", systemImage: "link")
                                    .font(theme.type.callout.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .accessibilityIdentifier("ramp.share.link")
                            ShareLink(item: RampShareFile(text: link, fileName: name), preview: SharePreview(name)) {
                                Label("Share as file", systemImage: "doc")
                                    .font(theme.type.callout.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .accessibilityIdentifier("ramp.share.file")
                        }
                    } else {
                        TNote("This ramp can't be shared as it is. Open it in the editor and check its points.", tone: .warning)
                    }
                }
                .padding(.horizontal, theme.space.margin)
                .padding(.vertical, Space.l)
            }
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("Share ramp")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    @ViewBuilder private func qr(_ link: String) -> some View {
        if let img = RampQR.image(for: link) {
            // Always dark-on-light so any camera reads it, whatever the theme.
            Image(uiImage: img)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
                .padding(Space.m)
                .background(Color.white)
                .accessibilityLabel("QR code for the ramp \(name)")
        }
    }
}

// MARK: - Import sheet

struct RampImportSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @State private var text: String
    @State private var pickingFile = false
    @State private var problem: String?
    @State private var saved: String?
    var onSaved: (String) -> Void

    init(initialText: String = "", onSaved: @escaping (String) -> Void) {
        _text = State(initialValue: initialText)
        self.onSaved = onSaved
    }

    private var store: ProfileStore { ProfilesHub.store(for: model) }

    /// Re-decoded on every change; nil while empty or invalid. Nothing is kept from a failed decode.
    private var result: Result<RampShare.Decoded, RampShare.ShareError>? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        do { return .success(try RampShare.decode(text: t, limits: store.limits)) }
        catch let e as RampShare.ShareError { return .failure(e) }
        catch { return .failure(.invalidCurve) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: theme.space.blockGap) {
                    TCard {
                        Text("Paste a terpy://ramp link, or choose a ramp file. You'll see the curve before anything is saved.")
                            .font(theme.type.caption).foregroundStyle(theme.palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        TextField("terpy://ramp?d=…", text: $text, axis: .vertical)
                            .font(theme.type.body)
                            .lineLimit(1...4)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("ramp.import.field")
                        HStack(spacing: Space.s) {
                            TButton("Paste", systemImage: "doc.on.clipboard", fullWidth: true) {
                                if let s = UIPasteboard.general.string { text = String(s.prefix(RampShare.maxFileBytes)) }
                            }
                            TButton("Choose file", systemImage: "folder", fullWidth: true) { pickingFile = true }
                        }
                    }
                    if let problem { TNote(problem, tone: .error) }
                    preview
                }
                .padding(.horizontal, theme.space.margin)
                .padding(.vertical, Space.l)
            }
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("Import ramp")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.plainText, .text, .data]) { r in
                load(r)
            }
        }
    }

    @ViewBuilder private var preview: some View {
        switch result {
        case .none:
            EmptyView()
        case .failure(let e):
            TNote(e.message, tone: .error)
        case .success(let d):
            let celsius = model.units == .celsius
            TCard {
                Text(d.name).font(theme.type.headline).foregroundStyle(theme.palette.textPrimary)
                RampCurveChart(curve: d.curve, baseF: nil, celsius: celsius, markerS: nil)
                Text(ProfileFormat.rampSummary(d.curve, celsius: celsius) + " · \(Int(d.curve.durationS)) s")
                    .font(theme.type.caption).foregroundStyle(theme.palette.textSecondary)
                if d.wasClamped {
                    TNote("Some values were outside what your device allows and were adjusted. What you see is what would run.", tone: .warning)
                }
                Text("Saving adds it to My ramps. It won't be armed, bound to a slot or sent to your device, and it never starts heat.")
                    .font(theme.type.caption).foregroundStyle(theme.palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                TButton("Save to My ramps", systemImage: "square.and.arrow.down", kind: .primary, fullWidth: true) { save(d) }
                    .accessibilityIdentifier("ramp.import.save")
            }
        }
    }

    private func load(_ r: Result<URL, Error>) {
        problem = nil
        guard case .success(let url) = r else { problem = "Couldn't open that file."; return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // Cap the read: a ramp file is a few hundred bytes.
        guard let handle = try? FileHandle(forReadingFrom: url) else { problem = "Couldn't open that file."; return }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: RampShare.maxFileBytes + 1)) ?? Data()
        guard data.count <= RampShare.maxFileBytes else { problem = RampShare.ShareError.tooLarge.message; return }
        guard let s = String(data: data, encoding: .utf8) else { problem = RampShare.ShareError.notARampLink.message; return }
        text = s
    }

    /// Saves as a new library profile that holds the ramp. Never binds, arms or writes anything.
    private func save(_ d: RampShare.Decoded) {
        var p = store.newProfile()
        p.name = d.name
        let limits = store.limits
        p.tempF = Swift.min(Swift.max(d.curve.sortedKeyframes.first?.tempF ?? limits.minTempF, limits.minTempF), limits.rampCeilingF)
        p.timeS = Swift.min(Swift.max(d.curve.durationS, limits.minTimeS), limits.maxTimeS)
        p.ramp = d.curve
        let v = store.save(p)
        guard v.isValid, let s = store.profile(id: p.id), s.ramp != nil else {
            problem = "Couldn't save that ramp, so nothing was imported."
            FeedbackCenter.send(.error)
            return
        }
        FeedbackCenter.send(.confirmed)
        onSaved(s.name)
        dismiss()
    }
}
