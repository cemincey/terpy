import SwiftUI
import UIKit

/// Bundled, freely licensed portraits of the faceoff bots (owner decision 2026-11-12, amending
/// §7.8.6): one Wikimedia Commons photo per person, cropped to a square around the face (up to 512×512), credited in
/// Settings → About → Bot photo credits. Files live in `App/Resources/Faceoff/Photos/`
/// (`bot-<id>.jpg` + `BotPhotoCredits.json`). Turned off in Settings → 1v1 → Roster, and
/// automatically when "parody aliases" is switched on (for sharing the app).
enum BotPhotos {
    /// UserDefaults key for the on/off switch (default on).
    static let enabledKey = "terpy.faceoff.botPhotos"

    /// Persona IDs whose avatar is a pair of people, mapped to their two photo IDs.
    static let pairs: [String: (String, String)] = ["method-man-redman": ("method-man", "redman")]

    struct Credit: Decodable, Identifiable {
        var id: String { image }
        let image: String
        let author: String
        let license: String
        let licenseUrl: String
        let source: String?
        let commonsFile: String
    }

    /// Credits keyed by photo ID, sorted by ID for display.
    static let credits: [(id: String, credit: Credit)] = {
        guard let url = Bundle.main.url(forResource: "BotPhotoCredits", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let map = try? JSONDecoder().decode([String: Credit].self, from: data) else { return [] }
        return map.keys.sorted().compactMap { k in map[k].map { (k, $0) } }
    }()

    @MainActor private static var cache: [String: UIImage] = [:]

    /// The bundled portrait for a photo ID, or nil if none ships.
    @MainActor static func image(_ photoID: String) -> UIImage? {
        if let hit = cache[photoID] { return hit }
        guard let url = Bundle.main.url(forResource: "bot-\(photoID)", withExtension: "jpg"),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        cache[photoID] = img
        return img
    }

    /// The image(s) for a persona: one portrait, or two halves for a tag team.
    @MainActor static func portraits(for personaID: String) -> [UIImage] {
        if let pair = pairs[personaID] {
            return [image(pair.0), image(pair.1)].compactMap { $0 }
        }
        return image(personaID).map { [$0] } ?? []
    }
}

/// A persona's photo clipped to a circle; tag teams show two halves side by side.
struct BotPortrait: View {
    var images: [UIImage]
    var size: CGFloat

    var body: some View {
        HStack(spacing: images.count > 1 ? 1 : 0) {
            ForEach(images.indices, id: \.self) { i in
                Image(uiImage: images[i])
                    .resizable()
                    .scaledToFill()
                    .frame(width: size / CGFloat(images.count), height: size)
                    .clipped()
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

/// Settings → About → Bot photo credits (CC BY / CC BY-SA attribution).
struct BotPhotoCreditsView: View {
    @Environment(\.theme) private var theme

    var body: some View {
        let p = theme.palette
        TScreen(id: "about.botPhotos", title: "Bot photo credits",
                subtitle: "Wikimedia Commons, Creative Commons licenses", showsNavBar: true, mode: .ritual) {
            Text("Each faceoff bot photo is a freely licensed image from Wikimedia Commons, cropped around the face and resized by Terpy. The people pictured are not affiliated with and do not endorse Terpy; the bots are parody.")
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
            ForEach(BotPhotos.credits, id: \.id) { entry in
                TCard {
                    HStack(alignment: .top, spacing: Space.m) {
                        if theme.surface != .plate, let img = BotPhotos.image(entry.id) {
                            BotPortrait(images: [img], size: 44)
                        }
                        VStack(alignment: .leading, spacing: theme.space.captionGap) {
                            Text(entry.credit.commonsFile)
                                .font(theme.type.callout.weight(.semibold))
                                .foregroundStyle(p.textPrimary)
                            Text("By \(entry.credit.author) · \(entry.credit.license)")
                                .font(theme.type.caption)
                                .foregroundStyle(p.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                    // The links are real controls with 44 pt targets, outside the combined text above.
                    AdaptiveRow(spacing: Space.l) {
                        if let src = entry.credit.source, let url = URL(string: src) {
                            Link("Source", destination: url)
                                .font(theme.type.callout)
                                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        }
                        if let url = URL(string: entry.credit.licenseUrl) {
                            Link("License", destination: url)
                                .font(theme.type.callout)
                                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        }
                    }
                }
            }
        }
    }
}
