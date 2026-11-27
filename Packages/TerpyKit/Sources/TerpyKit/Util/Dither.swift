import Foundation

// Pure logic behind the Alchemy theme engine (v2 R3, TERPY_V2_PROMPT.md §4.1; DESIGN.md §5, §9).
// No drawing here: the app's SwiftUI layer asks these types "is this cell ink?", "which frame is
// this?" and "how many cells are filled?", so the rules are testable on Windows.

/// Ordered-dither threshold matrices. Ordered (Bayer) dither is used for anything that animates or
/// tiles, because error diffusion shimmers frame to frame (DESIGN.md §5.2).
public enum Bayer: Sendable {
    public enum Size: Int, Sendable { case four = 4, eight = 8 }

    /// 4 × 4 matrix, values 0…15.
    public static let m4: [[Int]] = [
        [0, 8, 2, 10],
        [12, 4, 14, 6],
        [3, 11, 1, 9],
        [15, 7, 13, 5],
    ]

    /// 8 × 8 matrix, values 0…63, built from the 4 × 4 by the standard doubling rule.
    public static let m8: [[Int]] = double(m4)

    private static func double(_ m: [[Int]]) -> [[Int]] {
        let n = m.count
        var out = [[Int]](repeating: [Int](repeating: 0, count: n * 2), count: n * 2)
        for y in 0..<n {
            for x in 0..<n {
                let v = 4 * m[y][x]
                out[y][x] = v
                out[y][x + n] = v + 2
                out[y + n][x] = v + 3
                out[y + n][x + n] = v + 1
            }
        }
        return out
    }

    /// Threshold for a cell, in (0, 1). Coordinates wrap (negative values too).
    public static func threshold(x: Int, y: Int, size: Size = .eight) -> Double {
        let n = size.rawValue
        let xi = ((x % n) + n) % n, yi = ((y % n) + n) % n
        let v = size == .four ? m4[yi][xi] : m8[yi][xi]
        return (Double(v) + 0.5) / Double(n * n)
    }

    /// True when the cell is drawn in ink at this density (0 = none, 1 = all).
    public static func isInk(x: Int, y: Int, density: Double, size: Size = .eight) -> Bool {
        let d = density.isFinite ? Swift.min(Swift.max(density, 0), 1) : 0
        return threshold(x: x, y: y, size: size) < d
    }

    /// Ink cells in one tile at a density (used by tests and by the loader's cache).
    public static func inkCount(density: Double, size: Size = .eight) -> Int {
        let n = size.rawValue
        var count = 0
        for y in 0..<n { for x in 0..<n where isInk(x: x, y: y, density: density, size: size) { count += 1 } }
        return count
    }
}

/// A stepped (quantized) timeline: motion that moves in visible frames instead of gliding (DESIGN.md §9).
public struct SteppedMotion: Sendable, Equatable, Hashable {
    public var frames: Int
    public var duration: Double

    public init(frames: Int, duration: Double) {
        self.frames = Swift.max(frames, 1)
        self.duration = Swift.max(duration, 0)
    }

    /// Instant (Laboratory default for most state changes).
    public static let instant = SteppedMotion(frames: 1, duration: 0)
    /// 120 ms in 3 steps: press, toggle.
    public static let fast = SteppedMotion(frames: 3, duration: 0.12)
    /// 240 ms in 4 steps: panels, tabs, toasts.
    public static let medium = SteppedMotion(frames: 4, duration: 0.24)
    /// 480 ms in 6 steps: modals, route changes.
    public static let slow = SteppedMotion(frames: 6, duration: 0.48)
    /// 960 ms in 12 steps (about 12 fps): Ritual reveals.
    public static let ritual = SteppedMotion(frames: 12, duration: 0.96)

    /// Progress 0…1 at `time` seconds after the start, snapped down to the current frame. A zero
    /// duration is already finished. Never exceeds 1.
    public func progress(at time: Double) -> Double {
        guard duration > 0 else { return 1 }
        guard time.isFinite else { return 1 }
        let t = Swift.min(Swift.max(time / duration, 0), 1)
        if t >= 1 { return 1 }
        return (t * Double(frames)).rounded(.down) / Double(frames)
    }

    /// Snaps a 0…1 value onto this motion's frames.
    public func quantize(_ fraction: Double) -> Double {
        guard fraction.isFinite else { return 0 }
        let t = Swift.min(Swift.max(fraction, 0), 1)
        if t >= 1 { return 1 }
        return (t * Double(frames)).rounded(.down) / Double(frames)
    }

    /// Same motion with every duration forced to zero (Reduce Motion: everything is instant).
    public var reduced: SteppedMotion { .instant }
}

/// The dither-breath loader (DESIGN.md §9): the fill steps 6 → 25 → 50 → 75 → 50 → 25 % and back
/// over 1.6 s. Nothing rotates.
public enum DitherBreath: Sendable {
    public static let levels: [Double] = [0.06, 0.25, 0.50, 0.75, 0.50, 0.25]
    public static let period: Double = 1.6
    /// Reduce Motion: the loader holds at 25 % beside the word "Working…".
    public static let held: Double = 0.25

    public static func level(at time: Double, reduceMotion: Bool = false) -> Double {
        if reduceMotion { return held }
        guard time.isFinite else { return held }
        let phase = time.truncatingRemainder(dividingBy: period)
        let wrapped = phase < 0 ? phase + period : phase
        let i = Int((wrapped / period * Double(levels.count)).rounded(.down))
        return levels[Swift.min(Swift.max(i, 0), levels.count - 1)]
    }
}

/// Segmented progress: `[■■■■□□□□]` cells, never a smooth bar (DESIGN.md §7.4).
public enum SegmentedFill: Sendable {
    /// Filled cells for a 0…1 fraction. Any progress above zero shows at least one cell, and only a
    /// full fraction fills every cell, so "almost done" never reads as done.
    public static func filledCells(fraction: Double, cells: Int) -> Int {
        let n = Swift.max(cells, 1)
        guard fraction.isFinite, fraction > 0 else { return 0 }
        if fraction >= 1 { return n }
        let f = Int((fraction * Double(n)).rounded(.down))
        return Swift.min(Swift.max(f, 1), n - 1)
    }

    /// Cell count that keeps cells about `cellWidth` wide in `width` points, with a floor of 4.
    public static func cellCount(width: Double, cellWidth: Double = 10, gap: Double = 2) -> Int {
        guard width.isFinite, cellWidth > 0 else { return 4 }
        let n = Int(((width + gap) / (cellWidth + gap)).rounded(.down))
        return Swift.max(n, 4)
    }

    /// A text bar for VoiceOver-free debug output and tests: "[■■□□]".
    public static func text(fraction: Double, cells: Int) -> String {
        let n = Swift.max(cells, 1)
        let k = filledCells(fraction: fraction, cells: n)
        return "[" + String(repeating: "■", count: k) + String(repeating: "□", count: n - k) + "]"
    }
}

/// Dither-dissolve reveal: pixels appear in Bayer-threshold order as progress runs 0 → 1; exits run
/// the same mask in reverse (DESIGN.md §9).
public enum DitherDissolve: Sendable {
    /// Whether the cell at (x, y) is revealed at `progress`. Monotone: once revealed it stays so.
    public static func isRevealed(x: Int, y: Int, progress: Double) -> Bool {
        if !(progress > 0) { return false }
        if progress >= 1 { return true }
        return Bayer.threshold(x: x, y: y, size: .eight) < progress
    }
}
