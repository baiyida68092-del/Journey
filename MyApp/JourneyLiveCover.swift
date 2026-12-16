#if os(macOS)
import SwiftUI

/// Targets in the 800 × 600 artwork coordinate system. SwiftUI interpolates
/// transforms between pointer events. No display link or idle timeline.
nonisolated struct CoverMotion: Equatable {
    let x: CGFloat
    let y: CGFloat
    let active: Bool
    static let rest = CoverMotion(x: 0, y: 0, active: false)

    static func tracking(_ point: CGPoint, in size: CGSize) -> Self {
        guard size.width > 0, size.height > 0 else { return .rest }
        return Self(x: max(-1, min(1, 2 * point.x / size.width - 1)),
                    y: max(-1, min(1, 2 * point.y / size.height - 1)), active: true)
    }

    /// A narrower exit threshold stops small trackpad movements at the seam
    /// from unloading and restarting the same preview.
    func slot(in slots: [Int], retaining selection: Int) -> Int {
        guard active, let first = slots.first, let last = slots.last else { return 0 }
        if x < -0.56 || (first != 0 && selection == first && x < -0.45) { return first }
        if x > 0.56 || (last != 0 && selection == last && x > 0.45) { return last }
        return 0
    }

    func slot(on cover: PrintedCover, in slots: [Int], retaining selection: Int) -> Int {
        guard active, cover.layout == .contact else { return slot(in: slots, retaining: selection) }
        let point = CGPoint(x: (x + 1) * 400, y: (y + 1) * 300)
        for (window, photo) in zip(cover.photographs.dropFirst(), cover.photoOrder.dropFirst()) {
            let hit = photo == selection ? window.frame.insetBy(dx: -8, dy: -8) : window.frame
            if hit.contains(point) { return photo }
        }
        return 0
    }

    func target(_ layer: CoverLayer, layout: CoverLayout, index: Int,
                portrait: Bool) -> (zoom: CGFloat, dx: CGFloat, dy: CGFloat) {
        guard active else { return (1, 0, 0) }
        let rect = layer.frame
        switch layer.role {
        case .photograph:
            guard !portrait else { return (1, 0, 0) }
            // Each window keeps its own edge. Never expose an unpainted pixel.
            let amount: CGFloat = index == 0 ? 0.083 : (index == 1 ? 0.12 : 0.065)
            return (1 + amount, x * rect.width * amount * 0.24, y * rect.height * amount * 0.24)
        case .imprint:
            return (1, -x * 6, -y * 5 - 2)
        case .headline:
            let lateral = (rect.midX - 400) / 400
            let vertical = (rect.midY - 300) / 300
            let split = layout == .columns || layout == .diagonal
            let paper = layout == .spine || layout == .placard
            let opening: CGFloat = split ? lateral * 19 : 0
            let dx = opening - x * (paper ? 7 : 12) - (split ? vertical * y * 4 : 0)
            let dy = (split ? vertical * 9 : -6) - y * (paper ? 4 : 8) + (split ? lateral * x * 8 : 0)
            return (paper ? 1 : 1.018, dx, dy)
        }
    }
}

/// The card, hit area and annotations stay put. Movement is entirely inside
/// the trim. The cover remains readable even while skimming another print.
struct JourneyLiveCover: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.controlActiveState) private var windowState
    @State private var motion = CoverMotion.rest
    let cover: PrintedCover
    let preview: CoverPreview?
    let slots: [Int]
    @Binding var selected: Int

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let tracking = reduced || windowState == .inactive ? CoverMotion.rest : motion
            CoverArtwork(cover: cover, preview: preview, leading: cover.layout != .contact && slots.first == selected,
                         motion: tracking, swappedWindow: cover.photoOrder.firstIndex(of: selected))
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                guard !reduced, windowState != .inactive, case .active(let p) = phase else {
                    if motion.active { motion = .rest }
                    return
                }
                let next = CoverMotion.tracking(p, in: size)
                if next != motion { motion = next }
                let slot = next.slot(on: cover, in: slots, retaining: selected)
                if selected != slot { selected = slot }
            }
            .onChange(of: reduced) { reset() }
            .onChange(of: windowState) { if windowState == .inactive { reset() } }
            .onDisappear { reset() }
        }
    }

    private func reset() {
        motion = .rest
        selected = 0
    }
}

