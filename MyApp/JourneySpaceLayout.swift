import Foundation

nonisolated enum JourneySpaceLayout {
    struct Camera: Equatable, Sendable {
        var position: Double
        var tilt: Double = 0
        var zoom: Double = 1

        func panned(by offset: CGSize, in size: CGSize, count: Int) -> Self {
            let travel = max(100, size.width * 0.28) * zoom
            return Self(position: min(Double(max(0, count - 1)), max(0, position - offset.width / travel)),
                        tilt: min(1, max(-1, tilt + offset.height / max(1, size.height) * 2.8)),
                        zoom: zoom)
        }
    }

    struct Projection: Sendable {
        let center: CGPoint
        let scale: Double
        let opacity: Double
        let rank: Double
        let distance: Double
        let yaw: Double
    }

    static func visibleIndices(at position: Double, count: Int) -> Range<Int> {
        let nearest = min(max(0, count - 1), max(0, Int(position.rounded())))
        return max(0, nearest - 8)..<min(count, nearest + 9)
    }

    static func project(index: Int, camera: Camera, in size: CGSize) -> Projection {
        let offset = Double(index) - camera.position
        let distance = abs(offset)
        let phase = offset * 2.399963
        let radius = min(1.05, distance * 0.86)
        let depth = distance * 0.48 + radius * 0.14 * (1 + cos(phase))
        let perspective = 2.2 / (2.2 + depth)
        let travel = camera.zoom * (0.62 + 0.38 * perspective)
        let horizontal = sin(phase) * radius * size.width * 0.42
        let vertical = cos(phase) * radius * size.height * 0.41
        let elevation = camera.tilt * min(depth, 3) * size.height * 0.08
        return Projection(
            center: CGPoint(x: size.width / 2 + horizontal * travel,
                            y: size.height * 0.49 + vertical * travel + elevation),
            scale: (0.65 + 0.35 * exp(-distance * 1.65)) * perspective * camera.zoom,
            opacity: max(0.16, 1 - distance * 0.117),
            rank: -depth,
            distance: distance,
            yaw: -sin(phase) * min(1, distance) * 11
        )
    }
}

nonisolated enum JourneyReplayOrder {
    static func pick<Item: Equatable>(from ordered: [Item], excluding lead: Item?) -> [Item] {
        let candidates = ordered.count > 2 ? ordered.filter { $0 != lead } : ordered
        guard candidates.count > 6 else { return candidates }
        return (0..<6).map { candidates[$0 * (candidates.count - 1) / 5] }
    }

    static func next<Item: Equatable>(after current: Item?, in order: [Item]) -> Item? {
        guard order.count > 1 else { return nil }
        guard let current, let index = order.firstIndex(of: current) else { return order[0] }
        return order[(index + 1) % order.count]
    }
}
