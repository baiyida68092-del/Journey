import Foundation
import Observation
import Vision

nonisolated enum JourneyAlbum: String, Identifiable, CaseIterable, Sendable {
    case food = "美食"
    case people = "人物"
    var id: Self { self }
    var symbol: String { self == .food ? "fork.knife" : "person.2.fill" }
    var bit: UInt8 { self == .food ? 1 : 2 }
}

nonisolated struct JourneyAlbumChoice: Codable, Equatable, Sendable {
    private var included: UInt8 = 0
    private var excluded: UInt8 = 0

    mutating func set(_ album: JourneyAlbum, included value: Bool) {
        if value {
            included |= album.bit
            excluded &= ~album.bit
        } else {
            excluded |= album.bit
            included &= ~album.bit
        }
    }

    func applying(to automatic: UInt8) -> UInt8 { (automatic | included) & ~excluded }
}

nonisolated extension PhotoContext {
    static func systemImage(_ photo: JourneyPhoto) -> Self {
        PhotoContext(photo: photo, journeyName: "系统照片", day: photo.capturedDay)
    }
}

/// A person and a meal can both be present. Only keep the two flags, never a
/// person's identity, a face descriptor, the photo itself or the dining location.
nonisolated enum JourneyAlbumIndex {
    static func classify(_ labels: [String: Float], human: Float) -> UInt8 {
        func matches(_ names: [String], _ minimum: Float) -> Bool {
            names.contains { labels[$0, default: 0] >= minimum }
        }
        var bits: UInt8 = 0
        if matches(["food", "dessert", "coffee", "tea_drink", "cocktail", "cake", "bread", "pizza",
                    "pasta", "seafood", "sushi", "ice_cream", "pancake", "sandwich", "soup"], 0.48)
            || matches(["drink", "wine", "red_wine", "white_wine", "fruit", "beer"], 0.66) {
            bits |= JourneyAlbum.food.bit
        }
        if matches(["people", "adult", "baby", "crowd"], 0.66)
            || (human >= 0.55 && matches(["people", "adult", "baby", "crowd"], 0.25))
            || (human >= 0.74 && !matches(["statue", "sculpture", "painting"], 0.5)) {
            bits |= JourneyAlbum.people.bit
        }
        return bits
    }

    @concurrent static func identify(_ source: JourneyImageSource?, network: Bool) async -> UInt8? {
        guard let source, !Task.isCancelled else { return nil }
        let image: CGImage?
        switch source {
        case .file(let url): image = PhotoSource.thumbnail(at: url, limit: 448)
        case .photos(let id, _):
            image = await SystemPhotoImages.thumbnail(id: id, limit: 448, allowNetwork: network)
        }
        guard let image, !Task.isCancelled else { return nil }
        return autoreleasepool {
            let labels = VNClassifyImageRequest()
            let people = VNDetectHumanRectanglesRequest()
            people.upperBodyOnly = true
            guard (try? VNImageRequestHandler(cgImage: image).perform([labels, people])) != nil,
                  !Task.isCancelled, let predictions = labels.results, !predictions.isEmpty else { return nil }
            let scores = Dictionary(predictions.prefix(64).map { ($0.identifier, $0.confidence) }, uniquingKeysWith: max)
            let human = people.results?.map(\.confidence).max() ?? 0
            return classify(scores, human: human)
        }
    }

    /// The catalogue already includes pending imports and archived originals.
    /// Prefer its journey context, but never revive a revoked PhotoKit reference.
    @concurrent static func inventory(catalog: PhotoCatalog, assets: [JourneyPhoto]) async -> [PhotoContext] {
        var links = [String: PhotoContext]()
        var photos: [PhotoContext] = []
        photos.reserveCapacity(max(catalog.entries.count, assets.count))
        var seen = Set<String>()
        for entry in catalog.entries {
            let context = entry.context
            if context.photo.systemAssetID != nil && context.photo.filename == nil {
                links[context.id] = context
            } else if seen.insert(context.id).inserted {
                photos.append(context)
            }
        }
        for photo in assets where seen.insert(photo.id).inserted {
            if Task.isCancelled { return [] }
            if let linked = links[photo.id], linked.photo.systemAssetVersion == photo.systemAssetVersion {
                photos.append(linked)
            } else {
                photos.append(.systemImage(photo))
            }
        }
        photos.sort { a, b in
            let x = a.day ?? "", y = b.day ?? ""
            if x != y { return x > y }
            let t = a.photo.capturedTimestamp ?? 0, u = b.photo.capturedTimestamp ?? 0
            if t != u { return t > u }
            return a.id < b.id
        }
        return photos
    }

    /// Look up recent candidates without running Vision or walking the entire library.
    /// Only the current asset inventory can authorize an unarchived system thumbnail.
    @concurrent static func preview(_ album: JourneyAlbum, catalog: PhotoCatalog, assets: [JourneyPhoto],
                                    choices: [String: JourneyAlbumChoice], reviews: [String: PhotoReview],
                                    cache: JourneyAlbumCache = .shared) async -> [JourneyPhoto] {
        let local = catalog.entries.prefix(128).map(\.context).filter {
            $0.photo.systemAssetID == nil || $0.photo.filename != nil
        }
        let recent = local + assets.prefix(128).map(PhotoContext.systemImage)
        guard !recent.isEmpty, !Task.isCancelled else { return [] }
        let hits = await cache.hits(for: recent)
        var seen = Set<String>()
        var photos = [JourneyPhoto]()
        for (context, hit) in zip(recent, hits) {
            guard seen.insert(context.id).inserted, reviews[context.id]?.decision != .skipped else { continue }
            let bits = choices[context.id]?.applying(to: hit ?? 0) ?? hit ?? 0
            if bits & album.bit != 0 { photos.append(context.photo) }
            if photos.count == 3 { break }
        }
        return photos
    }

    // Fixed-size batches bound decoded memory and allow SwiftUI to cancel a scan on tab changes.
    @concurrent static func scan(_ photos: [PhotoContext], folder: URL?, network: Bool, cache: JourneyAlbumCache,
                                 receive: @MainActor @Sendable (Int, [UInt8?]) -> Void) async {
        let cached = await cache.hits(for: photos)
        var offset = 0
        while offset < photos.count && !Task.isCancelled {
            var end = offset
            var missing: [Int] = []
            while end < photos.count, missing.count < 12, end - offset < 4096 {
                if cached[end] == nil { missing.append(end) }
                end += 1
            }
            var results = Array(cached[offset..<end])
            var writes: [String: JourneyAlbumCache.Entry] = [:]
            for k in stride(from: 0, to: missing.count, by: 2) {
                guard !Task.isCancelled else { return }
                await withTaskGroup(of: (Int, UInt8?).self) { group in
                    for i in missing[k..<min(k+2, missing.count)] {
                        let source = photos[i].photo.imageSource(archiveFolder: folder)
                        group.addTask(priority: .utility) { (i, await identify(source, network: network)) }
                    }
                    for await (i, bits) in group {
                        guard let bits else { continue }
                        results[i - offset] = bits
                        let photo = photos[i].photo
                        writes[photo.id] = .init(version: photo.systemAssetVersion, bits: bits)
                    }
                }
            }
            guard !Task.isCancelled else { return }
            if !writes.isEmpty { await cache.insert(writes) }
            await receive(offset, results)
            offset = end
        }
    }
}