struct CoverArtwork: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    let cover: PrintedCover
    let preview: CoverPreview?
    let leading: Bool
    let motion: CoverMotion
    var swappedWindow: Int? = nil

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let scale = size.width / 800
            let tracking = reduced ? CoverMotion.rest : motion
            ZStack(alignment: .topLeading) {
                if cover.photographs.first?.frame.size != CGSize(width: 800, height: 600) {
                    Image(decorative: cover.backdrop, scale: 1).resizable()
                        .frame(width: size.width, height: size.height)
                }
                ForEach(cover.photographs.indices, id: \.self) { index in
                    window(index, scale: scale, motion: tracking)
                }
                ForEach(cover.lettering.indices, id: \.self) { index in
                    let layer = cover.lettering[index]
                    let target = tracking.target(layer, layout: cover.layout, index: index, portrait: cover.protectsFaces)
                    Image(decorative: layer.image, scale: 1).resizable().interpolation(.high)
                        .frame(width: layer.frame.width * scale, height: layer.frame.height * scale)
                        .scaleEffect(target.zoom)
                        .offset(x: (layer.frame.minX + target.dx) * scale, y: (layer.frame.minY + target.dy) * scale)
                        .animation(reduced ? nil : .smooth(duration: layer.role == .imprint ? 0.42 : (0.23 + 0.08 * layer.frame.midY / 600)), value: tracking)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
        }
    }

    private func window(_ index: Int, scale: CGFloat, motion: CoverMotion) -> some View {
        let layer = cover.photographs[index]
        let target = motion.target(layer, layout: cover.layout, index: index, portrait: cover.protectsFaces)
        let width = layer.frame.width * scale, height = layer.frame.height * scale
        return ZStack {
            Image(decorative: layer.image, scale: 1).resizable().interpolation(.high)
                .frame(width: width, height: height)
            if index > 0, preview != nil, swappedWindow == index, let lead = cover.photographs.first {
                Image(decorative: lead.image, scale: 1).resizable().scaledToFill()
                    .frame(width: width, height: height).clipped()
                    .transition(.opacity)
            }
            if let preview, index == 0 {
                Image(decorative: preview.image, scale: 1).resizable()
                    .allowedDynamicRange(.constrainedHigh).scaledToFill()
                    .frame(width: width, height: height)
                    .overlay {
                        ForEach(preview.washes.indices, id: \.self) { i in
                            let wash = preview.washes[i]
                            let color: Color = wash.white ? .white : .black
                            let opacity = min(0.94, wash.opacity + (contrast == .increased ? 0.22 : 0))
                            EllipticalGradient(colors: [color.opacity(opacity), color.opacity(opacity * 0.74),
                                                        color.opacity(opacity * 0.2), .clear],
                                               startRadiusFraction: 0.16, endRadiusFraction: 0.55)
                                .frame(width: wash.bounds.width * scale, height: wash.bounds.height * scale)
                                .position(x: wash.bounds.midX * scale, y: wash.bounds.midY * scale)
                        }
                    }
                    .clipped()
                    .transition(.asymmetric(insertion: .modifier(
                        active: PrintReveal(progress: 0, leading: leading),
                        identity: PrintReveal(progress: 1, leading: leading)), removal: .opacity))
            }
        }
        .frame(width: width, height: height)
        .scaleEffect(target.zoom)
        .offset(x: target.dx * scale, y: target.dy * scale)
        .frame(width: width, height: height)
        .clipped()
        .offset(x: layer.frame.minX * scale, y: layer.frame.minY * scale)
        .animation(reduced ? nil : .smooth(duration: index == 0 ? 0.38 : 0.28), value: motion)
    }
}

/// Sweep from the edge that the pointer actually entered. This transition
/// affects the photograph alone and needs no timer or retained snapshot.
private struct PrintReveal: ViewModifier, Animatable {
    var progress: CGFloat
    let leading: Bool
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let end = progress * 1.32
        let start = end - 0.32
        content.mask {
            LinearGradient(colors: [.white, .clear],
                           startPoint: UnitPoint(x: leading ? start : 1-start, y: 0.5),
                           endPoint: UnitPoint(x: leading ? end : 1-end, y: 0.5))
        }
    }
}
#endif
