import CoreGraphics
import Foundation

nonisolated struct PhotoFingerprint: Sendable {
    private static let side = 9
    private let horizontal: UInt64
    private let vertical: UInt64
    private let colors: [UInt8]
    private let aspect: Double

    init?(image: CGImage) {
        let side = Self.side
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drewImage = pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(
                data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drewImage else { return nil }

        var luminance: [Int] = []
        var colors: [UInt8] = []
        for pixel in stride(from: 0, to: pixels.count, by: 4) {
            let r = pixels[pixel]
            let g = pixels[pixel + 1]
            let b = pixels[pixel + 2]
            colors.append(contentsOf: [r, g, b])
            luminance.append(54 * Int(r) + 183 * Int(g) + 19 * Int(b))
        }

        var horizontal: UInt64 = 0
        var vertical: UInt64 = 0
        for row in 0..<(side - 1) {
            for column in 0..<(side - 1) {
                let i = row * side + column
                horizontal = (horizontal << 1) | (luminance[i] > luminance[i + 1] ? 1 : 0)
                vertical = (vertical << 1) | (luminance[i] > luminance[i + side] ? 1 : 0)
            }
        }
        self.horizontal = horizontal
        self.vertical = vertical
        self.colors = colors
        aspect = Double(image.width) / Double(image.height)
    }

    /// Ranks matching compositions with their display orientation, coarse colors, and edge directions.
    func distance(to other: Self) -> Double? {
        let aspectDelta = abs(log(aspect / other.aspect))
        guard aspectDelta <= 0.27 else { return nil }

        let colorSum = zip(colors, other.colors).reduce(0) { sum, values in
            sum + abs(Int(values.0) - Int(values.1))
        }
        let colorDelta = Double(colorSum) / Double(colors.count * 255)
        guard colorDelta <= 0.23 else { return nil }

        let changedEdges = (horizontal ^ other.horizontal).nonzeroBitCount
            + (vertical ^ other.vertical).nonzeroBitCount
        let hashDelta = Double(changedEdges) / 128
        // JPEG noise can flip the ordering of pixels in an otherwise uniform patch.
        let edgeDelta = min(hashDelta, colorDelta * 4)
        let distance = 0.55 * edgeDelta + 0.45 * colorDelta + 0.18 * aspectDelta
        return distance <= 0.18 ? distance : nil
    }
}

nonisolated struct PhotoSimilarityResult: Sendable {
    let matches: [PhotoContext]
    let totalMatches: Int
    let unreadableCount: Int
}

actor PhotoSimilarityIndex {
    static let shared = PhotoSimilarityIndex()

    private final class CachedSignature: NSObject {
        let value: PhotoFingerprint
        init(_ value: PhotoFingerprint) { self.value = value }
    }

    private let cache = NSCache<NSString, CachedSignature>()
    private let displayLimit = 40

    init() {
        cache.countLimit = 12_000
    }

    func search(
        source: PhotoContext,
        candidates: [PhotoContext],
        archiveFolder: URL?,
        progress: @Sendable (Int, Int) async -> Void
    ) async throws -> PhotoSimilarityResult {
        try Task.checkCancellation()
        guard let original = source.photo.imageSource(archiveFolder: archiveFolder),
              let reference = await signature(for: original, allowNetwork: true) else {
            throw CocoaError(.fileReadCorruptFile)
        }

        let otherPhotos = candidates.filter { $0.id != source.id }
        let local = otherPhotos.filter { $0.photo.systemAssetID == nil }
        let systemPhotos = otherPhotos.filter { $0.photo.systemAssetID != nil }
        let timestamp = source.photo.capturedTimestamp ?? 0
        let nearby = systemPhotos.sorted {
            abs(($0.photo.capturedTimestamp ?? 0) - timestamp) < abs(($1.photo.capturedTimestamp ?? 0) - timestamp)
        }
        let options = local + Array(nearby.prefix(240))
        var scored: [(photo: PhotoContext, distance: Double)] = []
        var unreadable = 0

        await progress(0, options.count)
        for (index, candidate) in options.enumerated() {
            try Task.checkCancellation()
            if let input = candidate.photo.imageSource(archiveFolder: archiveFolder),
               let fingerprint = await signature(for: input, allowNetwork: false) {
                if let distance = reference.distance(to: fingerprint) {
                    scored.append((candidate, distance))
                }
            } else {
                unreadable += 1
            }

            let completed = index + 1
            if completed.isMultiple(of: 8) || completed == options.count {
                await progress(completed, options.count)
            }
        }

        scored.sort { lhs, rhs in
            lhs.distance == rhs.distance ? lhs.photo.id < rhs.photo.id : lhs.distance < rhs.distance
        }
        return PhotoSimilarityResult(
            matches: scored.prefix(displayLimit).map(\.photo),
            totalMatches: scored.count,
            unreadableCount: unreadable
        )
    }

    private func signature(for source: JourneyImageSource, allowNetwork: Bool) async -> PhotoFingerprint? {
        let key = source.cacheKey as NSString
        if let cached = cache.object(forKey: key) { return cached.value }
        let image: CGImage?
        switch source {
        case .file(let url):
            image = PhotoSource.thumbnail(at: url, limit: 192)
        case .photos(let id, _):
            image = await SystemPhotoImages.thumbnail(id: id, limit: 192, allowNetwork: allowNetwork)
        }
        guard !Task.isCancelled, let image,
              let signature = autoreleasepool(invoking: { PhotoFingerprint(image: image) }) else { return nil }
        cache.setObject(CachedSignature(signature), forKey: key)
        return signature
    }
}
