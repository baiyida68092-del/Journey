import SwiftUI

extension Animation {
    static let journalSnap = Animation.spring(duration: 0.28, bounce: 0.12)
    static let journalGlide = Animation.spring(duration: 0.42, bounce: 0)
    static let journalFlow = Animation.spring(duration: 0.50, bounce: 0)
}

/// One glass surface for the control rail, with an opaque accessibility fallback.
struct JourneyGlassCapsule: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var interactive = false
    var luminousBorder = false

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(Darkroom.elevated, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(Darkroom.hairline, lineWidth: Darkroom.hairlineWidth)
                }
        } else {
            #if os(visionOS)
            content
                .glassBackgroundEffect(in: Capsule())
                .overlay {
                    if luminousBorder {
                        Capsule().strokeBorder(Darkroom.Luminous.specularRim, lineWidth: Darkroom.hairlineWidth)
                            .allowsHitTesting(false)
                    }
                }
            #else
            content
                .glassEffect(
                    .regular.tint(Darkroom.void.opacity(0.52)).interactive(interactive && !reduceMotion),
                    in: .capsule
                )
                .overlay {
                    if luminousBorder {
                        Capsule().strokeBorder(Darkroom.Luminous.specularRim, lineWidth: Darkroom.hairlineWidth)
                            .allowsHitTesting(false)
                    }
                }
            #endif
        }
    }
}

/// Restrained Liquid + Gemini surface for cards and open utility widgets.
struct JourneyLiquidCard: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var cornerRadius: CGFloat = Darkroom.Radius.large
    var luminous = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                if reduceTransparency {
                    shape.fill(Darkroom.surface)
                } else {
                    shape
                        .fill(Darkroom.Luminous.vesselFill)
                        .background(.ultraThinMaterial, in: shape)
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    luminous && !reduceTransparency ? AnyShapeStyle(Darkroom.Luminous.specularRim) : AnyShapeStyle(Darkroom.hairline),
                    lineWidth: Darkroom.hairlineWidth
                )
                .allowsHitTesting(false)
            }
    }
}

/// Restrained full-window atmospheric backdrop blending darkroom stillness with subtle Gemini optical light.
struct JourneyAmbientBackdrop: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var accent: Color = Radix.Mist.auraBlue
    var secondary: Color = Radix.Mist.auraViolet
    var strength: Double = 0.24
    var phase: Double = 0

    var body: some View {
        ZStack {
            Darkroom.void
            if !reduceTransparency {
                GeometryReader { geo in
                    let span = max(geo.size.width, geo.size.height)
                    let driftX = reduceMotion ? 0 : sin(phase * 0.45) * 0.06
                    let driftY = reduceMotion ? 0 : cos(phase * 0.35) * 0.04
                    ZStack {
                        RadialGradient(
                            colors: [accent.opacity(0.28 * strength), accent.opacity(0.06 * strength), .clear],
                            center: UnitPoint(x: 0.16 + driftX, y: 0.08 + driftY),
                            startRadius: 12,
                            endRadius: span * 0.72
                        )
                        RadialGradient(
                            colors: [secondary.opacity(0.24 * strength), Radix.Mist.auraTeal.opacity(0.05 * strength), .clear],
                            center: UnitPoint(x: 0.86 - driftX, y: 0.26 - driftY),
                            startRadius: 16,
                            endRadius: span * 0.68
                        )
                        RadialGradient(
                            colors: [Radix.Mist.auraRose.opacity(0.14 * strength), .clear],
                            center: UnitPoint(x: 0.50 + driftY, y: 0.92),
                            startRadius: 10,
                            endRadius: span * 0.62
                        )
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Interactive category/filter pill matching the refined luminous capsule aesthetic.
struct JourneyFilterPill: View {
    let title: String
    var symbol: String? = nil
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(title)
                    .font(Darkroom.font(Darkroom.Typo.caption + 1, isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? Darkroom.ink : Darkroom.inkSecondary)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background {
                if isSelected {
                    if reduceTransparency {
                        Capsule().fill(Darkroom.selectedControl)
                    } else {
                        Capsule()
                            .fill(Darkroom.Luminous.activePillFill)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                } else {
                    Capsule().fill(reduceTransparency ? Darkroom.surface : Radix.whiteA(1).opacity(0.85))
                }
            }
            .overlay {
                Capsule().strokeBorder(
                    isSelected && !reduceTransparency
                        ? AnyShapeStyle(Darkroom.Luminous.activePillRim)
                        : AnyShapeStyle(isSelected ? Darkroom.hairlineStrong : Darkroom.hairline),
                    lineWidth: isSelected ? 0.85 : Darkroom.hairlineWidth
                )
            }
            .contentShape(Capsule())
        }
        .buttonStyle(DarkroomPressStyle(scale: reduceMotion ? 1 : 0.95))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A single selection indicator that moves between equal-width targets.
struct JourneySlidingLens<Outline: InsettableShape>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.layoutDirection) private var layoutDirection

    let outline: Outline
    let index: Int
    let size: CGSize
    let spacing: CGFloat

    var body: some View {
        let direction: CGFloat = layoutDirection == .rightToLeft ? -1 : 1

        outline
            .fill(Darkroom.selectedControl)
            .overlay {
                outline.strokeBorder(Darkroom.hairlineStrong, lineWidth: Darkroom.hairlineWidth)
            }
            .overlay {
                if !reduceMotion && !reduceTransparency {
                    outline
                        .strokeBorder(
                            LinearGradient(
                                colors: [Darkroom.amberBright, .clear],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            ),
                            lineWidth: Darkroom.hairlineWidth
                        )
                        .keyframeAnimator(initialValue: 0.0, trigger: index) { rim, intensity in
                            rim.opacity(intensity)
                        } keyframes: { _ in
                            KeyframeTrack(\.self) {
                                LinearKeyframe(0.0, duration: 0.13)
                                CubicKeyframe(0.8, duration: 0.08)
                                CubicKeyframe(0.0, duration: 0.25)
                            }
                        }
                }
            }
            .frame(width: size.width, height: size.height)
            .offset(x: direction * CGFloat(index) * (size.width + spacing))
            .animation(reduceMotion ? nil : .journalSnap, value: index)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

nonisolated enum PhotoSwipeMotion {
    static func direction(for translation: CGSize, minimumDistance: CGFloat = 0) -> Int? {
        let horizontal = abs(translation.width)
        guard horizontal > minimumDistance, horizontal > abs(translation.height) else { return nil }
        return translation.width < 0 ? 1 : -1
    }

    static func offset(for distance: CGFloat, canTurn: Bool) -> CGFloat {
        let limit: CGFloat = canTurn ? 42 : 14
        let travel = distance * (canTurn ? 0.60 : 0.28)
        return limit * travel / (limit + abs(travel))
    }
}

/// Only the pixels inside a thumbnail move. The grid and the pointer target stay still.
struct JourneyPhotoHover: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(hovered && !reduceMotion ? 1.055 : 1)
            .clipped()
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .journalGlide, value: hovered)
    }
}
