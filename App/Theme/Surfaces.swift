import SwiftUI

/// What a surface is used for; picks the corner radius.
enum SurfaceRole: Sendable { case card, control, capsule, circle }

enum SurfaceState: Sendable { case raised, pressed, selected }

extension Theme {
    func surfaceShape(_ role: SurfaceRole) -> AnyShape {
        // Plates have 0 radius everywhere (DESIGN.md §7.1); only the dial's own circle stays round.
        if surface == .plate { return role == .circle ? AnyShape(Circle()) : AnyShape(Rectangle()) }
        return switch role {
        case .card: AnyShape(RoundedRectangle(cornerRadius: shape.cardRadius, style: .continuous))
        case .control: AnyShape(RoundedRectangle(cornerRadius: shape.controlRadius, style: .continuous))
        case .capsule: AnyShape(Capsule(style: .continuous))
        case .circle: AnyShape(Circle())
        }
    }
}

/// The one place surfaces are drawn: Liquid Glass / material (Glassware), extruded or inset
/// clay (Soft Clay), a sticker with a hard offset shadow (Tagged), or a ruled plate (Alchemy).
struct ThemedSurface: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.screenMode) private var screenMode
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
        case .plate: plate(content, shape)
        case .ruled: ruled(content, shape)
        }
    }

    // MARK: Plate (Alchemy, v2 R3)
    /// Raised = hairline frame on the faint ink well (registration marks on cards, a second rule in
    /// Ritual). Pressed or selected = inversion: ink ground, and the content reads the inverted palette.
    /// No shadow, blur, material or gradient here.
    @ViewBuilder
    private func plate(_ content: Content, _ shape: AnyShape) -> some View {
        let p = theme.palette
        let style: PlateStyle = theme.plate ?? PlateStyle()
        let hair: CGFloat = theme.shape.hairline
        let square: Bool = role != .circle
        if state != .raised {
            content
                .environment(\.theme, theme.inverted)
                .background(shape.fill(fill ?? p.textPrimary))
                .overlay(shape.stroke(p.textPrimary, lineWidth: hair))
        } else {
            let doubled: Bool = style.doubleRuleInRitual && screenMode == .ritual && square
            let marked: Bool = role == .card && square
            content
                .background(shape.fill(fill ?? p.surface))
                .overlay(shape.stroke(p.stroke, lineWidth: hair))
                .overlay {
                    if doubled {
                        Rectangle()
                            .inset(by: hair + style.ruleGap)
                            .stroke(p.stroke, lineWidth: hair)
                            .allowsHitTesting(false)
                    }
                }
                .overlay {
                    if marked {
                        RegistrationMarks(length: style.markLength, offset: style.markOffset)
                            .stroke(p.textPrimary, lineWidth: hair)
                            .allowsHitTesting(false)
                    }
                }
        }
    }

    // MARK: Ruled (Vellum, R9)
    /// Paper: a small radius, one hairline edge, a rule across the foot of the card and a margin
    /// rule down its leading edge. No shadow, glass or gradient. Selected = a 2 pt accent edge.
    @ViewBuilder
    private func ruled(_ content: Content, _ shape: AnyShape) -> some View {
        let p = theme.palette
        let selected = state == .selected
        content
            .background(shape.fill(fill ?? p.surface))
            .overlay(shape.stroke(selected ? p.accent : p.stroke,
                                  lineWidth: selected ? 2 : theme.shape.hairline))
            .overlay(alignment: .bottom) {
                if role == .card {
                    Rectangle()
                        .fill(p.stroke)
                        .frame(height: theme.shape.hairline)
                        .padding(.horizontal, Space.m)
                        .padding(.bottom, Space.s)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topLeading) {
                if role == .card {
                    Rectangle()
                        .fill(p.accent.opacity(0.55))
                        .frame(width: theme.shape.hairline)
                        .padding(.vertical, Space.m)
                        .padding(.leading, Space.m)
                        .allowsHitTesting(false)
                }
            }
    }

    // MARK: Glass (Glassware, Sage, Grandaddy Purp)
    @ViewBuilder
    private func glass(_ content: Content, _ shape: AnyShape) -> some View {
        let p = theme.palette
        if let fill {
            content
                .background(shape.fill(fill))
                .overlay(shape.stroke(Color.white.opacity(0.28), lineWidth: theme.shape.hairline))
                .overlay(bevelOverlay(shape))
        } else if theme.reduceTransparency {
            content
                .background(shape.fill(p.surface))
                .overlay(shape.stroke(p.stroke, lineWidth: theme.shape.hairline))
                .overlay(bevelOverlay(shape))
        } else {
            // iOS 26 is the deployment target (D7, 2026-11-11): Liquid Glass is the only path.
            // Per-theme tint (Sage ~10 % moss + 1 pt rim, Purp ~14 % violet + bevel) comes from the
            // `glassTint` / `bevel` tokens; glow is applied by the controls via `.themeGlow`.
            content
                .glassEffect(glassStyle, in: shape)
                .overlay(rimOverlay(shape))
                .overlay(bevelOverlay(shape))
                .overlay(selectedRing(shape))
        }
    }

    private var glassStyle: Glass {
        if state == .raised {
            if let t = theme.glassTint { return Glass.regular.tint(t.color.opacity(t.opacity)) }
            return Glass.regular
        }
        return Glass.regular.tint(theme.palette.accent.opacity(0.22))
    }

    /// 1 pt white rim (Sage). Decorative: state is carried by `selectedRing`.
    @ViewBuilder
    private func rimOverlay(_ shape: AnyShape) -> some View {
        if let t = theme.glassTint, t.rim > 0 {
            shape.stroke(Color.white.opacity(t.rim), lineWidth: theme.shape.hairline)
                .allowsHitTesting(false)
        }
    }

    /// Grandaddy Purp's bevel: a 1.5 pt top-left edge gradient (white 35 % → 5 %) and a soft
    /// inner shadow along the bottom edge. A pressed surface drops the highlight to the dim end.
    @ViewBuilder
    private func bevelOverlay(_ shape: AnyShape) -> some View {
        if theme.bevel {
            let hi: Double = state == .pressed ? 0.15 : 0.35
            ZStack {
                shape.stroke(Color.black.opacity(0.35), lineWidth: 4)
                    .blur(radius: 3)
                    .offset(y: -2)
                    .mask { shape }
                shape.stroke(
                    LinearGradient(colors: [Color.white.opacity(hi), Color.white.opacity(0.05)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1.5)
            }
            .allowsHitTesting(false)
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
