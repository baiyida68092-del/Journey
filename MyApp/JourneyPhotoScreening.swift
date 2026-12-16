import CoreGraphics
import Foundation
import Vision

nonisolated enum JourneyPhotoScreening {
    enum Verdict: String, Codable, Sendable { case photo, utility }
    struct Assessment: Sendable {
        let verdict: Verdict
        let visual: JourneyVisualEvidence?

        static let utility = Self(verdict: .utility, visual: nil)
    }

    private static let utilityNames = [
        "screenshot", "screen shot", "screen-shot", "screen_shot", "screen capture", "screen recording",
        "截屏", "截图", "屏幕截图", "螢幕快照", "螢幕截圖", "截圖", "スクリーンショット",
        "qrcode", "qr code", "qr_code", "qr-code", "二维码", "二維碼",
        "webpage", "web page", "saved-web", "saved_web", "saved web", "网页", "網頁"
    ]
    private static let cameraNames = [
        ("IMG", #"^IMG_?E?[0-9]{3,}(?:[_. -].*)?$"#),
        ("PXL", #"^PXL_[0-9]{8}_[0-9]{5,}(?:[_. -].*)?$"#),
        ("DSC", #"^DSCN?_?[0-9]{3,}(?:[_. -].*)?$"#),
        ("DSF", #"^(?:DSCF|_DSF)[0-9]{3,}(?:[_. -].*)?$"#),
        ("DJI", #"^DJI_[0-9]{3,}(?:[_. -].*)?$"#),
        ("RIC", #"^R[0-9]{6,}(?:[_. -].*)?$"#),
        ("CAM", #"^[MP][0-9]{7}(?:[_. -].*)?$"#),
    ].compactMap { name, pattern in
        (try? NSRegularExpression(pattern: pattern)).map { (name, $0) }
    }
    private static let photographicFormats = [
        "JPG", "JPEG", "HEIC", "HEIF", "DNG", "TIFF", "TIF", "RAW",
        "ARW", "NEF", "RAF", "CR2", "CR3", "RW2", "ORF",
    ]

    /// Cheap evidence before opening any image data. Unknown saved images do not seed an event.
    static func candidate(_ source: JourneyPhoto) -> JourneyPhoto? {
        guard source.isScreenshot != true, source.capturedTimestamp?.isFinite == true,
              let day = source.capturedDay, !day.isEmpty else { return nil }
        let name = source.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let filename = name.lowercased()
        guard !utilityNames.contains(where: { filename.hasPrefix($0) }) else { return nil }

        let isCameraAsset = source.hasCameraCaptureMetadata == true || source.isLivePhoto == true
            || source.hasSpatial == true
        if let width = source.width, let height = source.height, width > 0, !isCameraAsset,
           Double(height) / Double(width) >= 3.2 { return nil }
        let family = cameraFamily(name)
        let format = source.format?.uppercased()
        let isCameraFile = family != nil && (format.map(photographicFormats.contains) ?? true)
        var photo = source
        if photo.lat == 0 && photo.lon == 0 {
            photo.lat = nil
            photo.lon = nil
        }
        guard photo.hasValidCoordinate || isCameraAsset || isCameraFile else { return nil }
        photo.sourceKey = isCameraFile ? family : (isCameraAsset ? "Camera" : nil)
        photo.assignedJourneyID = nil
        return photo
    }

    static func qualifyingGroups(from photos: [JourneyPhoto], around familiar: JourneyPhoto? = nil,
                                 preliminary: Bool = false, favorites: Set<String> = []) -> [[JourneyPhoto]] {
        JourneyExperience.groups(from: photos, around: familiar, preliminary: preliminary, favorites: favorites)
    }

    @concurrent static func assess(_ image: CGImage, photo: JourneyPhoto) async -> Assessment? {
        guard !Task.isCancelled else { return nil }
        let handler = VNImageRequestHandler(cgImage: image)
        let barcodes = VNDetectBarcodesRequest()
        let supported = (try? barcodes.supportedSymbologies()) ?? [.qr]
        barcodes.symbologies = [.qr, .microQR].filter(supported.contains)
        // If Vision is temporarily unavailable, leave the candidate for a later scan.
        guard (try? handler.perform([barcodes])) != nil else { return nil }
        let codes = barcodes.results?.map(\.boundingBox) ?? []
        if codes.contains(where: isDominantCode) || (!codes.isEmpty && isMostlyPlain(image)) { return .utility }

        let cameraEvidence = photo.sourceKey != nil && photo.hasValidCoordinate
        let aesthetics = try? await CalculateImageAestheticsScoresRequest().perform(on: image)
        let utility = aesthetics?.isUtility == true
        guard !Task.isCancelled else { return nil }
        let likelyDigitalFile = ["PNG", "GIF", "WEBP"].contains(photo.format?.uppercased() ?? "")
        // Aesthetics is a reason to inspect text more closely, not to reject an ordinary photo.
        if aesthetics == nil || utility || !codes.isEmpty || likelyDigitalFile || !cameraEvidence {
            let text = VNRecognizeTextRequest()
            text.recognitionLevel = .fast
            if let languages = try? text.supportedRecognitionLanguages() {
                let selected = ["zh-Hans", "en-US"].filter(languages.contains)
                if !selected.isEmpty { text.recognitionLanguages = selected }
            }
            text.minimumTextHeight = 0.014
            text.usesLanguageCorrection = false
            guard (try? handler.perform([text])) != nil else { return nil }
            if isDocument(text.results ?? [], utility: utility || likelyDigitalFile, nearbyCode: !codes.isEmpty) {
                return .utility
            }
        }
        let classification = VNClassifyImageRequest()
        try? handler.perform([classification])
        let labels = labels(from: classification)
        let scene = detectedScene(labels)
        let (hash, brightness) = fingerprint(image)
        return Assessment(verdict: .photo, visual: JourneyVisualEvidence(
            quality: aesthetics?.overallScore, scene: scene, fingerprint: hash, brightness: brightness,
            subject: labels.isEmpty ? nil : JourneySubject.detect(labels)
        ))
    }

    private static func labels(from request: VNClassifyImageRequest) -> [String: Float] {
        Dictionary((request.results ?? []).prefix(18).map { ($0.identifier, $0.confidence) }, uniquingKeysWith: max)
    }

    // Older archives have no subject. Only inspect the cover, and never request an iCloud download.
    @concurrent static func coverSubject(_ source: JourneyImageSource) async -> JourneySubject? {
        let image: CGImage?
        switch source {
        case .file(let url): image = PhotoSource.thumbnail(at: url, limit: 384)
        case .photos(let id, _): image = await SystemPhotoImages.thumbnail(id: id, limit: 384, allowNetwork: false)
        }
        guard let image, !Task.isCancelled else { return nil }
        let request = VNClassifyImageRequest()
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil else { return nil }
        let labels = labels(from: request)
        return labels.isEmpty ? nil : JourneySubject.detect(labels)
    }

    private static func detectedScene(_ labels: [String: Float]) -> JourneyScene? {
        func has(_ names: [String], above threshold: Float) -> Bool {
            names.contains { labels[$0, default: 0] >= threshold }
        }
        if has(["museum", "art_gallery", "art_museum"], above: 0.28)
            || (has(["art"], above: 0.56) && has(["painting", "sculpture", "artwork", "frame"], above: 0.34)) {
            return .art
        }
        if has(["street", "alley", "sidewalk", "city", "urban_area", "building", "skyscraper", "architecture"], above: 0.39) {
            return .street
        }
        if has(["mountain", "coast", "beach", "ocean", "forest", "landscape", "lake", "meadow"], above: 0.45) {
            return .landscape
        }
        if has(["food", "meal", "dish", "interior_room", "people", "flower"], above: 0.57) { return .detail }
        return nil
    }

    private static func fingerprint(_ image: CGImage) -> (UInt64?, UInt8?) {
        let w = 9
        let h = 8
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return (nil, nil) }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        let rectangle = CGRect(x: 0, y: 0, width: w, height: h)
        context.fill(rectangle)
        context.draw(image, in: rectangle)
        var hash: UInt64 = 0
        var sum = 0
        for row in 0..<h {
            for column in 0..<w {
                let pixel = row * w + column
                sum += Int(bytes[pixel])
                if column + 1 < w {
                    hash = (hash << 1) | (bytes[pixel] > bytes[pixel + 1] ? 1 : 0)
                }
            }
        }
        return (hash, UInt8(sum / (w * h)))
    }

    private static func cameraFamily(_ name: String) -> String? {
        let name = name.uppercased()
        let range = NSRange(name.startIndex..<name.endIndex, in: name)
        return cameraNames.first { $0.1.firstMatch(in: name, range: range) != nil }?.0
    }

    private static func isDominantCode(_ bounds: CGRect) -> Bool {
        let area = bounds.width * bounds.height
        let centered = abs(bounds.midX - 0.5) < 0.24 && abs(bounds.midY - 0.5) < 0.24
        return area >= 0.12 || (centered && area >= 0.055)
    }

    private static func isMostlyPlain(_ image: CGImage) -> Bool {
        let side = 24
        let color = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let sample = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                     bytesPerRow: side * 4, space: color,
                                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let bytes = sample.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        sample.setFillColor(CGColor(gray: 1, alpha: 1))
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        sample.fill(rect)
        sample.draw(image, in: rect)
        var colorCounts: [Int: Int] = [:]
        for index in stride(from: 0, to: side * side * 4, by: 4) {
            let bucket = Int(bytes[index] >> 4) << 8 | Int(bytes[index + 1] >> 4) << 4 | Int(bytes[index + 2] >> 4)
            colorCounts[bucket, default: 0] += 1
        }
        return (colorCounts.values.max() ?? 0) >= side * side * 4 / 5
    }

    private static func isDocument(_ observations: [VNRecognizedTextObservation], utility: Bool,
                                   nearbyCode: Bool) -> Bool {
        let lines = observations.filter { $0.boundingBox.width >= 0.15 }
        let boxes = lines.map(\.boundingBox)
        let coverage = boxes.reduce(0.0) { $0 + $1.width * $1.height }
        let extent = boxes.reduce(CGRect.null) { $0.union($1) }
        let urlInPage = lines.contains { observation in
            guard let text = observation.topCandidates(1).first?.string.lowercased() else { return false }
            return text.contains("https://") || text.contains("http://") || text.contains("www.")
        }
        if urlInPage && lines.count >= 5 && extent.height >= 0.2 { return true }
        if nearbyCode && utility && lines.count >= 5 && coverage >= 0.045 { return true }
        let densePage = lines.count >= 8 && coverage >= 0.085 && extent.height >= 0.38
        if densePage && utility { return true }
        return lines.count >= 12 && coverage >= 0.14 && extent.height >= 0.5
    }
}

nonisolated struct JourneyPhotoScreeningCache: Codable, Sendable {
    struct Entry: Codable, Sendable {
        let modification: Double?
        let verdict: JourneyPhotoScreening.Verdict
        var visual: JourneyVisualEvidence?
        var suppressed: Bool?
    }

    var assessments: [String: Entry] = [:]
    var journeyIDs: [String: String] = [:]

    func verdict(for photo: JourneyPhoto) -> JourneyPhotoScreening.Verdict? {
        let entry = assessments[photo.id]
        return entry?.modification == photo.systemAssetVersion ? entry?.verdict : nil
    }

    func visual(for photo: JourneyPhoto) -> JourneyVisualEvidence? {
        guard let entry = assessments[photo.id], entry.modification == photo.systemAssetVersion else { return nil }
        return entry.visual
    }

    mutating func record(_ result: JourneyPhotoScreening.Assessment, for photo: JourneyPhoto) {
        let suppressed = isSuppressed(photo) ? true : nil
        assessments[photo.id] = Entry(modification: photo.systemAssetVersion, verdict: result.verdict,
                                      visual: result.visual, suppressed: suppressed)
    }

    func isSuppressed(_ photo: JourneyPhoto) -> Bool {
        guard let entry = assessments[photo.id], entry.modification == photo.systemAssetVersion else { return false }
        return entry.suppressed == true
    }

    mutating func setSuppressed(_ suppressed: Bool, for photo: JourneyPhoto) -> Bool {
        guard verdict(for: photo) != nil, isSuppressed(photo) != suppressed else { return false }
        assessments[photo.id]?.suppressed = suppressed ? true : nil
        return true
    }

    private static func file() throws -> URL {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
            .appending(path: "Journey", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "PhotoScreening-v1.json")
    }

    static func load() -> Self {
        guard let url = try? file(), let data = try? Data(contentsOf: url),
              let saved = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return saved
    }

    func save() {
        guard let url = try? Self.file(), let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
