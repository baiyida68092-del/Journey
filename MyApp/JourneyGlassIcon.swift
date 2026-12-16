import SwiftUI

/// Each object is drawn on a 64-point grid. Only the part covered by the
/// translucent front pane is diffused, never the scrolling page behind it.
struct JourneyGlassIcon: View, Animatable {
    enum Kind: String {
        case people = "人物专辑"
        case food = "美食专辑"
        case map = "照片地图"
        case recall = "时光回顾"

        var album: JourneyAlbum? {
            switch self {
            case .people: .people
            case .food: .food
            default: nil
            }
        }

        var tint: Color {
            switch self {
            case .people: Radix.Mist.auraBlue
            case .food: Radix.Mist.auraWarm
            case .map: Radix.Mist.auraTeal
            case .recall: Radix.Mist.auraViolet
            }
        }

        var tilt: Double {
            switch self {
            case .people: -9
            case .food: 10
            case .map: 12
            case .recall: -13
            }
        }
    }

    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    let kind: Kind
    var lift: CGFloat = 0
    var samples: [CGImage] = []

    var animatableData: CGFloat {
        get { lift }
        set { lift = newValue }
    }

    private var tint: Color { kind.tint }

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 64
            context.translateBy(x: (size.width - 64 * scale) / 2, y: (size.height - 64 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            let front = pane
            rear(in: &context)
            var frost = context
            frost.clip(to: front)
            frost.fill(front, with: .color(Darkroom.surface))
            frost.fill(front, with: .color(tint.opacity(0.30)))
            if !opaque {
                frost.addFilter(.blur(radius: 3.2 * scale))
                frost.drawLayer { rear(in: &$0) }
            }
            let glaze = gradient([.white.opacity(0.86), .white.opacity(0.32), tint.opacity(0.25),
                                  .white.opacity(0.16), .white.opacity(0.48)], in: front)
            context.fill(front, with: glaze)
            rim(front, in: &context)
            details(in: &context)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func gradient(_ colors: [Color], in path: Path) -> GraphicsContext.Shading {
        let b = path.boundingRect
        return .linearGradient(Gradient(colors: colors), startPoint: b.origin, endPoint: CGPoint(x: b.maxX, y: b.maxY))
    }

    private func rim(_ path: Path, in context: inout GraphicsContext) {
        let edge = gradient([.white.opacity(0.96), .white.opacity(0.24), .white.opacity(0.63)], in: path)
        context.stroke(path, with: edge, lineWidth: contrast == .increased ? 1.15 : 0.58)
    }

    private func pearl(_ path: Path, in context: inout GraphicsContext) {
        let b = path.boundingRect
        context.fill(path, with: .radialGradient(Gradient(colors: [.white, tint, tint.opacity(0.35)]),
                     center: CGPoint(x: b.minX + b.width * 0.22, y: b.minY + b.height * 0.16),
                     startRadius: 0, endRadius: b.width), style: FillStyle(eoFill: true))
        rim(path, in: &context)
    }

    private func rear(in context: inout GraphicsContext) {
        switch kind {
        case .people:
            if !samples.isEmpty { portraits(in: &context); return }
            for (x, y, r) in [(44 + 2 * lift, 22 - 2 * lift, CGFloat(7.9)),
                              (22 - lift, 17 - 3 * lift, CGFloat(10.2))] {
                let shoulders = CGRect(x: x - 1.54*r, y: y + r + 2, width: r * 3.08, height: r * 2.8)
                pearl(Path(roundedRect: shoulders, cornerRadius: 1.34*r), in: &context)
                pearl(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), in: &context)
            }
        case .food:
            for dx: CGFloat in [0, 7] {
                var stick = Path()
                stick.move(to: CGPoint(x: 31 + dx, y: 42))
                stick.addLine(to: CGPoint(x: 44 + dx + 3 * lift, y: -2 - lift))
                let rod = stick.strokedPath(.init(lineWidth: 2.6, lineCap: .round))
                context.fill(rod, with: gradient([.white, tint, .white], in: rod))
            }
            if samples.isEmpty {
                pearl(Path(ellipseIn: CGRect(x: 9, y: 16 - 4 * lift, width: 26, height: 26)), in: &context)
                pearl(Path(ellipseIn: CGRect(x: 31, y: 24 - 2 * lift, width: 18, height: 18)), in: &context)
            } else {
                portraits(in: &context)
            }
        case .map:
            var pin = Path()
            pin.move(to: CGPoint(x: 30, y: 50))
            pin.addCurve(to: CGPoint(x: 10, y: 22), control1: CGPoint(x: 28, y: 50), control2: CGPoint(x: 10, y: 34))
            pin.addArc(center: CGPoint(x: 30, y: 22), radius: 20, startAngle: .degrees(180),
                       endAngle: .degrees(360), clockwise: false)
            pin.addCurve(to: CGPoint(x: 30, y: 50), control1: CGPoint(x: 50, y: 34), control2: CGPoint(x: 32, y: 50))
            pin.closeSubpath()
            pin.addEllipse(in: CGRect(x: 22.6, y: 14.6, width: 14.8, height: 14.8))
            pearl(pin.offsetBy(dx: 0, dy: -3 * lift), in: &context)
        case .recall:
            let photo = Path(roundedRect: CGRect(x: 16, y: 7, width: 42, height: 46), cornerRadius: 7)
            let tilt = CGAffineTransform(translationX: 37 + 2 * lift, y: 30 - 2 * lift)
                .rotated(by: .pi * (0.145 + lift * 0.025)).translatedBy(x: -37, y: -30)
            let print = photo.applying(tilt)
            context.fill(print, with: gradient([.white, tint, tint.opacity(0.38)], in: print))
            rim(print, in: &context)
        }
    }

    private func portraits(in context: inout GraphicsContext) {
        let circles: [CGRect] = [CGRect(x: 12, y: 10 - lift * 2, width: 29, height: 29),
                                 CGRect(x: 36, y: 20 - lift * 3, width: 22, height: 22),
                                 CGRect(x: 2, y: 22 - lift, width: 15, height: 15)]
        for (photo, rect) in zip(samples, circles).reversed() {
            var imageLayer = context
            let circle = Path(ellipseIn: rect)
            imageLayer.clip(to: circle)
            let factor = rect.width / CGFloat(min(photo.width, photo.height))
            let w = CGFloat(photo.width) * factor, h = CGFloat(photo.height) * factor
            imageLayer.draw(Image(decorative: photo, scale: 1),
                            in: CGRect(x: rect.midX - w/2, y: rect.midY - h/2, width: w, height: h))
            rim(circle, in: &context)
        }
    }

    private var pane: Path {
        var p = Path()
        switch kind {
        case .people:
            p.move(to: CGPoint(x: 10, y: 31))
            p.addLine(to: CGPoint(x: 23, y: 31))
            p.addCurve(to: CGPoint(x: 34, y: 37), control1: CGPoint(x: 29, y: 31), control2: CGPoint(x: 27, y: 37))
            p.addLine(to: CGPoint(x: 57, y: 37))
            p.addQuadCurve(to: CGPoint(x: 61, y: 41), control: CGPoint(x: 61, y: 37))
            p.addLine(to: CGPoint(x: 61, y: 62))
            p.addLine(to: CGPoint(x: 6, y: 62))
            p.addLine(to: CGPoint(x: 6, y: 35))
            p.addQuadCurve(to: CGPoint(x: 10, y: 31), control: CGPoint(x: 6, y: 31))
        case .food:
            p.move(to: CGPoint(x: 7, y: 31))
            p.addLine(to: CGPoint(x: 59, y: 31))
            p.addQuadCurve(to: CGPoint(x: 61, y: 34), control: CGPoint(x: 62, y: 31))
            p.addCurve(to: CGPoint(x: 5, y: 34), control1: CGPoint(x: 57, y: 66), control2: CGPoint(x: 9, y: 66))
            p.addQuadCurve(to: CGPoint(x: 7, y: 31), control: CGPoint(x: 4, y: 31))
        case .map:
            p.move(to: CGPoint(x: 7, y: 39))
            p.addLine(to: CGPoint(x: 24, y: 44))
            p.addLine(to: CGPoint(x: 42, y: 36))
            p.addLine(to: CGPoint(x: 61, y: 41))
            p.addLine(to: CGPoint(x: 60, y: 60))
            p.addLine(to: CGPoint(x: 42, y: 55))
            p.addLine(to: CGPoint(x: 24, y: 63))
            p.addLine(to: CGPoint(x: 6, y: 58))
        case .recall:
            return Path(ellipseIn: CGRect(x: 5, y: 14, width: 49, height: 49))
        }
        p.closeSubpath()
        return p
    }

    private func details(in context: inout GraphicsContext) {
        var path = Path()
        switch kind {
        case .people:
            path.move(to: CGPoint(x: 12, y: 40))
            path.addLine(to: CGPoint(x: 21, y: 40))
        case .food:
            return
        case .map:
            path.move(to: CGPoint(x: 24, y: 44))
            path.addLine(to: CGPoint(x: 42, y: 36))
            path.addLine(to: CGPoint(x: 42, y: 55))
            path.addLine(to: CGPoint(x: 24, y: 63))
            path.closeSubpath()
            context.fill(path, with: .color(.white.opacity(0.19)))
            return
        case .recall:
            let center = CGPoint(x: 29.5, y: 38.5)
            for index in 0..<12 {
                let angle = CGFloat(index) * .pi / 6
                let x = center.x + 20 * cos(angle), y = center.y + 20 * sin(angle)
                let r: CGFloat = index.isMultiple(of: 3) ? 1.05 : 0.56
                context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r*2, height: r*2)),
                             with: .color(.white.opacity(0.8)))
            }
            path.move(to: CGPoint(x: center.x, y: center.y - 13))
            path.addLine(to: center)
            let angle = (0.17 - lift * 0.32) * .pi
            path.addLine(to: CGPoint(x: center.x + 10 * cos(angle), y: center.y + 10 * sin(angle)))
        }
        context.stroke(path, with: .color(.white.opacity(0.95)),
                       style: StrokeStyle(lineWidth: kind == .recall ? 2.25 : 1.55, lineCap: .round, lineJoin: .round))
    }
}
