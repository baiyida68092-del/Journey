import AVFoundation
import CoreGraphics
import CoreML
import CoreVideo
import Foundation
import ImageIO
import simd
import Vision

nonisolated enum JourneySpatialMetadata {
    static func isStereo(_ source: CGImageSource) -> Bool {
        guard CGImageSourceGetCount(source) > 1 else { return false }
        if hasStereoGroup(CGImageSourceCopyProperties(source, nil)) { return true }
        return (0..<min(2, CGImageSourceGetCount(source))).contains { index in
            hasStereoGroup(CGImageSourceCopyPropertiesAtIndex(source, index, nil))
        }
    }

    private static func hasStereoGroup(_ properties: CFDictionary?) -> Bool {
        let groups = (properties as? [String: Any])?[kCGImagePropertyGroups as String]
        let records = (groups as? [[String: Any]]) ?? (groups as? [String: Any]).map { [$0] } ?? []
        return records.contains {
            ($0[kCGImagePropertyGroupType as String] as? String) == (kCGImagePropertyGroupTypeStereoPair as String)
        }
    }

    static func hasDepth(_ source: CGImageSource) -> Bool {
        auxiliaryDepth(in: source) != nil
    }

    private static func auxiliaryDepth(in source: CGImageSource) -> [AnyHashable: Any]? {
        let index = CGImageSourceGetPrimaryImageIndex(source)
        for type in [kCGImageAuxiliaryDataTypeDisparity, kCGImageAuxiliaryDataTypeDepth] {
            if let result = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, index, type) as? [AnyHashable: Any] {
                return result
            }
        }
        return nil
    }

    static func depthMap(in source: CGImageSource, orientation: CGImagePropertyOrientation? = nil) -> CGImage? {
        guard let auxiliary = auxiliaryDepth(in: source), let depth = try? AVDepthData(fromDictionaryRepresentation: auxiliary) else {
            return nil
        }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any]
        let value = properties?[kCGImagePropertyOrientation as String] as? UInt32
        let exif = orientation ?? value.flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .up
        let disparity = depth.converting(toDepthDataType: kCVPixelFormatType_DisparityFloat32)
        return normalizedMap(disparity.applyingExifOrientation(exif).depthDataMap)
    }

    static func normalizedMap(_ pixels: CVPixelBuffer) -> CGImage? {
        let format = CVPixelBufferGetPixelFormatType(pixels)
        guard format == kCVPixelFormatType_OneComponent16Half || format == kCVPixelFormatType_DisparityFloat32 else {
            return nil
        }
        let originalWidth = CVPixelBufferGetWidth(pixels)
        let originalHeight = CVPixelBufferGetHeight(pixels)
        guard originalWidth > 1, originalHeight > 1 else { return nil }
        let sampling = max(1, max(originalWidth, originalHeight) / 520)
        let width = originalWidth / sampling
        let height = originalHeight / sampling
        guard CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixels) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixels)
        var values: [Float] = []
        values.reserveCapacity(width * height)
        for y in 0..<height {
            let row = base.advanced(by: y * sampling * bytesPerRow)
            if format == kCVPixelFormatType_OneComponent16Half {
                let samples = row.assumingMemoryBound(to: UInt16.self)
                for x in 0..<width { values.append(Float(Float16(bitPattern: samples[x * sampling]))) }
            } else {
                let samples = row.assumingMemoryBound(to: Float.self)
                for x in 0..<width { values.append(samples[x * sampling]) }
            }
        }

        let percentiles = stride(from: 0, to: values.count, by: 5).map { values[$0] }.filter(\.isFinite).sorted()
        guard percentiles.count > 4 else { return nil }
        let low = percentiles[percentiles.count / 30]
        let high = percentiles[percentiles.count - 1 - percentiles.count / 30]
        guard high - low > max(0.00001, abs(high) * 0.0002) else { return nil }
        let grayscale = values.map { value -> UInt8 in
            guard value.isFinite else { return 0 }
            return UInt8(min(1, max(0, (value - low) / (high - low))) * 255)
        }
        guard let data = CGDataProvider(data: Data(grayscale) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(),
                       provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

actor JourneyDepth {
    static let shared = JourneyDepth()

    private let modelURL: URL?
    private let cache = NSCache<NSString, CGImage>()
    private var visionModel: VNCoreMLModel?

    init(modelURL: URL? = Bundle.main.url(forResource: "DepthAnythingV2SmallF16P6", withExtension: "mlmodelc")) {
        self.modelURL = modelURL
        cache.totalCostLimit = 3 * 1024 * 1024
        cache.countLimit = 16
    }

    func depth(for photo: JourneyPhoto, source: JourneyImageSource, image: CGImage) async -> CGImage? {
        let key = source.cacheKey as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let embedded: CGImage?
        switch source {
        case .file(let url):
            if photo.id == "27586826",
               let url = Bundle.main.url(forResource: "seceda-depth", withExtension: "png"),
               let sample = CGImageSourceCreateWithURL(url as CFURL, nil) {
                embedded = CGImageSourceCreateImageAtIndex(sample, 0, nil)
            } else {
                let original = CGImageSourceCreateWithURL(url as CFURL, nil)
                embedded = original.flatMap { JourneySpatialMetadata.depthMap(in: $0) }
            }
        case .photos(let id, _):
            if (photo.hasDepth == true || photo.hasSpatial == true),
               let photoData = await SystemPhotoImages.imageData(id: id),
               let original = CGImageSourceCreateWithData(photoData.data as CFData, nil) {
                embedded = JourneySpatialMetadata.depthMap(in: original, orientation: photoData.orientation)
            } else {
                embedded = nil
            }
        }
        guard !Task.isCancelled, let map = embedded ?? estimate(image) else { return nil }
        cache.setObject(map, forKey: key, cost: map.height * map.bytesPerRow)
        return map
    }

    func prepare() {
        if visionModel == nil, let modelURL,
           let model = try? MLModel(contentsOf: modelURL, configuration: MLModelConfiguration()) {
            visionModel = try? VNCoreMLModel(for: model)
        }
    }

    private func estimate(_ photo: CGImage) -> CGImage? {
        prepare()
        guard let visionModel else { return nil }
        let inference = VNCoreMLRequest(model: visionModel)
        inference.imageCropAndScaleOption = .scaleFill
        let handler = VNImageRequestHandler(cgImage: photo)
        guard (try? handler.perform([inference])) != nil,
              let result = inference.results?.first as? VNPixelBufferObservation else { return nil }
        return JourneySpatialMetadata.normalizedMap(result.pixelBuffer)
    }
}

nonisolated struct JourneyCloudSample: Sendable {
    let position: SIMD3<Double>
    let normal: SIMD3<Float>
    let edgeConfidence: Float
    let rgb: SIMD3<UInt8>

    /// Full AI / embedded-depth point cloud builder (Apple CoreML DepthAnythingV2 & AVDepthData).
    /// Applies a 3x3 color-guided bilateral depth snap (inspired by Apple Depth Pro / SHARP) to anchor
    /// depth discontinuities onto sharp RGB edges, computes 3D surface normals for subtle gallery relighting,
    /// and prunes extreme mid-air "flying pixels" along steep depth cliffs.
    static func build(photo: CGImage, depth: CGImage, maxSide: Int = 112) -> [Self] {
        let factor = Double(maxSide) / Double(max(photo.width, photo.height))
        let width = max(24, Int(Double(photo.width) * factor))
        let height = max(24, Int(Double(photo.height) * factor))
        let count = width * height
        var colors = [UInt8](repeating: 0, count: count * 4)
        var rawDepths = [UInt8](repeating: 0, count: count)
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let sampled = colors.withUnsafeMutableBytes { colorBytes in
            rawDepths.withUnsafeMutableBytes { depthBytes in
                guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                      let rgb = CGContext(data: colorBytes.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                      let gray = CGContext(data: depthBytes.baseAddress, width: width, height: height,
                                           bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                           bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
                rgb.draw(photo, in: bounds)
                gray.draw(depth, in: bounds)
                return true
            }
        }
        guard sampled else { return [] }

        // Pass 1: Color-guided 3x3 bilateral depth snap (sharpens object silhouettes onto true RGB edges)
        var depthF = [Float](repeating: 0, count: count)
        for i in 0..<count {
            depthF[i] = Float(rawDepths[i]) / 255.0
        }

        var refined = depthF
        let invColorSigmaSq: Float = 1.0 / (0.11 * 0.11)
        let invDepthSigmaSq: Float = 1.0 / (0.16 * 0.16)

        for y in 1..<(height - 1) {
            let row = y * width
            for x in 1..<(width - 1) {
                let idx = row + x
                let c0 = idx * 4
                let r0 = Float(colors[c0]) / 255.0
                let g0 = Float(colors[c0 + 1]) / 255.0
                let b0 = Float(colors[c0 + 2]) / 255.0
                let d0 = depthF[idx]

                var sumW: Float = 1.25
                var sumD: Float = d0 * 1.25

                for dy in -1...1 {
                    let nRow = (y + dy) * width
                    for dx in -1...1 {
                        if dx == 0 && dy == 0 { continue }
                        let nIdx = nRow + (x + dx)
                        let nc = nIdx * 4
                        let dr = Float(colors[nc]) / 255.0 - r0
                        let dg = Float(colors[nc + 1]) / 255.0 - g0
                        let db = Float(colors[nc + 2]) / 255.0 - b0
                        let colorDistSq = dr * dr + dg * dg + db * db
                        let dd = depthF[nIdx] - d0
                        let spatial: Float = (dx == 0 || dy == 0) ? 0.85 : 0.55
                        let w = spatial * exp(-colorDistSq * invColorSigmaSq - dd * dd * invDepthSigmaSq)
                        sumW += w
                        sumD += depthF[nIdx] * w
                    }
                }
                refined[idx] = sumD / sumW
            }
        }

        // Pass 2: Compute 3D surface normals + detect & prune flying pixels on steep depth cliffs
        let invW = 1.0 / Double(width)
        let invH = 1.0 / Double(height)
        let normalScale: Float = 2.6

        var result: [Self] = []
        result.reserveCapacity(count)

        for y in 0..<height {
            let ym = max(0, y - 1)
            let yp = min(height - 1, y + 1)
            let row = y * width
            for x in 0..<width {
                let idx = row + x
                let c = idx * 4
                guard colors[c + 3] > 8 else { continue }

                let xm = max(0, x - 1)
                let xp = min(width - 1, x + 1)
                let dC = refined[idx]
                let dL = refined[row + xm]
                let dR = refined[row + xp]
                let dU = refined[ym * width + x]
                let dD = refined[yp * width + x]

                // Local depth discontinuity (flying-pixel detector)
                let gx = dR - dL
                let gy = dD - dU
                let maxJump = max(max(abs(dR - dC), abs(dL - dC)), max(abs(dD - dC), abs(dU - dC)))

                // Prune severe mid-air interpolated cliff outliers that cause orbit tearing
                let isMidAirCliff = maxJump > 0.19 && ((dC > min(dL, dR) + 0.04 && dC < max(dL, dR) - 0.04)
                                                       || (dC > min(dU, dD) + 0.04 && dC < max(dU, dD) - 0.04))
                if isMidAirCliff { continue }

                let edgeConfidence = max(0.32, min(1.0, 1.0 - max(0.0, maxJump - 0.075) * 4.2))
                let rawNormal = SIMD3<Float>(-gx * normalScale, gy * normalScale, 1.0)
                let normal = simd_normalize(rawNormal)

                result.append(Self(
                    position: SIMD3((Double(x) + 0.5) * invW - 0.5,
                                    (Double(y) + 0.5) * invH - 0.5,
                                    Double(dC) - 0.5),
                    normal: normal,
                    edgeConfidence: edgeConfidence,
                    rgb: SIMD3(colors[c], colors[c + 1], colors[c + 2])
                ))
            }
        }
        return result
    }

    /// Ultra-fast initial perceptual point cloud (no ML wait) so the 2D->3D explosion starts immediately
    /// while Apple CoreML DepthAnythingV2 refines true stereoscopic depth progressively in the background.
    static func buildQuick(photo: CGImage, maxSide: Int = 88) -> [Self] {
        let factor = Double(maxSide) / Double(max(photo.width, photo.height))
        let width = max(22, Int(Double(photo.width) * factor))
        let height = max(22, Int(Double(photo.height) * factor))
        var colors = [UInt8](repeating: 0, count: width * height * 4)
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let sampled = colors.withUnsafeMutableBytes { colorBytes in
            guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let rgb = CGContext(data: colorBytes.baseAddress, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            rgb.draw(photo, in: bounds)
            return true
        }
        guard sampled else { return [] }
        var result: [Self] = []
        result.reserveCapacity(width * height)
        for index in 0..<(width * height) {
            let color = index * 4
            guard colors[color + 3] > 8 else { continue }
            let nx = (Double(index % width) + 0.5) / Double(width) - 0.5
            let ny = (Double(index / width) + 0.5) / Double(height) - 0.5
            let r = Double(colors[color]) / 255.0
            let g = Double(colors[color + 1]) / 255.0
            let b = Double(colors[color + 2]) / 255.0
            let luma = 0.299 * r + 0.587 * g + 0.114 * b
            let radial = max(0, 1.0 - (nx * nx + ny * ny) * 2.2)
            let depth = max(-0.5, min(0.5, (ny * 0.42 + radial * 0.22 + (luma - 0.5) * 0.28)))
            result.append(Self(
                position: SIMD3(nx, ny, depth),
                normal: SIMD3(0, 0, 1),
                edgeConfidence: 1.0,
                rgb: SIMD3(colors[color], colors[color + 1], colors[color + 2])
            ))
        }
        return result
    }
}
