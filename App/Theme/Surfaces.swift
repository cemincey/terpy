import SwiftUI

/// What a surface is used for; picks the corner radius.
enum SurfaceRole: Sendable { case card, control, capsule, circle }

enum SurfaceState: Sendable { case raised, pressed, selected }

extension Theme {
    func surfaceShape(_ role: SurfaceRole) -> AnyShape {
        switch role {
        case .card: AnyShape(RoundedRectangle(cornerRadius: shape.cardRadius, style: .continuous))
        case .control: AnyShape(RoundedRectangle(cornerRadius: shape.controlRadius, style: .continuous))
        case .capsule: AnyShape(Capsule(style: .continuous))
        case .circle: AnyShape(Circle())
        }
    }
}

/// The one place surfaces are drawn: Liquid Glass / material (Glassware), extruded or inset
/// clay (Soft Clay), or a sticker with a hard offset shadow (Tagged).
struct ThemedSurface: ViewModifier {
    @Environment(\.theme) private var theme
    var role: SurfaceRole
    var state: SurfaceState = .raised
    /// Tagged only: color of the hard offset shadow. Defaults to the theme accent.
    var stickerShadow: Color?
    /// Fill override (e.g. accent-filled primary buttons).
    var fill: Color?

    func body(content: Content) -> some View {
        let shape = theme.surfaceShape(role)
        switch theme.surface {
        case .glass: glass(content, shape)
        case .clay: clay(content, shape)
        case .sticker: sticker(content, shape)
        }
    }

    // MARK: Glassware
    @ViewBuilder
    private func glass(_ content: Content, _ shape: AnyShape) -> some View {
        let p = theme.palette
        if let fill {
            content
                .background(shape.fill(fill))
                .overlay(shape.stroke(Color.white.opacity(0.28), lineWidth: theme.shape.hairline))
        } else if theme.reduceTransparency {
            content
                .background(shape.fill(p.surface))
                .overlay(shape.stroke(p.stroke, lineWidth: theme.shape.hairline))
        } else if #available(iOS 26.0, *) {
            content
                .glassEffect(state == .raised ? Glass.regular : Glass.regular.tint(p.accent.opacity(0.22)), in: shape)
                .overlay(selectedRing(shape))
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.18), lineWidth: theme.shape.hairline))
                .overlay(
                    shape.stroke(
                        LinearGradient(colors: [Color.white.opacity(0.35), .clear],
                                       startPoint: .top, endPoint: .center),
                        lineWidth: 1
                    )
                )
                .overlay(selectedRing(shape))
        }
    }

    // MARK: Soft Clay
    @ViewBuilder
    private func clay(_ content: Content, _ shape: AnyShape) -> some View {
        let p = theme.palette
        let o = role == .card ? theme.shape.clayOffset : theme.shape.clayOffset * 0.6
        let b = role == .card ? theme.shape.clayBlur : theme.shape.clayBlur * 0.6
        let base = fill ?? p.surface
        if state == .raised {
            content
                .background(
                    shape.fill(base)
                        .shadow(color: p.shadowHighlight, radius: b / 2, x: -o, y: -o)
                        .shadow(color: p.shadowDepth, radius: b / 2, x: o, y: o)
                )
                .overlay(shape.stroke(p.stroke, lineWidth: theme.increaseContrast ? 1 : 0))
        } else {
            content
                .background(
                    shape.fill(base)
                        .overlay(
                            shape.stroke(p.shadowDepth, lineWidth: 6)
                                .blur(radius: 5).offset(x: 3, y: 3).mask { shape }
                        )
                        .overlay(
                            shape.stroke(p.shadowHighlight, lineWidth: 6)
                                .blur(radius: 5).offset(x: -3, y: -3).mask { shape }
                        )
                )
                .overlay(
                    shape.stroke(
                        state == .selected ? p.accent : p.stroke,
                        lineWidth: state == .selected ? 2 : (theme.increaseContrast ? 1 : 0)
                    )
                )
        }
    }

    // MARK: Tagged
    @ViewBuilder
    private func sticker(_ content: Content, _ shape: AnyShape) -> some View {
        let p = theme.palette
        let pressed = state == .pressed
        let offset = pressed ? theme.shape.hardOffset / 3 : theme.shape.hardOffset
        content
            .background(shape.fill(fill ?? (state == .selected ? p.surfaceRaised : p.surface)))
            .overlay(shape.stroke(p.stroke, lineWidth: theme.shape.outline))
            .background(
                shape.fill(stickerShadow ?? p.accent).offset(x: offset, y: offset)
            )
            .offset(x: pressed ? theme.shape.hardOffset * 2 / 3 : 0, y: pressed ? theme.shape.hardOffset * 2 / 3 : 0)
    }

    @ViewBuilder
    private func selectedRing(_ shape: AnyShape) -> some View {
        if state == .selected {
            shape.stroke(theme.palette.accentText, lineWidth: 2)
        }
    }
}

extension View {
    func themedSurface(_ role: SurfaceRole, state: SurfaceState = .raised,
                       stickerShadow: Color? = nil, fill: Color? = nil) -> some View {
        modifier(ThemedSurface(role: role, state: state, stickerShadow: stickerShadow, fill: fill))
    }
}
