#if os(macOS)
import CoreGraphics
import Foundation

nonisolated struct CoverRequest: Equatable, Sendable {
    struct Plate: Equatable, Sendable {
        let source: JourneyImageSource?
        let recipe: PhotoRecipe
    }
    let words: CoverWords
    let plates: [Plate]
    let experience: JourneyExperience?
    let subject: JourneySubject?
    let preferred: CoverLayout?
    let large: Bool
    let highContrast: Bool

    var cacheKey: NSString {
        let keys = plates.map { ($0.source?.cacheKey ?? "") + "|" + $0.recipe.cacheKey }
        let metadata = [String(words.seed), words.title, words.line, experience?.rawValue ?? "",
                        subject?.rawValue ?? "", preferred?.rawValue ?? "", large ? "L" : "M", highContrast ? "H" : "S"]
        return (metadata + keys).map { "\($0.utf8.count):\($0)" }.joined() as NSString
    }
}

/// All frames use the same top-left 800 × 600 coordinate system. Ink is kept
/// in tight transparent strips so the subject and the type move independently.
nonisolated struct CoverLayer: Sendable {
    enum Role: Sendable { case photograph, headline, imprint }
    let role: Role
    let image: CGImage
    let frame: CGRect
}

nonisolated final class PrintedCover: Sendable {
    let backdrop: CGImage
    let photographs: [CoverLayer]
    let photoOrder: [Int]
    let lettering: [CoverLayer]
    let darkHeadline: Bool
    var byteCount: Int {
        // Cropped photo windows reference the same backdrop provider.
        lettering.reduce(backdrop.bytesPerRow * backdrop.height) { $0 + $1.image.bytesPerRow * $1.image.height }
    }
    let layout: CoverLayout
    let photoIndex: Int?
    let protectsFaces: Bool

    func nextLayout(for request: CoverRequest) -> CoverLayout {
        // Both paper layouts reserve an area for type outside a group portrait.
        if protectsFaces { return layout == .placard ? .spine : .placard }
        let options = CoverLayout.candidates(request.words, photos: request.plates.count)
        let current = options.firstIndex(of: request.preferred ?? layout) ?? 0
        for offset in 1...options.count {
            let next = options[(current + offset) % options.count]
            if next != layout { return next }
        }
        return layout
    }

    init(_ image: CGImage, windows: [CGRect], order: [Int], lettering: [CoverLayer], darkHeadline: Bool, layout: CoverLayout,
         index: Int?, protectsFaces: Bool) {
        self.protectsFaces = protectsFaces
        self.backdrop = image
        self.photoOrder = Array(order.prefix(windows.count))
        self.lettering = lettering
        self.darkHeadline = darkHeadline
        let ratio = CGFloat(image.width) / 800
        self.photographs = windows.compactMap { window in
            let rect = window.applying(CGAffineTransform(scaleX: ratio, y: ratio))
            guard let crop = image.cropping(to: rect.integral) else { return nil }
            return CoverLayer(role: .photograph, image: crop, frame: window)
        }
        self.layout = layout
        photoIndex = index
    }
}

/// Keep the original high dynamic range preview intact. Compute just the
/// small pools of light or shadow needed behind the existing letterforms.
nonisolated struct CoverPreview: Sendable {
    struct Wash: Sendable {
        let bounds: CGRect
        let white: Bool
        let opacity: Double
    }
    let image: CGImage
    let washes: [Wash]

    init(image: CGImage, cover: PrintedCover) {
        self.image = image
        guard let frame = cover.photographs.first?.frame else { washes = []; return }
        let sample = CoverSample(image, faces: [])
        let w = max(frame.width, frame.height * sample.aspect)
        let crop = CGRect(x: frame.midX - w/2, y: frame.midY - w/sample.aspect/2, width: w, height: w/sample.aspect)
        let paper = cover.layout == .spine || cover.layout == .placard
        var regions = [CGRect]()
        for layer in cover.lettering {
            if paper && layer.role == .headline { continue }
            let rect = layer.frame.intersection(frame)
            guard !rect.isEmpty else { continue }
            if let row = regions.firstIndex(where: { $0.insetBy(dx: -16, dy: -18).intersects(rect) }) {
                regions[row] = regions[row].union(rect)
            } else {
                regions.append(rect)
            }
        }
        let white = cover.darkHeadline && !paper
        washes = regions.map { rect in
            let zone = sample.zone(rect, image: crop)
            let brightness = white ? 1 - zone.mean : zone.mean
            let opacity = min(0.66, max(0.08, (brightness - 0.16) * 0.83 + zone.deviation * 1.1 + zone.edge * 0.32))
            return Wash(bounds: rect.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: -155 - rect.width * 0.18, dy: -138 - rect.height * 0.14),
                        white: white, opacity: opacity)
        }
    }
}

