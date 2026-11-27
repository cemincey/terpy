import SwiftUI

/// L-shaped ticks just outside the four corners of a plate (DESIGN.md §7.2). Drawn as an overlay, so it
/// may extend past the plate's bounds by `offset`; the screen margin leaves room for it.
struct RegistrationMarks: Shape {
    var length: CGFloat
    var offset: CGFloat

    func path(in r: CGRect) -> Path {
        var p = Path()
        let x0: CGFloat = r.minX - offset, x1: CGFloat = r.maxX + offset
        let y0: CGFloat = r.minY - offset, y1: CGFloat = r.maxY + offset
        let l: CGFloat = length
        p.move(to: CGPoint(x: x0 + l, y: y0)); p.addLine(to: CGPoint(x: x0, y: y0)); p.addLine(to: CGPoint(x: x0, y: y0 + l))
        p.move(to: CGPoint(x: x1 - l, y: y0)); p.addLine(to: CGPoint(x: x1, y: y0)); p.addLine(to: CGPoint(x: x1, y: y0 + l))
        p.move(to: CGPoint(x: x0 + l, y: y1)); p.addLine(to: CGPoint(x: x0, y: y1)); p.addLine(to: CGPoint(x: x0, y: y1 - l))
        p.move(to: CGPoint(x: x1 - l, y: y1)); p.addLine(to: CGPoint(x: x1, y: y1)); p.addLine(to: CGPoint(x: x1, y: y1 - l))
        return p
    }
}