actor JourneyAlbumCache {
    static let shared = JourneyAlbumCache(file: URL.cachesDirectory.appending(path: "Journey/VisualAlbums-v1.plist"))
    nonisolated struct Entry: Codable, Sendable {
        let version: Double?
        let bits: UInt8
    }

    private let file: URL?
    private var loaded = false
    private var entries = [String: Entry]()
    private var dirty = 0

    init(file: URL?) { self.file = file }

    func hits(for photos: [PhotoContext]) -> [UInt8?] {
        if !loaded {
            loaded = true
            if let file, let data = try? Data(contentsOf: file),
               let saved = try? PropertyListDecoder().decode([String: Entry].self, from: data) {
                entries = saved
            }
        }
        return photos.map {
            guard let match = entries[$0.id], match.version == $0.photo.systemAssetVersion else { return nil }
            return match.bits
        }
    }

    func insert(_ values: [String: Entry]) {
        entries.merge(values) { _, new in new }
        dirty += values.count
        if dirty >= max(512, entries.count / 4) { flush() }
    }

    func flush() {
        guard dirty > 0, let file else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try encoder.encode(entries).write(to: file, options: .atomic)
            dirty = 0
        } catch { /* The index is disposable. A later visit can rebuild it. */ }
    }
}

@MainActor @Observable
final class JourneyAlbumFeed {
    private(set) var all = [PhotoContext]()
    private(set) var food = [PhotoContext]()
    private(set) var people = [PhotoContext]()
    private(set) var completed = 0
    private(set) var unavailable = 0
    private(set) var scanning = true
    private(set) var revision = -1
    @ObservationIgnored private var generation = 0

    func items(in album: JourneyAlbum) -> [PhotoContext] { album == .food ? food : people }

    func refresh(library: JourneyLibrary, network: Bool = false, cache: JourneyAlbumCache = .shared) async {
        generation += 1
        let ticket = generation
        let sourceRevision = library.albumRevision
        scanning = true
        let inventory = await JourneyAlbumIndex.inventory(catalog: library.catalog, assets: library.albumAssets)
        guard !Task.isCancelled, generation == ticket, library.albumRevision == sourceRevision else { return }
        all = inventory
        completed = 0
        unavailable = 0
        food.removeAll(keepingCapacity: true)
        people.removeAll(keepingCapacity: true)
        revision = sourceRevision
        let choices = library.albumChoices
        await JourneyAlbumIndex.scan(inventory, folder: library.archiveFolder, network: network, cache: cache) {
            [weak self] start, batch in
            guard let self, self.generation == ticket, library.albumRevision == sourceRevision,
                  !Task.isCancelled else { return }
            for (i, automatic) in batch.enumerated() {
                let context = inventory[start + i]
                if automatic == nil { self.unavailable += 1 }
                let mask = choices[context.id]?.applying(to: automatic ?? 0) ?? automatic ?? 0
                if mask & JourneyAlbum.food.bit != 0 { self.food.append(context) }
                if mask & JourneyAlbum.people.bit != 0 { self.people.append(context) }
            }
            self.completed = start + batch.count
        }
        if !Task.isCancelled && generation == ticket { scanning = false }
        await cache.flush()
    }
}
