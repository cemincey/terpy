// ColorTools.swift — HSV conversion for the colour control and the favourites/recents shelf.
import Foundation

/// Hue 0…360 (exclusive of 360), saturation and value 0…1.
public struct LightHSV: Equatable, Sendable {
    public var h: Double
    public var s: Double
    public var v: Double
    public init(h: Double, s: Double, v: Double) {
        self.h = h.isFinite ? (h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) : 0
        self.s = LightingMath.clamp(s.isFinite ? s : 0, 0, 1)
        self.v = LightingMath.clamp(v.isFinite ? v : 0, 0, 1)
    }
}

extension LightColor {
    public var hsv: LightHSV {
        let r = Double(self.r) / 255, g = Double(self.g) / 255, b = Double(self.b) / 255
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = 60 * ((b - r) / d + 2) }
            else { h = 60 * ((r - g) / d + 4) }
        }
        return LightHSV(h: h, s: mx == 0 ? 0 : d / mx, v: mx)
    }

    public init(hsv: LightHSV) {
        let c = hsv.v * hsv.s
        let hp = hsv.h / 60
        let x = c * (1 - abs(hp.truncatingRemainder(dividingBy: 2) - 1))
        let (r1, g1, b1): (Double, Double, Double)
        switch Int(hp.rounded(.down)) {
        case 0: (r1, g1, b1) = (c, x, 0)
        case 1: (r1, g1, b1) = (x, c, 0)
        case 2: (r1, g1, b1) = (0, c, x)
        case 3: (r1, g1, b1) = (0, x, c)
        case 4: (r1, g1, b1) = (x, 0, c)
        default: (r1, g1, b1) = (c, 0, x)
        }
        let m = hsv.v - c
        self.init(clamping: (r1 + m) * 255, (g1 + m) * 255, (b1 + m) * 255)
    }
}

/// Favourites (pinned) and recents, newest first, at most 12 in all. Persisted by the app as JSON.
public struct ColorShelf: Codable, Equatable, Sendable {
    public static let capacity = 12

    public struct Item: Codable, Equatable, Sendable, Hashable {
        public var color: LightColor
        public var pinned: Bool
        public init(color: LightColor, pinned: Bool = false) { self.color = color; self.pinned = pinned }
    }

    public private(set) var items: [Item]

    public init(items: [Item] = []) { self.items = Array(Self.normalised(items).prefix(Self.capacity)) }

    /// Pinned first (keeping order), then recents.
    private static func normalised(_ list: [Item]) -> [Item] {
        var seen = Set<LightColor>()
        let unique = list.filter { seen.insert($0.color).inserted }
        return unique.filter(\.pinned) + unique.filter { !$0.pinned }
    }

    /// A colour just sent: moves to the front of the recents (keeping a pin). Evicts the oldest
    /// unpinned colour when full; if every slot is pinned the new colour is not added.
    public mutating func use(_ color: LightColor) {
        let pinned = items.first { $0.color == color }?.pinned ?? false
        var list = items.filter { $0.color != color }
        let new = Item(color: color, pinned: pinned)
        if pinned { list.insert(new, at: 0) } else {
            let firstUnpinned = list.firstIndex { !$0.pinned } ?? list.count
            list.insert(new, at: firstUnpinned)
        }
        while list.count > Self.capacity {
            guard let i = list.lastIndex(where: { !$0.pinned }) else { list.removeLast(); break }
            list.remove(at: i)
        }
        items = Self.normalised(list)
    }

    /// Pins or unpins. Pinning a colour not on the shelf adds it (if there is room for it).
    public mutating func setPinned(_ color: LightColor, _ pinned: Bool) {
        if let i = items.firstIndex(where: { $0.color == color }) { items[i].pinned = pinned }
        else { items.append(Item(color: color, pinned: pinned)) }
        items = Array(Self.normalised(items).prefix(Self.capacity))
    }

    public mutating func remove(_ color: LightColor) { items.removeAll { $0.color == color } }

    public func isPinned(_ color: LightColor) -> Bool { items.first { $0.color == color }?.pinned ?? false }

    /// Stored form: a JSON array of "#rrggbb" / "*#rrggbb" (a leading * = pinned). Unknown entries are dropped.
    public var encodedStrings: [String] { items.map { ($0.pinned ? "*" : "") + $0.color.hex } }
    public init(encodedStrings: [String]) {
        self.init(items: encodedStrings.compactMap { s in
            let pinned = s.hasPrefix("*")
            guard let c = LightColor(hex: pinned ? String(s.dropFirst()) : s) else { return nil }
            return Item(color: c, pinned: pinned)
        })
    }
}
