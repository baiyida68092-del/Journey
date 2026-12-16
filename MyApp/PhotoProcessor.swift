import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum PhotoPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto = "auto"
    case warm = "warm"
    case film = "film"
    case mono = "mono"

    var id: Self { self }

    var title: String {
        switch self {
        case .auto: "自然"
        case .warm: "暖调"
        case .film: "负片"
        case .mono: "黑白"
        }
    }
}

/// Non-destructive darkroom edit recipe matching Journey V0.8 `baseRecipe`.
nonisolated struct PhotoRecipe: Codable, Equatable, Hashable, Sendable {
    var preset: PhotoPreset = .auto
    var exposure: Double = 0      // -100...100 (-1.00 EV ... +1.00 EV)
    var highlights: Double = 0    // -100...100
    var shadows: Double = 0       // -100...100
    var hdr: Double = 40          // 0...100 (%)
    private var storedLookStrength: Double?

    static let `default` = PhotoRecipe()

    init(
        preset: PhotoPreset = .auto,
        exposure: Double = 0,
        highlights: Double = 0,
        shadows: Double = 0,
        hdr: Double = 40,
        lookStrength: Double = 100
    ) {
        self.preset = preset
        self.exposure = exposure
        self.highlights = highlights
        self.shadows = shadows
        self.hdr = hdr
        self.lookStrength = lookStrength
    }

    var lookStrength: Double {
        get { storedLookStrength ?? 100 }
        set {
            let percent = min(100, max(0, newValue.rounded()))
            storedLookStrength = percent == 100 ? nil : percent
        }
    }

    var isDefault: Bool {
        preset == .auto
            && abs(exposure) < 0.01
            && abs(highlights) < 0.01
            && abs(shadows) < 0.01
            && abs(hdr - 40) < 0.01
    }

    var cacheKey: String {
        "\(preset.rawValue)_\(Int(exposure.rounded()))_\(Int(highlights.rounded()))_\(Int(shadows.rounded()))_\(Int(hdr.rounded()))_\(Int(lookStrength))"
    }

    var summary: String {
        if isDefault { return "自动默认" }
        var parts: [String] = []
        if preset != .auto {
            parts.append(lookStrength == 100 ? preset.title : "\(preset.title) \(Int(lookStrength))%")
        }
        if Int(exposure.rounded()) != 0 { parts.append("曝光 \(Self.formatted(.exposure, value: exposure))") }
        if Int(highlights.rounded()) != 0 { parts.append("高光 \(Self.formatted(.highlights, value: highlights))") }
        if Int(shadows.rounded()) != 0 { parts.append("阴影 \(Self.formatted(.shadows, value: shadows))") }
        if Int(hdr.rounded()) != 40 { parts.append("HDR \(Int(hdr.rounded()))%") }
        return parts.isEmpty ? "手动调整" : EditorialDate.join(parts)
    }

    enum Parameter: String, CaseIterable, Identifiable, Sendable {
        case exposure
        case highlights
        case shadows
        case hdr
        case lookStrength

        var id: Self { self }

        var title: String {
            switch self {
            case .exposure: "曝光"
            case .highlights: "高光"
            case .shadows: "阴影"
            case .hdr: "HDR 强度"
            case .lookStrength: "风格强度"
            }
        }

        var range: ClosedRange<Double> {
            switch self {
            case .exposure, .highlights, .shadows: -100...100
            case .hdr, .lookStrength: 0...100
            }
        }

        var defaultValue: Double {
            switch self {
            case .hdr: 40
            case .lookStrength: 100
            default: 0
            }
        }

        var isBipolar: Bool {
            self != .hdr && self != .lookStrength
        }
    }

    subscript(param: Parameter) -> Double {
        get {
            switch param {
            case .exposure: exposure
            case .highlights: highlights
            case .shadows: shadows
            case .hdr: hdr
            case .lookStrength: lookStrength
            }
        }
        set {
            switch param {
            case .exposure: exposure = newValue
            case .highlights: highlights = newValue
            case .shadows: shadows = newValue
            case .hdr: hdr = newValue
            case .lookStrength: lookStrength = newValue
            }
        }
    }

    static func formatted(_ param: Parameter, value: Double) -> String {
        let rounded = Int(value.rounded())
        switch param {
        case .exposure:
            let ev = value / 100.0
            let sign = ev > 0.004 ? "+" : ""
            return String(format: "%@%.2f EV", sign, ev)
        case .highlights, .shadows:
            return "\(rounded > 0 ? "+" : "")\(rounded)"
        case .hdr, .lookStrength:
            return "\(rounded)%"
        }
    }

    /// Exact V0.8 channel transfer tables + luminance curve points for the Live Tonal Transfer Curve Scope.
    func toneCurveSamples(compareOriginal: Bool = false) -> [Double] {
        let count = 33
        if compareOriginal {
            return (0..<count).map { Double($0) / Double(count - 1) }
        }
        let gain = pow(2.0, exposure / 100.0)
        let warmScale: (Double, Double, Double) = preset == .warm ? (1.14, 1.02, 0.80) : (1.0, 1.0, 1.0)

        return (0..<count).map { idx in
            let x = Double(idx) / Double(count - 1)
            let low = (1.0 - x) * (1.0 - x) * sqrt(x)
            let high = x * x * sqrt(max(0.0, 1.0 - x))
            let base = x * gain
                + (low * shadows / 100.0) * 0.63
                + (high * highlights / 100.0) * 0.64
                + ((hdr - 40.0) / 100.0) * 0.16 * x * x * (1.0 - x) * 3.0

            let r = min(1.0, max(0.0, base * warmScale.0 + (preset == .warm ? 0.022 * (1.0 - x) : 0.0)))
            let g = min(1.0, max(0.0, base * warmScale.1))
            let b = min(1.0, max(0.0, base * warmScale.2))

            var luma = 0.213 * r + 0.715 * g + 0.072 * b
            if hdr > 0 {
                let knee = max(0.0, (luma - 0.56) / 0.44)
                luma += (hdr / 100.0) * pow(knee, 1.75) * 0.25
            }
            return luma
        }
    }

    func hdrScopeLabel(compareOriginal: Bool) -> String {
        if compareOriginal { return "原片基准" }
        if hdr > 0 {
            return String(format: "HDR +%.1f EV", hdr * 0.015)
        }
        return "SDR 基准"
    }
}

