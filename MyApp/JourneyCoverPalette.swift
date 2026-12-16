import CoreGraphics
import Foundation

/// Two hues from the graded cover. Keep sampling and HDR-to-sRGB conversion off the UI thread.
nonisolated struct JourneyCoverPalette: Sendable {
    typealias RGB = SIMD3<Double>
    let primary: RGB
    let accent: RGB

    static let neutral = Self(primary: RGB(0.19, 0.20, 0.23), accent: RGB(0.37, 0.39, 0.44))

    static func sample(_ photo: CGImage) -> Self {
        let side = 16
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return .neutral }
        context.interpolationQuality = .medium
        context.draw(photo, in: CGRect(x: 0, y: 0, width: side, height: side))

        // Vote by hue instead of averaging complementary colours into grey or brown.
        var weights = [Double](repeating: 0, count: 12)
        var sums = [RGB](repeating: .zero, count: 12)
        for i in stride(from: 0, to: side * side * 4, by: 4) where data[i + 3] > 192 {
            let rgb = RGB(Double(data[i]), Double(data[i + 1]), Double(data[i + 2])) / 255
            let peak = rgb.max(), chroma = peak - rgb.min()
            guard peak > 0.10, chroma > 0.045 else { continue }
            let sector: Double
            if peak == rgb.x { sector = (rgb.y - rgb.z) / chroma }
            else if peak == rgb.y { sector = (rgb.z - rgb.x) / chroma + 2 }
            else { sector = (rgb.x - rgb.y) / chroma + 4 }
            let bin = (Int((sector * 2).rounded()) + 12) % 12
            let weight = min(0.58, chroma) * (1.25 - peak * 0.55)
            weights[bin] += weight
            sums[bin] += rgb / peak * weight
        }

        guard let first = weights.indices.max(by: { weights[$0] < weights[$1] }),
              weights[first] > 1.6 else { return .neutral }
        let second = weights.indices.filter {
            let delta = abs($0 - first)
            return min(delta, 12 - delta) >= 2 && weights[$0] > weights[first] * 0.16
        }.max { weights[$0] < weights[$1] }
        func hue(_ bin: Int) -> RGB {
            let rgb = sums[bin] / weights[bin]
            return rgb - RGB(repeating: rgb.min() * 0.65)
        }
        let primary = hue(first)
        let accent = second.map(hue) ?? primary
        return Self(primary: RGB(0.054, 0.055, 0.083) + primary * 0.255,
                    accent: RGB(0.078, 0.080, 0.12) + accent * 0.48)
    }
}

nonisolated struct JourneyCardImage: Sendable {
    let image: CGImage
    let palette: JourneyCoverPalette
}

extension PhotoProcessor {
    func cardImage(source: JourneyImageSource, recipe: PhotoRecipe, allowHDR: Bool, limit: Int) async -> JourneyCardImage? {
        guard let image = await render(source: source, recipe: recipe, limit: limit, allowHDR: allowHDR),
              !Task.isCancelled else { return nil }
        return JourneyCardImage(image: image, palette: .sample(image))
    }
}