extension CoverRequest {
    @MainActor static func make(trip: Journey, edition: JourneyEdition, library: JourneyLibrary,
                                large: Bool, highContrast: Bool, titleOverride: String? = nil) -> Self {
        let title = titleOverride ?? library.title(for: trip)
        let first = edition.frames.first
        let day = first.flatMap { trip.days.indices.contains($0.day) ? trip.days[$0.day] : nil }
        let letter = trip.latin.trimmingCharacters(in: .whitespacesAndNewlines)
        let locality = day.flatMap { Journey.displayPlace($0.place) } ?? Journey.displayPlace(trip.displayRegion)
        let stamp: String
        if !letter.isEmpty, letter != "Local Archive", title == trip.name {
            stamp = letter
        } else if let place = locality, !title.contains(place), place.count <= 10 {
            stamp = place
        } else {
            stamp = ""
        }
        let plates = edition.frames.map {
            Plate(source: $0.photo.imageSource(archiveFolder: library.archiveFolder),
                  recipe: library.recipe(for: $0.id))
        }
        let words = titleOverride == nil && library.customTitles[trip.id] == nil
            ? CoverWords.automatic(title, stamp: stamp, place: locality, id: trip.id)
            : CoverWords(title: title, line: stamp, id: trip.id)
        return Self(words: words, plates: plates,
                    experience: trip.experience, subject: first?.photo.visualEvidence?.subject,
                    preferred: library.coverLayouts[trip.id].flatMap(CoverLayout.init(rawValue:)),
                    large: large, highContrast: highContrast)
    }
}

/// One serial worker for the page. The existing image pipeline owns decoding.
/// Photo windows and ink strips are rendered once, independent of the window theme.
actor JourneyCoverStudio {
    static let shared = JourneyCoverStudio()
    private let prints = NSCache<NSString, PrintedCover>()
    private let analyses = NSCache<NSString, Proof>()
    private final class Proof {
        let sample: CoverSample
        init(_ sample: CoverSample) { self.sample = sample }
    }

    init() {
        prints.totalCostLimit = 32 * 1024 * 1024
        prints.countLimit = 36
        analyses.countLimit = 96
    }

    func preview(_ source: JourneyImageSource, recipe: PhotoRecipe, hdr: Bool, cover: PrintedCover) async -> CoverPreview? {
        guard !Task.isCancelled, let image = await PhotoProcessor.shared.render(
            source: source, recipe: recipe, limit: 800, allowHDR: hdr
        ), !Task.isCancelled else { return nil }
        return CoverPreview(image: image, cover: cover)
    }

    func printCover(_ job: CoverRequest) async -> PrintedCover? {
        guard !Task.isCancelled else { return nil }
        let key = job.cacheKey
        if let cached = prints.object(forKey: key) { return cached }
        let width = job.large ? 1280 : 800
        var hero: CGImage?
        var index: Int?
        var proof: CoverSample?
        for (i, plate) in job.plates.enumerated() {
            guard !Task.isCancelled else { return nil }
            guard let source = plate.source, let image = await PhotoProcessor.shared.render(
                source: source, recipe: plate.recipe, limit: width, allowHDR: false, allowNetwork: i == 0
            ) else { continue }
            guard !Task.isCancelled else { return nil }
            let name = "\(source.cacheKey)|\(plate.recipe.cacheKey)" as NSString
            if let cached = analyses.object(forKey: name) {
                proof = cached.sample
            } else {
                let sample = autoreleasepool { CoverSample(image) }
                guard !Task.isCancelled else { return nil }
                analyses.setObject(Proof(sample), forKey: name)
                proof = sample
            }
            hero = image; index = i
            break
        }
        guard !Task.isCancelled else { return nil }
        let sample = proof ?? CoverSample(nil)
        let layout = CoverLayout.choose(job.words, sample: sample, photoCount: job.plates.count,
                                        experience: job.experience, subject: job.subject, preferred: job.preferred)
        var companions: [(index: Int, image: CGImage)] = []
        if layout == .contact, hero != nil {
            for (i, plate) in job.plates.enumerated() where i != index {
                guard !Task.isCancelled else { return nil }
                guard let source = plate.source else { continue }
                if let image = await PhotoProcessor.shared.render(source: source, recipe: plate.recipe,
                        limit: width / 2, allowHDR: false, allowNetwork: false) {
                    companions.append((i, image))
                }
            }
        }
        guard !Task.isCancelled else { return nil }
        let printed = autoreleasepool {
            CoverCanvas(width: width, words: job.words, sample: sample, highContrast: job.highContrast)?
                .render(hero: hero, index: index, companions: companions, layout: layout)
        }
        // A temporary iCloud miss must never replace a later full proof.
        if let printed, index == 0, !Task.isCancelled,
           layout != .contact || companions.count == job.plates.count - 1 {
            prints.setObject(printed, forKey: key, cost: printed.byteCount)
        }
        return printed
    }
}
#endif