nonisolated enum PhotoSource {
    static func thumbnail(at url: URL, limit: Int, hdr: Bool = false) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [
            kCGImageSourceShouldCache: false
        ] as CFDictionary) else { return nil }

        var options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: limit,
        ]
        if hdr { options[kCGImageSourceDecodeRequest] = kCGImageSourceDecodeToHDR }
        var embedded: CGImage?
        if let identifier = CGImageSourceGetType(source) as String?,
           UTType(identifier)?.conforms(to: .rawImage) == true {
            embedded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            if let embedded, max(embedded.width, embedded.height) >= limit {
                return embedded
            }
        }
        options[kCGImageSourceCreateThumbnailFromImageAlways] = true
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) ?? embedded
    }

    static func developmentImage(at url: URL, hdr: Bool = false) -> CIImage? {
        if let image = rawFilter(at: url)?.outputImage {
            return image
        }
        return CIImage(contentsOf: url, options: [.applyOrientationProperty: true, .expandToHDR: hdr])
    }

    static func orientedThumbnail(_ image: CIImage, orientation: CGImagePropertyOrientation, in context: CIContext) -> CGImage? {
        let display = image.oriented(orientation)
        let headroom = image.contentHeadroom
        guard headroom > 1.015, let colorSpace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3) else {
            return context.createCGImage(display, from: display.extent)
        }
        guard let raster = context.createCGImage(display, from: display.extent, format: .RGBAh, colorSpace: colorSpace) else {
            return nil
        }
        return CGImageCreateCopyWithContentHeadroom(headroom, raster) ?? raster
    }

    static func rawFilter(at url: URL) -> CIRAWFilter? {
        guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .rawImage) else { return nil }
        return CIRAWFilter(imageURL: url)
    }
}

