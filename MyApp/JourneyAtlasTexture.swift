import CoreLocation
import SwiftUI

struct JourneyAtlasTexture: View {
    static let overviewGround = Radix.Sand.s5

    enum Style {
        case hero
        case overview
        case watermark
    }

    let coordinates: [CLLocationCoordinate2D]
    let style: Style
    @State private var tiles: [AtlasTileAddress: AtlasTile] = [:]

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let maxW: CGFloat = style == .watermark ? 960 : 820
            let maxH: CGFloat = style == .watermark ? 760 : 390
            let resolution = min(1, maxW / max(1, size.width), maxH / max(1, size.height))
            let canvasSize = CGSize(width: size.width * resolution, height: size.height * resolution)
            let stops = coordinates.filter(CLLocationCoordinate2DIsValid)
            if let viewport = AtlasViewport(coordinates: stops, size: canvasSize) {
                AtlasCanvas(viewport: viewport, tiles: tiles, stops: stops, style: style)
                    .frame(width: canvasSize.width, height: canvasSize.height)
                    .scaleEffect(1 / resolution)
                    .frame(width: size.width, height: size.height)
                    .opacity(layerOpacity)
                    .mask { maskView }
                    .task(id: viewport.tiles) {
                        guard !viewport.tiles.allSatisfy({ tiles[$0] != nil }),
                              let loaded = try? await JourneyAtlasTiles.shared.load(viewport.tiles),
                              !Task.isCancelled else { return }
                        tiles = loaded
                    }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var layerOpacity: Double {
        switch style {
        case .hero: 0.16
        case .overview: 1.0
        case .watermark: 0.34
        }
    }

    @ViewBuilder
    private var maskView: some View {
        switch style {
        case .hero:
            LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.92), location: 0),
                    .init(color: .white, location: 0.48),
                    .init(color: .white.opacity(0.32), location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
        case .overview:
            Rectangle()
        case .watermark:
            RadialGradient(
                stops: [
                    .init(color: .white, location: 0.0),
                    .init(color: .white.opacity(0.85), location: 0.46),
                    .init(color: .white.opacity(0.28), location: 0.78),
                    .init(color: .clear, location: 1.0),
                ],
                center: .center,
                startRadius: 10,
                endRadius: 560
            )
        }
    }
}

private struct AtlasCanvas: View {
    let viewport: AtlasViewport
    let tiles: [AtlasTileAddress: AtlasTile]
    let stops: [CLLocationCoordinate2D]
    let style: JourneyAtlasTexture.Style

    private var isOverview: Bool { style == .overview }
    private var isWatermark: Bool { style == .watermark }
    private var water: Color { isOverview ? Radix.Sand.s1 : Darkroom.atlasWater }

    var body: some View {
        Canvas(rendersAsynchronously: true) { context, _ in
            for address in viewport.tiles {
                guard let tile = tiles[address] else { continue }
                let rect = viewport.rect(for: address)
                var tileContext = context
                tileContext.clip(to: Path(rect))
                for ink in AtlasInk.allCases {
                    guard let lines = tile.geometry[ink] else { continue }
                    let path = Path { path in
                        for points in lines {
                            path.addLines(points.map {
                                CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height)
                            })
                        }
                    }
                    paint(path, ink: ink, in: tileContext)
                }
            }

            if isWatermark && stops.count > 1 {
                let routePath = Path { path in
                    for (idx, coord) in stops.enumerated() {
                        let pt = viewport.point(for: coord)
                        if idx == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                    }
                }
                context.stroke(
                    routePath,
                    with: .color(Radix.Mist.auraBlue.opacity(0.32)),
                    style: StrokeStyle(lineWidth: 0.9, dash: [3, 5])
                )
            }

            for coordinate in stops {
                let center = viewport.point(for: coordinate)
                if isWatermark {
                    context.stroke(dot(at: center, radius: 6.5), with: .color(Radix.Mist.auraBlue.opacity(0.34)), lineWidth: 0.65)
                    context.fill(dot(at: center, radius: 2.2), with: .color(Radix.Mist.auraTeal.opacity(0.75)))
                } else {
                    if isOverview {
                        context.stroke(dot(at: center, radius: 4.5), with: .color(Darkroom.amber.opacity(0.58)), lineWidth: Darkroom.hairlineWidth)
                    }
                    context.fill(
                        dot(at: center, radius: isOverview ? 2.1 : 3),
                        with: .color(isOverview ? Darkroom.amberBright : Darkroom.ink)
                    )
                }
            }
        }
    }

    private func dot(at center: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    private func paint(_ path: Path, ink: AtlasInk, in context: GraphicsContext) {
        if isWatermark {
            // Pure luminous monochrome line-art etching (zero muddy solid terrain blocks)
            let lineTint = Color(.sRGB, red: 0.64, green: 0.76, blue: 0.98)
            switch ink {
            case .terrain, .greenSpace:
                break
            case .water:
                context.stroke(path, with: .color(Radix.Mist.auraTeal.opacity(0.26)), lineWidth: 0.7)
            case .creek:
                context.stroke(path, with: .color(Radix.Mist.auraTeal.opacity(0.24)), lineWidth: 0.5)
            case .minorRoad:
                context.stroke(path, with: .color(lineTint.opacity(0.20)), lineWidth: 0.45)
            case .street:
                context.stroke(path, with: .color(lineTint.opacity(0.34)), lineWidth: 0.6)
            case .mainRoad:
                context.stroke(path, with: .color(lineTint.opacity(0.56)), lineWidth: 0.85)
            case .river:
                context.stroke(path, with: .color(Radix.Mist.auraTeal.opacity(0.38)), lineWidth: 0.8)
            }
            return
        }

        switch ink {
        case .terrain:
            context.fill(path, with: .color(Darkroom.atlasBuiltArea))
        case .greenSpace:
            context.fill(path, with: .color(Darkroom.atlasPark))
        case .water:
            context.fill(path, with: .color(water))
            if isOverview {
                context.stroke(path, with: .color(Darkroom.atlasRoad.opacity(0.25)), lineWidth: Darkroom.hairlineWidth)
            }
        case .creek:
            context.stroke(path, with: .color(water.opacity(0.40)), lineWidth: Darkroom.hairlineWidth)
        case .minorRoad:
            context.stroke(path, with: .color(Darkroom.atlasRoad.opacity(0.22)), lineWidth: Darkroom.hairlineWidth)
        case .street:
            context.stroke(path, with: .color(Darkroom.atlasRoad.opacity(0.42)), lineWidth: Darkroom.hairlineWidth)
        case .mainRoad:
            context.stroke(path, with: .color(Darkroom.atlasRoad.opacity(0.71)), lineWidth: Darkroom.hairlineWidth)
        case .river:
            context.stroke(path, with: .color(water), lineWidth: Darkroom.hairlineWidth)
        }
    }
}