nonisolated struct JourneyCoverPhoto: Sendable {
    let image: CGImage
    let tone: SIMD3<Double>?
}

/// Shared GPU-backed Core Image processor for real-time non-destructive Darkroom grading,
/// Adaptive HDR highlight expansion (ITU-R BT.2446-1 Method B), and HDR HEIC / JPEG export.
actor PhotoProcessor {
    static let shared = PhotoProcessor()

    private let context: CIContext
    private let sourceCache = NSCache<NSString, CGImage>()
    private let renderCache = NSCache<NSString, CGImage>()
    private let linearP3: CGColorSpace
    private let sRGB: CGColorSpace
    private let highlightKernel: CIColorKernel?

    init(highlightLibrary: URL? = Bundle.main.url(forResource: "default", withExtension: "metallib")) {
        let p3 = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3) ?? CGColorSpaceCreateDeviceRGB()
        linearP3 = p3
        sRGB = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        if let highlightLibrary, let data = try? Data(contentsOf: highlightLibrary) {
            highlightKernel = try? CIColorKernel(functionName: "journeyHighlightExpansion", fromMetalLibraryData: data)
        } else {
            highlightKernel = nil
        }
        context = CIContext(options: [
            .workingColorSpace: p3,
            .workingFormat: CIFormat.RGBAh,
            .cacheIntermediates: true,
        ])
        sourceCache.totalCostLimit = 48 * 1024 * 1024
        renderCache.totalCostLimit = 48 * 1024 * 1024
    }

    func render(
        source: JourneyImageSource,
        recipe: PhotoRecipe,
        limit: Int,
        allowHDR: Bool,
        allowNetwork: Bool = true
    ) async -> CGImage? {
        if case .file(let url) = source {
            return render(url: url, recipe: recipe, limit: limit, allowHDR: allowHDR)
        }
        guard case .photos(let id, _) = source, !Task.isCancelled else { return nil }
        let key = renderKey(source: source, recipe: recipe, limit: limit, allowHDR: allowHDR)
        if let cached = renderCache.object(forKey: key) { return cached }

        let hdr = allowHDR && recipe.hdr > 0
        let sourceKey = "\(source.cacheKey)#\(limit)#\(hdr)" as NSString
        let base: CGImage
        if let cached = sourceCache.object(forKey: sourceKey) {
            base = cached
        } else {
            guard let loaded = await SystemPhotoImages.thumbnail(id: id, limit: limit, allowNetwork: allowNetwork, hdr: hdr),
                  !Task.isCancelled else { return nil }
            sourceCache.setObject(loaded, forKey: sourceKey, cost: loaded.bytesPerRow * loaded.height)
            base = loaded
        }
        return finishRender(base, recipe: recipe, allowHDR: allowHDR, cacheKey: key)
    }

    func journeyCover(source: JourneyImageSource, recipe: PhotoRecipe, allowHDR: Bool, limit: Int) async -> JourneyCoverPhoto? {
        guard let image = await render(source: source, recipe: recipe, limit: limit, allowHDR: allowHDR),
              !Task.isCancelled else { return nil }
        return JourneyCoverPhoto(image: image, tone: coverTone(from: image))
    }

    private func coverTone(from photo: CGImage) -> SIMD3<Double>? {
        let image = CIImage(cgImage: photo)
        let lowerBand = CGRect(x: image.extent.width * 0.08, y: 0,
                               width: image.extent.width * 0.84, height: image.extent.height * 0.45)
        let filter = CIFilter.areaAverage()
        filter.inputImage = image
        filter.extent = lowerBand
        guard let sample = filter.outputImage else { return nil }

        var rgba = [UInt8](repeating: 0, count: 4)
        rgba.withUnsafeMutableBytes { buffer in
            guard let address = buffer.baseAddress else { return }
            context.render(sample, toBitmap: address, rowBytes: 4, bounds: sample.extent,
                           format: .RGBA8, colorSpace: sRGB)
        }
        guard rgba[3] > 32 else { return nil }
        let channels = rgba.prefix(3).map { Double($0) / Double(rgba[3]) }
        let midpoint = channels.reduce(0, +) / 3
        let color = channels.map { min(1, max(0, midpoint + ($0 - midpoint) * 1.38)) }
        let peak = color.max() ?? 0
        let scale = min(1.45, 0.33 / max(peak, 0.01))
        return SIMD3(color[0] * scale, color[1] * scale, color[2] * scale)
    }

    /// Loads and grades an archived photo with optional Adaptive HDR highlight expansion.
    func render(url: URL, recipe: PhotoRecipe, limit: Int, allowHDR: Bool) -> CGImage? {
        let key = renderKey(source: .file(url), recipe: recipe, limit: limit, allowHDR: allowHDR)
        if let cached = renderCache.object(forKey: key) { return cached }
        guard !Task.isCancelled, let base = sourceImage(at: url, limit: limit, hdr: allowHDR && recipe.hdr > 0) else { return nil }
        return finishRender(base, recipe: recipe, allowHDR: allowHDR, cacheKey: key)
    }

    private func renderKey(
        source: JourneyImageSource, recipe: PhotoRecipe, limit: Int, allowHDR: Bool
    ) -> NSString {
        "\(source.cacheKey)#\(limit)#\(recipe.cacheKey)#\(allowHDR)" as NSString
    }

    private func finishRender(
        _ baseCG: CGImage, recipe: PhotoRecipe, allowHDR: Bool, cacheKey: NSString
    ) -> CGImage? {
        let hdr = allowHDR && recipe.hdr > 0
        // An unedited native HDR image already carries the original headroom.
        if recipe.isDefault && (!hdr || baseCG.contentHeadroom > 1.01) {
            return baseCG
        }

        let input = CIImage(cgImage: baseCG)
        let graded = apply(recipe: recipe, to: input, allowHDR: hdr)
        let outputCG = displayImage(graded, hdr: hdr)

        if let outputCG {
            renderCache.setObject(outputCG, forKey: cacheKey, cost: outputCG.bytesPerRow * outputCG.height)
        }
        return outputCG
    }

    private func displayImage(_ image: CIImage, hdr: Bool) -> CGImage? {
        guard let raster = context.createCGImage(image, from: image.extent,
                                                  format: hdr ? .RGBAh : .RGBA8,
                                                  colorSpace: hdr ? linearP3 : sRGB) else { return nil }
        guard hdr else { return raster }
        let headroom = raster.calculatedContentHeadroom
        guard headroom.isFinite, headroom > 1.015 else { return raster }
        return CGImageCreateCopyWithContentHeadroom(headroom, raster) ?? raster
    }

    private func sourceImage(at url: URL, limit: Int, hdr: Bool) -> CGImage? {
        let key = "\(url.path)#\(limit)#\(hdr)" as NSString
        if let cached = sourceCache.object(forKey: key) { return cached }

        var decoded: CGImage?
        if limit > 640, let raw = PhotoSource.rawFilter(at: url) {
            let size = raw.nativeSize
            let longestSide = max(size.width, size.height)
            if longestSide.isFinite && longestSide > 0 {
                raw.scaleFactor = Float(min(1, CGFloat(limit) / longestSide))
                if let image = raw.outputImage, !Task.isCancelled {
                    decoded = context.createCGImage(image, from: image.extent, format: .RGBAh, colorSpace: linearP3)
                }
            }
        }
        guard !Task.isCancelled,
              let image = decoded ?? PhotoSource.thumbnail(at: url, limit: limit, hdr: hdr) else { return nil }
        sourceCache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }

    /// Applies V0.8 / PRD V0.2 Core Image recipe (`CIExposureAdjust`, `CIHighlightShadowAdjust`,
    /// `CITemperatureAndTint`, `CIColorControls`, and inverse tone-map HDR headroom boost).
    private func apply(recipe: PhotoRecipe, to image: CIImage, allowHDR: Bool) -> CIImage {
        var current = image

        // 1. Exposure (-1.00 EV ... +1.00 EV)
        if abs(recipe.exposure) > 0.01 {
            let filter = CIFilter.exposureAdjust()
            filter.inputImage = current
            filter.ev = Float(recipe.exposure / 100.0)
            if let out = filter.outputImage { current = out }
        }

        // 2. Highlights & Shadows
        if abs(recipe.highlights) > 0.01 || abs(recipe.shadows) > 0.01 {
            let filter = CIFilter.highlightShadowAdjust()
            filter.inputImage = current
            // Core Image highlightAmount: 1.0 is neutral, lower recovers highlights; map -100...100 smoothly.
            filter.highlightAmount = Float(max(0.15, min(1.85, 1.0 + recipe.highlights / 135.0)))
            // Core Image shadowAmount: 0 is neutral, positive lifts shadows, negative deepens shadows.
            filter.shadowAmount = Float(max(-0.85, min(0.95, recipe.shadows / 120.0)))
            if let out = filter.outputImage { current = out }
        }

        current = applyLook(recipe, to: current)

        // Keep native headroom at the default setting. An explicit adjustment affects only highlights.
        if allowHDR && recipe.hdr > 0 {
            let amount = min(100, recipe.hdr)
            let hasNativeHDR = image.contentHeadroom > 1.015
            let nativeScale: Float = hasNativeHDR ? Float(amount / PhotoRecipe.default.hdr) : 1
            if !hasNativeHDR || nativeScale != 1 {
                let expansion: Float = hasNativeHDR ? 0 : Float(amount / 100)
                current = highlightKernel?.apply(extent: image.extent, arguments: [current, expansion, nativeScale]) ?? current
            }
        } else if abs(recipe.hdr - 40) > 0.5 {
            // SDR subtle micro-contrast feedback when adjusting HDR slider on SDR preview
            let delta = Float((recipe.hdr - 40.0) / 100.0)
            let controls = CIFilter.colorControls()
            controls.inputImage = current
            controls.contrast = 1.0 + delta * 0.12
            if let out = controls.outputImage { current = out }
        }

        return current.cropped(to: image.extent)
    }

    private func applyLook(_ recipe: PhotoRecipe, to image: CIImage) -> CIImage {
        guard recipe.preset != .auto, recipe.lookStrength > 0 else { return image }
        let controls = CIFilter.colorControls()
        controls.inputImage = image

        switch recipe.preset {
        case .auto:
            return image
        case .warm:
            let temperature = CIFilter.temperatureAndTint()
            temperature.inputImage = image
            temperature.neutral = CIVector(x: 6500, y: 0)
            temperature.targetNeutral = CIVector(x: 5450, y: 12)
            controls.inputImage = temperature.outputImage ?? image
            controls.saturation = 1.14
        case .film:
            let curve = CIFilter.toneCurve()
            curve.inputImage = image
            curve.point0 = CGPoint(x: 0, y: 0.025)
            curve.point1 = CGPoint(x: 0.25, y: 0.23)
            curve.point2 = CGPoint(x: 0.50, y: 0.52)
            curve.point3 = CGPoint(x: 0.75, y: 0.80)
            curve.point4 = CGPoint(x: 1, y: 0.97)
            controls.inputImage = curve.outputImage ?? image
            controls.saturation = 0.84
        case .mono:
            controls.saturation = 0
            controls.contrast = 1.05
        }

        guard let styled = controls.outputImage else { return image }
        guard recipe.lookStrength < 100 else { return styled }
        let blend = CIFilter.dissolveTransition()
        blend.inputImage = image
        blend.targetImage = styled
        blend.time = Float(recipe.lookStrength / 100)
        return blend.outputImage ?? image
    }

    private func developmentImage(for source: JourneyImageSource, hdr: Bool = false) async -> CIImage? {
        switch source {
        case .file(let url):
            return PhotoSource.developmentImage(at: url, hdr: hdr)
        case .photos(let id, _):
            guard let asset = await SystemPhotoImages.imageData(id: id), !Task.isCancelled else { return nil }
            return CIImage(data: asset.data, options: [.expandToHDR: hdr])?.oriented(asset.orientation)
        }
    }

    /// Exports a full-resolution sRGB JPEG with the applied recipe.
    func exportJPEG(source: JourneyImageSource, recipe: PhotoRecipe) async -> Data? {
        guard let input = await developmentImage(for: source) else { return nil }
        let graded = apply(recipe: recipe, to: input, allowHDR: false)
        return context.jpegRepresentation(
            of: graded,
            colorSpace: sRGB,
            options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.92]
        )
    }

    /// Exports an Adaptive HDR HEIC with embedded ISO gain map (PRD V0.2 `.hdrImage`).
    func exportHDRHEIC(source: JourneyImageSource, recipe: PhotoRecipe) async -> Data? {
        guard let input = await developmentImage(for: source) else { return nil }
        let sdrImage = apply(recipe: recipe, to: input, allowHDR: false)
        let native = await developmentImage(for: source, hdr: true) ?? input
        let gradedHDR = apply(recipe: recipe, to: native, allowHDR: true)
        guard let raster = displayImage(gradedHDR, hdr: true), raster.contentHeadroom > 1.015 else { return nil }
        let hdrImage = gradedHDR.settingContentHeadroom(raster.contentHeadroom)
        return context.heifRepresentation(
            of: sdrImage,
            format: .RGBA8,
            colorSpace: sRGB,
            options: [
                .hdrImage: hdrImage,
                kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.90,
            ]
        )
    }

    /// Extracts 5 representative hex colors from an imported image (matching V0.8 `prepFile` 5×1 sampler).
    nonisolated static func extractDominantColors(from url: URL) -> [String] {
        guard let cg = PhotoSource.thumbnail(at: url, limit: 64) else { return [] }
        let sRGB = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        var pixels = [UInt8](repeating: 0, count: 5 * 4)
        let drewImage = pixels.withUnsafeMutableBytes { bytes in
            guard let bitmap = CGContext(
                data: bytes.baseAddress, width: 5, height: 1, bitsPerComponent: 8,
                bytesPerRow: 5 * 4, space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            bitmap.interpolationQuality = .medium
            bitmap.draw(cg, in: CGRect(x: 0, y: 0, width: 5, height: 1))
            return true
        }
        guard drewImage else { return [] }

        return (0..<5).map { idx in
            let r = pixels[idx * 4]
            let g = pixels[idx * 4 + 1]
            let b = pixels[idx * 4 + 2]
            return String(format: "#%02x%02x%02x", r, g, b)
        }
    }

    /// Computes a real 40-bin normalized luminance histogram (0...1) from the graded image.
    func luminanceHistogram(source: JourneyImageSource, recipe: PhotoRecipe, bins: Int = 40) async -> [Double] {
        guard bins > 4,
              let cg = await render(source: source, recipe: recipe, limit: 240, allowHDR: false)
        else { return Array(repeating: 0.15, count: max(8, bins)) }

        let w = min(120, cg.width)
        let h = min(90, cg.height)
        guard w > 2, h > 2 else { return Array(repeating: 0.15, count: bins) }

        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let bitmap = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: sRGB,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return Array(repeating: 0.15, count: bins) }

        bitmap.interpolationQuality = .low
        bitmap.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        var counts = [Double](repeating: 0, count: bins)
        let total = w * h
        for i in 0..<total {
            let r = Double(pixels[i * 4]) / 255.0
            let g = Double(pixels[i * 4 + 1]) / 255.0
            let b = Double(pixels[i * 4 + 2]) / 255.0
            let luma = max(0.0, min(0.9999, 0.2126 * r + 0.7152 * g + 0.0722 * b))
            let idx = Int(luma * Double(bins))
            counts[idx] += 1.0
        }

        // Light 3-tap smoothing + log compression so shadow/highlight distribution reads cleanly
        var smoothed = [Double](repeating: 0, count: bins)
        for i in 0..<bins {
            let prev = counts[max(0, i - 1)]
            let cur = counts[i]
            let next = counts[min(bins - 1, i + 1)]
            smoothed[i] = log1p((prev * 0.22 + cur * 0.56 + next * 0.22))
        }
        let peak = max(0.001, smoothed.max() ?? 1.0)
        return smoothed.map { max(0.04, $0 / peak) }
    }
}
