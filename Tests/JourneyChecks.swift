import Foundation
import CoreGraphics
import AVFoundation
import Photos
import simd
@testable import MyApp

@main
@MainActor
struct JourneyChecks {
    static func main() async throws {
        try await archiveChecks()
        try await firstJourneyChecks()
        homeCardChecks()
        try await editionChecks()
        try await printedCoverChecks()
        try await albumChecks()
        try await reunionChecks()
        clusteringChecks()
        try await namingChecks()
        paletteChecks()
        try await searchChecks()
        galleryChecks()
        galleryReturnChecks()
        hoverChecks()
        try await passageChecks()
        print("All Journey checks passed.")
    }

    static func shot(_ i: Int, seconds: Int, longitude: Double? = nil) -> JourneyPhoto {
        JourneyPhoto(
            id: String(format: "%012d", i), name: "img\(i)", capturedDay: "2026-11-12",
            width: 1536, height: 1024, lat: longitude == nil ? nil : 0, lon: longitude,
            capturedTimestamp: Double(seconds), sourceKey: "camera"
        )
    }

    static func namingChecks() async throws {
        // A burst at the first stop must not outweigh the rest of the evening.
        func group(_ id: String, _ offset: Int, _ hour: Int) -> [JourneyPhoto] {
            (0..<14).map { index in
                var photo = shot(offset + index, seconds: index < 9 ? index : index * 700)
                photo.capturedClock = String(format: "%02d:%02d", hour, index)
                photo.assignedJourneyID = id
                photo.lat = index < 9 ? 31.22222 : 31.19594
                photo.lon = index < 9 ? 121.45806 : 121.44709
                return photo
            }
        }
        let evening = group("photos-trip-a", 0, 20)
        let second = group("photos-trip-b", 50, 21)
        let trips = JourneyClustering.buildLocalJourneys(from: evening + second)
        precondition(trips.count == 2)
        precondition(trips.allSatisfy { $0.days.first?.place == "徐汇" && $0.name.contains("徐汇") },
                     "Representative locality must come from the persistent stop")
        let suite = "JourneyNaming." + UUID().uuidString
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let library = JourneyLibrary(defaults: UserDefaults(suiteName: suite)!)
        library.applySystemPhotos(.init(journeys: trips, favorites: []), isConnected: true)
        let names = trips.map { library.title(for: $0) }
        precondition(Set(names).count == 2 && !names.contains { $0.contains("拍摄") })
        let hits = await library.catalog.searchIndex.search("徐汇", in: library.catalog)!
        precondition(hits.journeys.count == 2)
        library.renameJourney(trips[0].id, to: "生日小记")
        library.applySystemPhotos(.init(journeys: trips.reversed(), favorites: []), isConnected: true)
        precondition(library.title(for: trips[0]) == "生日小记")
        let noGPS = evening.map { item -> JourneyPhoto in
            var item = item
            item.lat = nil
            item.lon = nil
            item.assignedJourneyID = "photos-trip-unlocated"
            return item
        }
        let unlocated = JourneyClustering.buildLocalJourneys(from: noGPS)[0]
        precondition(!unlocated.name.contains("11月12日") && !unlocated.name.contains("拍摄"))
        precondition(Journey.displayPlace(unlocated.days[0].place) == nil)
        var far = evening[0]
        far.lat = 0
        far.lon = -140
        precondition(Journey.displayPlace(JourneyClustering.buildLocalJourneys(from: [far])[0].days[0].place) == nil)
        precondition(JourneyPlaces.nearby(latitude: .nan, longitude: 121) == nil)
        precondition(JourneyPlaces.nearby(latitude: 0, longitude: 0) == nil)
        precondition(Journey.displayPlace("拍摄地点 2") == nil)
        precondition(trips[0].cardLocation(cover: trips[0].coverPhoto, title: "晚上八点的徐汇") == nil)
        precondition(trips[0].cardLocation(cover: trips[0].coverPhoto, title: "生日小记") == "徐汇")
        precondition(library.title(for: trips[1]) == names[1])
        precondition(names.filter { $0.contains("徐汇") }.count == 1 && names.contains("入夜以后"))

        var acrossTown = evening[0]
        acrossTown.lat = 31.2400
        acrossTown.lon = 121.5009
        let xuhui = evening[9]
        precondition(JourneyPlaces.representative(in: [acrossTown, xuhui]) == "上海")
        var later = evening[0]
        later.capturedDay = "2026-11-13"
        later.capturedTimestamp = 86_400
        later.lat = 30.2937
        later.lon = 120.1614
        precondition(JourneyPlaces.representative(in: [xuhui, later]) == nil)
        let route = JourneyClustering.buildLocalJourneys(from: evening + [later])[0]
        precondition(route.name == "从徐汇到杭州")
        precondition(JourneyNaming.title(days: [route.days[0], route.days[0]], kind: .travel,
                                         cover: route.cover) == "在徐汇的两天")

        let old = try JSONDecoder().decode(JourneyVisualEvidence.self, from: Data(#"{"brightness":95}"#.utf8))
        precondition(old.subject == nil)
        precondition(JourneySubject.detect(["concert": 0.86, "people": 0.90]) == .stage)
        precondition(JourneySubject.detect(["drink": 0.15]) == .other)
        precondition(JourneySubject.detect(["drink": 0.85]) == .drinks)
        precondition(JourneySubject.detect(["camping": 0.93, "fire": 0.84]) == .campfire)
        let music = noGPS.map { item -> JourneyPhoto in
            var item = item
            item.visualEvidence = old
            item.visualEvidence?.subject = .stage
            return item
        }
        let mixed = music.enumerated().map { index, photo in
            var photo = photo
            photo.visualEvidence?.subject = index < 9 ? .coffee : .stage
            photo.capturedClock = index < 9 ? "08:00" : "20:00"
            return photo
        }
        precondition(JourneyClustering.buildLocalJourneys(from: mixed)[0].name == "舞台之夜")
        let show = JourneyClustering.buildLocalJourneys(from: music, mapStops: { _ in [] })[0]
        precondition(show.name == "舞台之夜" && show.name != unlocated.name)
        let cover = unlocated.coverPhoto!
        let settings = UserDefaults(suiteName: suite)!
        settings.set(["\(cover.id)#0.0": JourneySubject.museum.rawValue], forKey: "journey.coverSubjects.v1")
        let reopened = JourneyLibrary(defaults: settings)
        reopened.applySystemPhotos(.init(journeys: [unlocated], favorites: []), isConnected: true)
        precondition(reopened.title(for: unlocated).contains("展厅"))
        let ideas = reopened.alternativeTitles(for: unlocated)
        precondition(ideas.count == 3 && Set(ideas).count == 3 && !ideas.contains(reopened.title(for: unlocated)))
        precondition(reopened.customTitles[unlocated.id] == nil)
        let day = unlocated.days[0]
        reopened.setNote("路过街角的老房子，又沿着梧桐树多走了一站。", for: unlocated, day: day)
        precondition(reopened.title(for: unlocated) == "多走了一站")
        precondition(reopened.alternativeTitles(for: unlocated).first == "街角的梧桐")
        reopened.setNote("小王 13912345678。没有多走了一站。", for: unlocated, day: day)
        precondition(reopened.title(for: unlocated).contains("展厅"))
        reopened.inscribe("在画前停了很久", for: unlocated.id)
        precondition(reopened.title(for: unlocated) == "停了很久")
        reopened.renameJourney(unlocated.id, to: "想再去的地方")
        reopened.inscribe("多走了一站", for: unlocated.id)
        reopened.setNote("", for: unlocated, day: day)
        let savedHits = await reopened.catalog.searchIndex.search("想再去的地方", in: reopened.catalog)!
        precondition(savedHits.journeys.count == 1 && reopened.title(for: unlocated) == "想再去的地方")
        let again = JourneyLibrary(defaults: settings)
        again.applySystemPhotos(.init(journeys: [unlocated], favorites: []), isConnected: true)
        precondition(again.title(for: unlocated) == "想再去的地方")
        var water = mixed
        for i in water.indices { water[i].visualEvidence?.subject = i < 9 ? .coffee : (i < 12 ? .lake : .mountains) }
        let landscape = JourneyClustering.buildLocalJourneys(from: water)[0]
        func options(_ photos: [JourneyPhoto], skipping: [String: PhotoReview] = [:]) -> [String] {
            let trip = JourneyClustering.buildLocalJourneys(from: photos)[0]
            return JourneyTitleIdeas.ranked(trip, notes: [], cover: trip.cover, hint: nil, favorites: [], reviews: skipping)
        }
        precondition(landscape.photoCount == water.count && options(water).first == "一半是湖一半是山")
        let skipped = Dictionary(uniqueKeysWithValues: water.suffix(2).map { ($0.id, PhotoReview(decision: .skipped)) })
        precondition(!options(water, skipping: skipped).contains("一半是湖一半是山"))
        let repeating = (0..<14).map { n -> Journey in
            var photos = music
            for i in photos.indices {
                photos[i].assignedJourneyID = String(format: "repeat-%02d", n)
                photos[i].capturedDay = String(format: "2026-10-%02d", n + 1)
            }
            return JourneyClustering.buildLocalJourneys(from: photos)[0]
        }
        again.applySystemPhotos(.init(journeys: repeating, favorites: []), isConnected: true)
        let rotation = repeating.map { again.title(for: $0) }
        precondition(zip(rotation, rotation.dropFirst()).allSatisfy { $0 != $1 })
        again.applySystemPhotos(.init(journeys: repeating.reversed(), favorites: []), isConnected: true)
        precondition(rotation == repeating.map { again.title(for: $0) })
        print("Journey names:", names.sorted(), unlocated.name, route.name, show.name)
    }

    static func homeCardChecks() {
        let narrow = JourneyHomeLayout(available: 390)
        let middle = JourneyHomeLayout(available: 748)
        let wide = JourneyHomeLayout(available: 1080)
        precondition(narrow.arrangement == .grid && narrow.compactCover && narrow.height > narrow.albumHeight)
        precondition(middle.arrangement == .row && !middle.compactCover)
        precondition(wide.arrangement == .beside && wide.width < 560 && wide.height == wide.coverHeight)
        for span in [280, 390, 559, 560, 649, 650, 748, 943, 944, 1080, 1440] {
            let layout = JourneyHomeLayout(available: CGFloat(span))
            let columns: CGFloat = layout.arrangement == .grid ? 2 : 3
            let total = layout.albumWidth * columns + layout.gap * (columns - 1)
            precondition(abs(total - layout.width) < 0.01 && total <= CGFloat(span) + 0.01)
            precondition(layout.albumWidth >= 130 && layout.albumHeight >= layout.albumWidth)
            if layout.arrangement == .beside {
                precondition(CGFloat(span) - layout.gap - layout.width > 440)
            }
        }
        precondition(!AppRoute.album.isSpatialGallery)

        let first = PhotoCatalogEntry(context: PhotoContext(photo: shot(1, seconds: 0), journeyID: "a"))
        let second = PhotoCatalogEntry(context: PhotoContext(photo: shot(2, seconds: 1), journeyID: "b"))
        let pending = PhotoCatalogEntry(context: PhotoContext(photo: shot(3, seconds: 2)))
        let catalog = PhotoCatalog(entries: [first, second, pending])
        let skipped = PhotoReview(decision: .skipped)
        precondition(JourneySurprise.pick(in: .init(), reviews: [:], previousID: nil) == nil)
        precondition(JourneySurprise.pick(in: catalog, reviews: [:], previousID: first.id)?.id == second.id)
        precondition(JourneySurprise.pick(in: catalog, reviews: [second.id: skipped], previousID: first.id)?.id == first.id)
        precondition(JourneySurprise.pick(in: catalog, reviews: [first.id: skipped, second.id: skipped], previousID: nil) == nil)
        print("Home cards, responsive layout and recall exclusions passed.")
    }

    static func editionChecks() async throws {
        for width in [320, 390, 478, 670, 820, 930, 1190, 1360, 1710] {
            let layout = EditionLayout(window: CGFloat(width))
            precondition(abs(layout.plateHeight * 4 - layout.bookWidth * 3) < 0.01)
            if width == 1190 { precondition(layout.columns == 3) }
            let books = CGFloat(layout.columns) * (layout.bookWidth + layout.gap) - layout.gap
            let subjects = CGFloat(layout.topicColumns) * (layout.topicSide + layout.gap) - layout.gap
            precondition(abs(layout.width - books) < 0.01 && layout.bookWidth > 142)
            precondition(abs(layout.width - subjects - layout.brandWidth) < 0.01)
            precondition(layout.topicColumns == JourneyAlbum.allCases.count + 1)
            if width >= 1000 { precondition(subjects < layout.width * 0.55 && layout.topicSide <= 148.1) }
        }

        let suite = "Journey.Collection.\(UUID())"
        let storage = UserDefaults(suiteName: suite)!
        defer { storage.removePersistentDomain(forName: suite) }
        let library = JourneyLibrary(defaults: storage)
        library.setShowingExamples(true)
        let trip = library.journeys.first { $0.days.count >= 3 }!
        let chosen = trip.days[1].photos[0].id
        library.toggleBookmark(for: trip.id)
        library.inscribe("  秋日\n一封信  ", for: trip.id)
        let reopened = JourneyLibrary(defaults: storage)
        reopened.setShowingExamples(true)
        precondition(reopened.inscriptions[trip.id] == "秋日 一封信")
        precondition(reopened.bookmarkedJourneys == [trip.id] && reopened.favorites.isEmpty)
        reopened.inscribe(String(repeating: "🍁", count: 70), for: trip.id)
        precondition(reopened.inscriptions[trip.id]?.count == JourneyLibrary.inscriptionLimit)
        reopened.inscribe(" ", for: trip.id)
        reopened.toggleBookmark(for: trip.id)
        precondition(reopened.inscriptions.isEmpty && reopened.bookmarkedJourneys.isEmpty)
        let edition = await JourneyEdition.prepare(trip, override: chosen, favorites: [], reviews: [:])!
        precondition(edition.frames.first?.id == chosen && Set(edition.frames.map(\.day)).count == 3)
        let skipped = PhotoReview(decision: .skipped)
        let rest = await JourneyEdition.prepare(trip, override: chosen, favorites: [chosen], reviews: [chosen: skipped])!
        precondition(rest.frames.count == 3 && !rest.frames.contains { $0.id == chosen })
        let excluded = Dictionary(uniqueKeysWithValues: trip.photos.map { ($0.id, skipped) })
        let empty = await JourneyEdition.prepare(trip, override: chosen, favorites: [], reviews: excluded)!
        precondition(empty.frames.isEmpty)
        var one = shot(0, seconds: 0)
        one.visualEvidence = JourneyVisualEvidence(quality: 1, scene: .street, fingerprint: 7, brightness: 80)
        var two = shot(1, seconds: 1)
        two.visualEvidence = one.visualEvidence
        let day = JourneyDay(date: JourneyDay.undatedID, title: "", place: "本地归档", note: "",
                             coords: nil, times: nil, spots: nil, area: nil, photos: [one,two])
        let pair = Journey(id: "test", name: "随手记", latin: "", region: "", cover: one.id, days: [day])
        let sparse = await JourneyEdition.prepare(pair, override: nil, favorites: [], reviews: [:])!
        precondition(sparse.frames.count == 1)
        precondition(JourneyEdition.caption(for: pair, title: pair.name, frame: sparse.frames.first,
                                            inscription: nil, notes: [:]) == JourneyDay.keepsakes)
        print("Collection: prints, bookmarks, inscription storage, deduplication, exclusions and widths passed.")
    }

    static func printedCoverChecks() async throws {
        let suite = "Journey.Cover.\(UUID())"
        let storage = UserDefaults(suiteName: suite)!
        defer { storage.removePersistentDomain(forName: suite) }
        let library = JourneyLibrary(defaults: storage)
        library.setShowingExamples(true)
        var styles = Set<CoverLayout>()
        var example: CGImage?
        let slots = [1, 0, 2]
        let right = CoverMotion.tracking(CGPoint(x: 798, y: 200), in: CGSize(width: 800, height: 600))
        let seam = CoverMotion.tracking(CGPoint(x: 600, y: 200), in: CGSize(width: 800, height: 600))
        precondition(right.slot(in: slots, retaining: 0) == 2)
        precondition(seam.slot(in: slots, retaining: 2) == 2 && seam.slot(in: slots, retaining: 0) == 0)
        precondition(CoverMotion.rest.slot(in: slots, retaining: 2) == 0)
        for trip in library.journeys {
            let edition = await JourneyEdition.prepare(trip, override: nil, favorites: [], reviews: [:])!
            let request = CoverRequest.make(trip: trip, edition: edition, library: library, large: false, highContrast: false)
            guard let print = await JourneyCoverStudio.shared.printCover(request) else { preconditionFailure() }
            precondition(print.backdrop.width == 800 && print.backdrop.height == 600 && print.photoIndex == 0)
            precondition(!print.photographs.isEmpty && print.lettering.contains { $0.role == .headline })
            precondition(print.byteCount > print.backdrop.bytesPerRow * print.backdrop.height)
            for layer in print.photographs + print.lettering {
                let rest = CoverMotion.rest.target(layer, layout: print.layout, index: 0, portrait: false)
                precondition(rest.zoom == 1 && rest.dx == 0 && rest.dy == 0)
                let shift = right.target(layer, layout: print.layout, index: 0, portrait: false)
                if layer.role == .photograph {
                    precondition(abs(shift.dx) <= (shift.zoom - 1) * layer.frame.width / 2)
                    precondition(abs(shift.dy) <= (shift.zoom - 1) * layer.frame.height / 2)
                }
            }
            precondition(print.nextLayout(for: request) != print.layout)
            styles.insert(print.layout)
            if example == nil { example = print.backdrop }
        }
        precondition(styles.count >= 4)
        let trip = library.journeys[0]
        let edition = await JourneyEdition.prepare(trip, override: nil, favorites: [], reviews: [:])!
        func request() -> CoverRequest {
            CoverRequest.make(trip: trip, edition: edition, library: library, large: false, highContrast: false)
        }
        let original = request()
        library.setCoverLayout(.placard, for: trip.id)
        precondition(request().cacheKey != original.cacheKey)
        let again = JourneyLibrary(defaults: storage)
        precondition(again.coverLayouts[trip.id] == "placard")
        let variant = await JourneyCoverStudio.shared.printCover(request())
        precondition(variant?.layout == .placard)
        library.setCoverLayout(nil, for: trip.id)
        precondition(request() == original && JourneyLibrary(defaults: storage).coverLayouts[trip.id] == nil)
        let draft = CoverRequest.make(trip: trip, edition: edition, library: library, large: false,
                                      highContrast: false, titleOverride: "小巷 与 风")
        precondition(request() == original && draft != original)
        library.renameJourney(trip.id, to: "  小巷  与  风  ")
        precondition(request() == draft)
        precondition(request().words.title == "小巷 与 风" && request().cacheKey != original.cacheKey)

        let words = CoverWords(title: "京都秋日", line: "Local Archive", id: "case")
        precondition(words.lines(2) == ["京都", "秋日"] && words.line.isEmpty)
        let late = CoverWords.automatic("徐汇 · 舞台之夜 · 20:00", stamp: "", place: "徐汇", id: "night")
        precondition(late.title == "舞台之夜" && late.line == "徐汇 · 20:00")
        library.renameJourney(trip.id, to: "徐汇 · 舞台之夜 · 20:00")
        precondition(request().words.title == "徐汇 · 舞台之夜 · 20:00")
        let mixed = CoverWords(title: "L’été à 京都", line: "", id: "case")
        precondition(mixed.lines(4).first == "L’été" && !mixed.canSetVertically)
        let romanName = CoverWords(title: "Spring in San Francisco 2026", line: "", id: "bay")
        precondition(romanName.lines(2).contains { $0.contains("San Francisco") })
        let longName = CoverWords(title: "Llanfairpwllgwyngyllgogerychwyrn", line: "", id: "wales")
        precondition(longName.lines(3).allSatisfy { $0.count <= 14 } && longName.lines(3).joined() == longName.title)
        let long = CoverWords(title: String(repeating: "🍁秋日", count: 25), line: "", id: "case")
        precondition(long.title.count == 52 && long.title.last == "…" && long.lines(6).joined() == long.title)
        precondition(!CoverLayout.candidates(long, photos: 1).contains(.contact))
        let unavailable = CoverRequest(words: words, plates: [], experience: nil, subject: nil,
                                       preferred: nil, large: true, highContrast: true)
        let blank = await JourneyCoverStudio.shared.printCover(unavailable)
        precondition(blank?.photoIndex == nil && blank?.backdrop.width == 1280 && blank?.backdrop.height == 960)
        let fallback = CoverRequest(words: words, plates: [.init(source: nil, recipe: .default), original.plates[0]],
                                    experience: nil, subject: nil, preferred: .contact, large: false, highContrast: false)
        let retry = await JourneyCoverStudio.shared.printCover(fallback)
        precondition(retry?.photoIndex == 1 && retry?.layout != .contact)
        let partial = CoverRequest(words: words, plates: [original.plates[0], .init(source: nil, recipe: .default), original.plates.last!],
                                   experience: nil, subject: nil, preferred: .contact, large: false, highContrast: false)
        let spread = await JourneyCoverStudio.shared.printCover(partial)!
        precondition(spread.layout == .contact && spread.photoOrder == [0, 2])
        precondition(right.slot(on: spread, in: slots, retaining: 0) == 2)
        precondition(CoverMotion(x: 0, y: 0, active: true).slot(on: spread, in: slots, retaining: 2) == 0)

        // Simulate a group spanning both borders without a private portrait fixture.
        let faces = [CGRect(x: 0.01, y: 0.1, width: 0.39, height: 0.73),
                     CGRect(x: 0.70, y: 0.2, width: 0.29, height: 0.65)]
        let group = CoverSample(example, faces: faces)
        for box in [CGRect(x: 0, y: 0, width: 446, height: 600), CGRect(x: 5, y: 10, width: 800, height: 310)] {
            let image = group.fitted(in: box)
            for face in faces {
                let bounds = CGRect(x: image.minX + image.width * face.minX, y: image.minY + image.height * face.minY,
                                    width: image.width * face.width, height: image.height * face.height)
                precondition(box.contains(bounds) && group.hitsFace(bounds, image: image))
            }
        }
        let canvas = CoverCanvas(width: 800, words: words, sample: group, highContrast: false)!
        let safe = canvas.render(hero: example, index: 0, companions: [], layout: .centre)
        precondition(safe?.layout == .placard && safe?.nextLayout(for: original) == .spine)
        print("Covers: \(styles.count) layouts, persistence, title changes, typography, face bounds, missing images passed.")
    }

    static func firstJourneyChecks() async throws {
        let suite = "Journey.First.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let root = FileManager.default.temporaryDirectory.appending(path: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        func state(_ access: PHAuthorizationStatus, _ n: Int? = nil, _ busy: Bool = false,
                   _ pending: Int = 0, failed: Bool = false) -> JourneyArrival {
            .resolve(access: access, pending: pending, indexing: busy, scanned: n, unreadable: failed)
        }
        // Each visible print opens the corresponding interactive demo. The artwork
        // must be bundled before a user has connected a library or opened a picker.
        precondition(JourneyPostcard.allCases.map(\.page) == [.space, .journeys, .reunion])
        for card in JourneyPostcard.allCases {
            precondition(JourneyPhoto.exampleURL(card.photo) != nil)
        }
        precondition(state(.notDetermined) == .welcome && state(.restricted) == .restricted)
        precondition(state(.denied) == .denied && state(.limited) == .limited)
        precondition(state(.authorized, 0) == .empty && state(.authorized, 20) == .noGroups)
        precondition(state(.authorized, 100, true) == .scanning)
        precondition(state(.authorized, 100, true, 3) == .pending(3))
        precondition(state(.authorized, 24, failed: true) == .unreadable)
        precondition(JourneyScanProgress(completed: 3, total: 10).fraction == 0.3)
        let archive = LocalPhotoArchive(root: root)
        let library = JourneyLibrary(defaults: defaults, archive: archive)
        try await library.load()
        precondition(library.journeys.isEmpty && library.favoritePhotos.isEmpty && library.favorites.isEmpty)
        library.setShowingExamples(true)
        precondition(!library.journeys.isEmpty && library.personalJourneys.isEmpty)
        func file(_ id: String) -> ArchiveInput {
            .file(Bundle.main.url(forResource: "journey-" + id, withExtension: "webp")!)
        }
        let first = try await library.importPhotos([file("12623158"), file("11843513")])
        precondition(first.pendingCount == 2 && first.pendingIDs == library.lastPendingImport)
        precondition(!library.showingExamples && library.journeys.isEmpty && library.previewJourneys.isEmpty)
        let another = try await library.importPhotos([file("27586826"), file("11843513")])
        precondition(library.pending.count == 3 && another.pendingCount == 1 && another.duplicates == 1)
        precondition(another.pendingIDs == library.lastPendingImport && first.pendingIDs.isDisjoint(with: another.pendingIDs))
        let empty = await library.createJourneyFromPending(title: "不会写入", photoIDs: [])
        precondition(empty == nil && library.customTitles.isEmpty)
        let id = await library.createJourneyFromPending(title: "  去山里走走  ", photoIDs: another.pendingIDs)!
        let book = library.journey(for: id)!
        precondition(book.firstDay.isEmpty && book.dateCaption.isEmpty && book.year.isEmpty && book.dotDateCaption.isEmpty)
        precondition(library.photoContexts(for: book).allSatisfy { $0.day == nil && $0.photo.capturedDay == nil })
        let surprise = JourneySurprise.pick(in: library.catalog, reviews: [:], previousID: nil)
        precondition(surprise?.journeyID == id && surprise?.day == nil)
        let replay = await library.createJourneyFromPending(title: "不可覆盖", photoIDs: another.pendingIDs)
        precondition(replay == nil && library.customTitles.count == 1 && library.pending.count == 2)
        do {
            _ = try await archive.assignJourney(photoIDs: first.pendingIDs.union(another.pendingIDs), journeyID: "wrong")
            preconditionFailure("A stale group must not overwrite any photos")
        } catch { }
        let combined = await library.createJourneyFromPending(title: "", photoIDs: first.pendingIDs)!
        precondition(library.pending.isEmpty)
        let fallback = library.title(for: library.journey(for: combined)!)
        let quiet = library.alternativeTitles(for: library.journey(for: combined)!)
        precondition(quiet.count == 3 && !quiet.contains(fallback) && Set(quiet).count == 3)
        precondition((quiet + [fallback]).allSatisfy { !$0.contains("周末") && !$0.contains("夜里") && !$0.contains("午后") })
        precondition(!fallback.contains("拍摄") && !fallback.contains("未知") && !fallback.contains("日期"))
        let opened = JourneyLibrary(defaults: defaults, archive: LocalPhotoArchive(root: root))
        try await opened.load()
        precondition(opened.title(for: opened.journey(for: id)!) == "去山里走走" && opened.journeys.count == 2)
        precondition(opened.suggestedKeepsakeName(from: ["去山里走走", "一趟看山的旅程"]) == "一趟看山的旅程")
        let shelf = JourneySpotlightItem.curate(from: opened.journeys, featuredMemoryJourneyID: nil)
        precondition(!shelf.isEmpty && shelf.allSatisfy { $0.cue == JourneyDay.keepsakes })
        precondition(opened.availableRecallMonthDays().isEmpty && opened.recallEntries(for: JourneyDay.undatedID).isEmpty)
        let rediscovered = await opened.catalog.searchIndex.search(JourneyDay.keepsakes, in: opened.catalog)!
        precondition(rediscovered.days.count == 2)
        let result = await opened.catalog.searchIndex.search("山里", in: opened.catalog)!
        precondition(result.journeys.count == 1 && result.photos.count == 1)
        let titles = JourneyNaming.keepsakeNames(topic: .campfire, place: nil, count: 1, seed: "a")
        precondition(titles[0] == "围着篝火" && titles.count > 1 && !titles.contains(where: { $0.contains("晚") }))
        let library2 = JourneyLibrary(defaults: defaults)
        library2.setShowingExamples(true)
        library2.applySystemPhotos(.init(journeys: [], favorites: []), isConnected: true)
        precondition(library2.journeys.isEmpty && !library2.showingExamples)
        library2.applySystemPhotos(.init(journeys: [], favorites: []), isConnected: false)
        precondition(library2.journeys.isEmpty && library2.canShowExamples)
        print("Welcome, access, pending batches, stale writes, undated names, search and restart passed.")
    }

    static func albumChecks() async throws {
        let food = JourneyAlbum.food.bit, people = JourneyAlbum.people.bit
        precondition(JourneyAlbumIndex.classify(["people": 0.8, "food": 0.73], human: 0) == (food | people))
        precondition(JourneyAlbumIndex.classify(["coffee": 0.62], human: 0) == food)
        precondition(JourneyAlbumIndex.classify(["restaurant": 0.88], human: 0) == 0)
        precondition(JourneyAlbumIndex.classify(["sky": 0.9, "adult": 0.3], human: 0.65) == people)
        precondition(JourneyAlbumIndex.classify(["statue": 0.8], human: 0.76) == 0)
        precondition(LibrarySection.allCases.map(\.shortcutKey.character) == ["1","2","3"])

        precondition(JourneyAlbum.allCases == [.food, .people])
        let suite = "Journey.Albums.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let root = FileManager.default.temporaryDirectory.appending(path: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let file = root.appending(path: "test-albums.plist")
        let library = JourneyLibrary(defaults: defaults, archive: LocalPhotoArchive(root: root))
        let feed = JourneyAlbumFeed()
        let cache = JourneyAlbumCache(file: file)
        try await library.load()
        await feed.refresh(library: library, cache: cache)
        precondition(feed.all.isEmpty && !feed.scanning)
        library.setShowingExamples(true)
        let examples = await JourneyAlbumIndex.inventory(catalog: library.catalog, assets: [])
        precondition(examples.contains { $0.id == "sunlit-cafe" })
        library.setShowingExamples(false)

        let cakeURL = JourneyPhoto.exampleURL("sunlit-cafe")!
        let result = try await library.importPhotos([.file(cakeURL), .file(cakeURL)])
        precondition(result.pendingCount == 1 && result.duplicates == 1)
        await feed.refresh(library: library, cache: cache)
        let cake = library.pending[0]
        precondition(cake.day == nil && feed.food.map(\.id) == [cake.id] && feed.people.isEmpty)
        precondition(feed.completed == 1 && feed.unavailable == 0)
        library.setAlbumMembership(true, in: .people, ids: [cake.id])
        await feed.refresh(library: library, cache: cache)
        precondition(feed.food.count == 1 && feed.people.count == 1)
        library.setAlbumMembership(false, in: .food, ids: [cake.id])
        let reopened = JourneyLibrary(defaults: defaults, archive: LocalPhotoArchive(root: root))
        try await reopened.load()
        let newCache = JourneyAlbumCache(file: file)
        let hits = await newCache.hits(for: [cake])
        precondition(hits == [food])
        await feed.refresh(library: reopened, cache: newCache)
        precondition(feed.food.isEmpty && feed.people.map(\.id) == [cake.id])
        precondition(reopened.pending.count == 1 && reopened.journeys.isEmpty)
        let peopleCovers = await JourneyAlbumIndex.preview(
            .people, catalog: reopened.catalog, assets: [], choices: reopened.albumChoices,
            reviews: [:], cache: newCache
        )
        let foodCovers = await JourneyAlbumIndex.preview(
            .food, catalog: reopened.catalog, assets: [], choices: reopened.albumChoices,
            reviews: [:], cache: newCache
        )
        precondition(peopleCovers.map(\.id) == [cake.id] && foodCovers.isEmpty)
        let tripID = await reopened.createJourneyFromPending(title: "茶歇", photoIDs: [cake.id])
        await feed.refresh(library: reopened, cache: newCache)
        precondition(tripID != nil && feed.people.first?.journeyID == tripID && feed.people.first?.day == nil)

        // Model a permitted but ungrouped asset without opening Photos during tests.
        var asset = shot(9527, seconds: 50)
        asset.systemAssetID = "mock"
        asset.systemAssetVersion = 1
        let linked = PhotoContext(photo: asset, journeyID: "day", journeyName: "旅程", day: asset.capturedDay)
        let catalog = PhotoCatalog(entries: [PhotoCatalogEntry(context: linked)])
        let inBoth = await JourneyAlbumIndex.inventory(catalog: catalog, assets: [asset])
        let lost = await JourneyAlbumIndex.inventory(catalog: catalog, assets: [])
        precondition(inBoth == [linked] && lost.isEmpty)
        await newCache.insert([asset.id: .init(version: 1, bits: food | people)])
        let available = await JourneyAlbumIndex.preview(
            .food, catalog: catalog, assets: [asset], choices: [:], reviews: [:], cache: newCache
        )
        let skipped = await JourneyAlbumIndex.preview(
            .food, catalog: catalog, assets: [asset], choices: [:],
            reviews: [asset.id: PhotoReview(decision: .skipped)], cache: newCache
        )
        let revoked = await JourneyAlbumIndex.preview(
            .food, catalog: catalog, assets: [], choices: [:], reviews: [:], cache: newCache
        )
        precondition(available.map(\.id) == [asset.id] && skipped.isEmpty && revoked.isEmpty)
        reopened.updateAlbumAssets([asset])
        await feed.refresh(library: reopened, cache: newCache)
        precondition(feed.all.count == 2 && feed.people.count == 2 && feed.food.first?.id == asset.id)
        precondition(feed.all.first?.day != nil && feed.all.last?.day == nil)
        reopened.toggleFavorite(asset.id)
        precondition(reopened.favoritePhotos.map(\.id) == [asset.id])
        reopened.openViewer(PhotoSelection(sequence: feed.people, index: 0))
        reopened.applySystemPhotos(.init(journeys: [], favorites: []), isConnected: true)
        precondition(reopened.activeViewer != nil)
        reopened.applySystemPhotos(.init(journeys: [], favorites: []), isConnected: false)
        precondition(reopened.activeViewer == nil && reopened.favoritePhotos.isEmpty)
        asset.systemAssetVersion = 2
        let misses = await newCache.hits(for: [.systemImage(asset)])
        precondition(misses.count == 1 && misses[0] == nil)
        let invalid = await JourneyAlbumIndex.identify(nil, network: false)
        precondition(invalid == nil)
        print("Albums: Vision food, dual categories, ungrouped and undated photos, edits, cache, revocation and viewer passed.")
    }

    static func reunionChecks() async throws {
        var first = shot(1, seconds: 0, longitude: -179.9997)
        first.assignedJourneyID = "first"
        first.capturedDay = "2024-02-01"
        var second = shot(2, seconds: 3_000_000, longitude: 179.9997)
        second.assignedJourneyID = "second"
        second.capturedDay = "2024-03-02"
        func find(_ a: JourneyPhoto, _ b: JourneyPhoto, skip: Bool = false) async -> JourneyReunion? {
            let trips = JourneyClustering.buildLocalJourneys(from: [a,b])
            return await JourneyReunion.find(in: trips, reviews: skip ? [a.id:PhotoReview(decision:.skipped)] : [:])
        }
        let pair = await find(first, second)
        let reversed = await find(second, first)
        precondition(pair?.days == 30 && reversed == pair && pair?.earlier.photoID == first.id)
        let skipped = await find(first, second, skip:true)
        precondition(skipped == nil)
        var invalid = second
        invalid.capturedDay = "2024-03-01"
        let close = await find(first, invalid)
        invalid.capturedDay = nil
        let unknown = await find(first, invalid)
        invalid = second
        invalid.lat = nil
        let unlocated = await find(first, invalid)
        invalid = second
        invalid.lon = 179.99
        let far = await find(first, invalid)
        invalid = second
        invalid.assignedJourneyID = first.assignedJourneyID
        let same = await find(first, invalid)
        precondition(close == nil && unknown == nil && unlocated == nil && far == nil && same == nil)
        var day1 = first, day2 = invalid
        day1.lat = 31.19594; day1.lon = 121.44709
        day2.lat = day1.lat; day2.lon = day1.lon
        let trip = JourneyClustering.buildLocalJourneys(from:[day1,day2])[0]
        precondition(Set(trip.days.map(trip.filterLabel)).count == 2)
        var souvenir = day1
        souvenir.capturedDay = nil
        souvenir.capturedTimestamp = nil
        let mixed = JourneyClustering.buildLocalJourneys(from: [souvenir, day2])[0]
        precondition(mixed.firstDay == day2.capturedDay && mixed.latestDay == mixed.firstDay)
        precondition(mixed.days.count == 2 && mixed.days.last?.captureDate == nil)
        precondition(mixed.filterLabel(for: mixed.days.last!) == JourneyDay.keepsakes)
        precondition(mixed.openingLine == nil && !mixed.name.contains("两天"))
        let suite = "Journey.scope.\(UUID())"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let library = JourneyLibrary(defaults: UserDefaults(suiteName:suite)!)
        library.applySystemPhotos(.init(journeys: [mixed], favorites: []), isConnected: true)
        precondition(library.availableRecallMonthDays() == ["03-02"])
        let memories = library.photoContexts(for: mixed, dayID: JourneyDay.undatedID)
        precondition(memories.count == 1 && memories.first?.id == souvenir.id && memories.first?.day == nil)
        let scoped = library.photoContexts(for:trip, dayID:trip.days[1].id)
        precondition(scoped.map(\.id) == [day2.id] && library.photoContexts(for:trip).count == 2)

        let stage = (0..<6).map { i -> JourneyPhoto in
            var p = shot(i, seconds: i * 300, longitude: 120)
            p.visualEvidence = JourneyVisualEvidence(quality:nil, scene:nil, fingerprint:nil, brightness:nil, subject:.stage)
            return p
        }
        func groups(_ shots: [JourneyPhoto]) -> Int { JourneyPhotoScreening.qualifyingGroups(from:shots).count }
        precondition(groups(stage) == 1)
        precondition(groups(stage.map { var p = $0; p.visualEvidence?.subject = .meal; return p }) == 0)
        precondition(groups(stage.map { var p = $0; p.capturedTimestamp = 20; return p }) == 0)
        precondition(groups(Array(stage.dropLast())) == 0)
        let frequent = (0..<8).map { i -> JourneyPhoto in
            var shot = self.shot(i, seconds: i * 4_000_000, longitude: 120)
            shot.assignedJourneyID = "visit-\(i)"
            shot.capturedDay = "2025-0\(i+1)-10"
            return shot
        }
        let repeated = await JourneyReunion.find(in: JourneyClustering.buildLocalJourneys(from:frequent))
        precondition(repeated == nil)
        print("30-day return, leap day, antimeridian, distance, exclusions, daily stops, day filters and short events passed.")
    }

    static func paletteChecks() {
        let context = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let bounds = CGRect(x: 0, y: 0, width: 32, height: 32)
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(bounds)
        precondition(JourneyCoverPalette.sample(context.makeImage()!).primary == JourneyCoverPalette.neutral.primary)
        context.setFillColor(red: 0.90, green: 0.14, blue: 0.05, alpha: 1)
        context.fill(bounds)
        context.setFillColor(red: 0.08, green: 0.20, blue: 0.86, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 10, height: 32))
        let palette = JourneyCoverPalette.sample(context.makeImage()!)
        precondition(palette.primary.x > palette.primary.z && palette.accent.z > palette.accent.x)
        precondition(palette.primary.max() < 0.36 && palette.accent.max() < 0.61)
        print("Neutral and two-colour cover gradients passed.")
    }

    static func clusteringChecks() {
        let located = (0..<8).map { shot($0, seconds: $0 * 300, longitude: $0 < 4 ? -179.999 : 179.999) }
        let shuffled = Array(located.reversed())
        let assigned = JourneyClustering.cluster(shuffled)
        precondition(assigned.map(\.id) == shuffled.map(\.id))
        precondition(assigned.allSatisfy { $0.assignedJourneyID == "local-000000000000" })
        var screenshot = located
        screenshot[0].isScreenshot = true
        precondition(JourneyClustering.cluster(screenshot).allSatisfy { $0.assignedJourneyID == nil })
        var manual = located
        manual[0].assignedJourneyID = "A"
        manual[1].assignedJourneyID = "B"
        let protected = JourneyClustering.cluster(manual)
        precondition(protected == manual, "Two previously assigned journeys must not merge")
        let raw = (0..<12).map { shot($0, seconds: $0 * 180) }
        precondition(JourneyClustering.cluster(raw).allSatisfy { $0.assignedJourneyID != nil })
        var split = raw
        split[3].sourceKey = "other"
        precondition(JourneyClustering.cluster(split).allSatisfy { $0.assignedJourneyID == nil })
        let walk = (0..<10).map { shot($0, seconds: $0 * 540, longitude: $0 < 5 ? 0 : 0.04) }
        let stops = JourneyClustering.cluster(walk, source: .systemPhotos)
        precondition(stops.allSatisfy { $0.assignedJourneyID == "photos-trip-000000000000" })
        var distant = walk
        for i in 5..<10 { distant[i].lon = 1 }
        precondition(JourneyClustering.cluster(distant, source: .systemPhotos).allSatisfy { $0.assignedJourneyID == nil })
        var broken = walk
        for i in 5..<10 { broken[i].capturedTimestamp! += 7200 }
        precondition(JourneyClustering.cluster(broken, source: .systemPhotos).allSatisfy { $0.assignedJourneyID == nil })
        var night = Array(raw.prefix(8))
        for i in night.indices {
            night[i].batch = "import"
            if i >= 4 { night[i].capturedDay = "2026-11-13" }
        }
        precondition(JourneyClustering.cluster(night).allSatisfy { $0.assignedJourneyID != nil })
        print("Clustering checks passed.")
    }

    static func searchChecks() async throws {
        let suite = "app.local.journey.checks.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = JourneyLibrary(defaults: defaults)
        library.setShowingExamples(true)
        let catalog = library.catalog
        let hits = await catalog.searchIndex.search("ＫＹＯＴＯ　东山", in: catalog)!
        precondition(hits.journeys.count == 1 && hits.days.count == 1 && hits.photos.count == 4)
        let trip = hits.journeys[0]
        let day = hits.days[0].day
        precondition(hits.photos.allSatisfy { $0.day == day.date && $0.journeyID == trip.id })
        library.setNote("Café 雨巷", for: trip, day: day)
        library.renameJourney(trip.id, to: "深秋")
        let updated = library.catalog
        let renamed = await updated.searchIndex.search("深秋 cafe", in: updated)!
        precondition(renamed.journeys.first?.id == trip.id && renamed.photos.count == day.photos.count)
        let duplicateDay = Journey(id: "other", name: "另一次", latin: "", region: "",
                                   cover: trip.cover, days: [day])
        var index = JourneySearchIndex()
        for journey in [trip, duplicateDay] { index.add(journey, title: journey.name, notes: [:]) }
        let both = await index.search(day.date, in: catalog)!
        precondition(Set(both.days.map(\.id)).count == 2)
        for ascending in [false, true] {
            let grid = await updated.grid(for: .init(), oldestFirst: ascending, reviews: [:], favorites: [])!
            precondition(grid.sequence.count == updated.entries.count)
            let dates = grid.groups.compactMap(\.day)
            precondition(dates == dates.sorted(by: ascending ? (<) : (>)))
            for section in grid.groups {
                for (i, entry) in section.entries.enumerated() {
                    precondition(grid.sequence[section.offset + i].id == entry.id)
                }
            }
        }
        var system = shot(1, seconds: 5)
        system.systemAssetID = "system"
        system.filename = "cached.jpg"
        var local = shot(2, seconds: 1)
        local.filename = "local.jpg"
        local.capturedDay = nil
        let pair = PhotoCatalog(entries: [system, local].map { PhotoCatalogEntry(context: PhotoContext(photo: $0)) })
        let order = await pair.grid(for: .init(), oldestFirst: true, reviews: [:], favorites: [])!
        precondition(order.sequence.last?.id == local.id)
        let reviews = [system.id: PhotoReview(decision: .picked, rating: 4)]
        let filter = PhotoCatalogFilter(scope: .picked, source: .system, minimumRating: 4)
        precondition(pair.matching(filter, reviews: reviews, favorites: []).map(\.id) == [system.id])
        precondition(pair.matching(.init(source: .archive), reviews: [:], favorites: []).map(\.id) == [local.id])
        precondition(pair.matching(.init(scope: .favorites), reviews: [:], favorites: [local.id]).map(\.id) == [local.id])
        print("Search, filters and viewer ordering passed.")
    }

    static func galleryChecks() {
        let engine = InfiniteGalleryEngine()
        let photos = (0..<10_000).map { PhotoContext(photo: shot($0, seconds: $0)) }
        for width: CGFloat in [390, 1280] {
            let size = CGSize(width: width, height: 844)
            let plan = engine.plan(for: photos, in: size, compact: width < 680, revision: 1, day: nil)
            var peak = 0
            let positions: [CGFloat] = [-plan.loopHeight - 1, -450, 0, 700, plan.loopHeight - 1, plan.loopHeight + 1]
            for scroll in positions {
                engine.scrollY = scroll
                let window = plan.placements(at: scroll)
                peak = max(peak, window.count)
                var reference: [String: CGFloat] = [:]
                for column in plan.columns {
                    for tile in column {
                        let raw = tile.baseY - scroll * tile.parallaxRate
                        let y = raw - floor((raw + 520) / plan.loopHeight) * plan.loopHeight
                        if y <= size.height + 520 { reference[tile.id] = y }
                    }
                }
                precondition(window.count == reference.count)
                for position in window {
                    let tile = position.tile
                    precondition(abs(reference[tile.id]! - position.y) < 0.0001)
                    if (0...size.height).contains(position.y) {
                        let hit = engine.hitTest(point: CGPoint(x: tile.xCenter, y: position.y))
                        precondition(hit?.tile.id == tile.id)
                    }
                }
            }
            precondition(peak < 50)
            print("Gallery width \(Int(width)), peak \(peak) placements in 10,000 photos.")
        }
    }

    static func hoverChecks() {
        let p = CGPoint(x: 100, y: 180)
        var hover = GalleryDwell()
        precondition(hover.advance(to: 42) == nil)
        for i in 0..<70 {
            let time = Double(i) / 60
            hover.move(CGPoint(x: 10 + 5 * i, y: 180), over: "first", at: time)
            let sweep = hover.advance(to: time)!
            precondition(!sweep.hold && !sweep.enter && hover.trail.count <= 18)
        }
        hover.leave(at: 1.2)
        precondition(hover.advance(to: 1.36)!.opacity < 1)
        precondition(hover.advance(to: 1.60) == nil)

        hover.move(p, over: "first", at: 3)
        let early = hover.advance(to: 3.6)!
        hover.move(CGPoint(x: 102, y: 181), over: "first", at: 4)
        let late = hover.advance(to: 5.4)!
        precondition(early.hold && late.charge > early.charge && late.charge > 0.9)
        hover.move(CGPoint(x: 106, y: 182), over: "first", at: 5.41)
        hover.move(p, over: "second", at: 5.45)
        precondition(hover.trail.count == 1)
        precondition(hover.advance(to: 5.51)!.charge == 0)
        hover.leave(at: 7.92)
        precondition(hover.advance(to: 8.05)!.burst == 0 && !hover.tracking)
        precondition(hover.advance(to: 9) == nil)
        for hz in [30, 60, 120] {
            hover.move(p, over: "second", at: 0)
            var visits = 0
            for i in 0...hz * 4 {
                let time = Double(i) / Double(hz)
                let f = hover.advance(to: time)
                if time < GalleryDwell.duration { precondition(!hover.bursting) }
                if f?.enter == true {
                    visits += 1
                    precondition(abs(time - GalleryDwell.duration - GalleryDwell.burstDuration) < 0.04)
                }
            }
            precondition(visits == 1 && !hover.tracking && hover.trail.isEmpty)
        }
        let engine = InfiniteGalleryEngine()
        let photos = [PhotoContext(photo: shot(1, seconds: 0))]
        let plan = engine.plan(for: photos, in: CGSize(width: 1160, height: 780), compact: false, revision: 1, day: nil)
        let first = plan.columns[0][0]
        let hit = engine.hitTest(point: CGPoint(x: first.xCenter, y: first.baseY))!
        precondition(engine.hitTest(point: CGPoint(x: hit.rect.minX + 1, y: hit.rect.minY + 1)) == nil)
        engine.step(now: 0)
        engine.step(now: 0.03)
        let frozen = engine.scrollY
        engine.isHoverLocked = true
        engine.step(now: 0.06)
        precondition(engine.scrollY == frozen)
        engine.applyScrollWheel(deltaY: 12)
        precondition(!engine.isHoverLocked && engine.scrollY < frozen)
        engine.isHoverLocked = true
        engine.finishTransitionReset()
        precondition(!engine.isHoverLocked)
        let url = JourneyPhoto.exampleURL("27586826")!
        let cg = PhotoSource.thumbnail(at: url, limit: 640)!
        let tile = GalleryHoverTarget(tileID: "0", photoID: "test", rect: CGRect(x: 20, y: 20, width: 100, height: 225),
                                      radius: 12, image: cg)
        let uv = tile.photoPoint(CGPoint(x: 70, y: 132.5))
        precondition(simd_distance(uv, SIMD2<Float>(repeating: 0.5)) < 0.001)
        let edge = tile.photoPoint(CGPoint(x: 20, y: 75))
        precondition(edge.x > 0 && edge.x < 0.5 && edge.y > 0 && edge.y < 0.5)
        precondition(GalleryGrainRenderer.shared?.texture(for: cg) != nil)
        print("Gallery pointer: traces, dwell timing, interruptions, crop mapping and Metal pipelines passed.")
    }

    static func galleryReturnChecks() {
        for autoplay in [false, true] {
            let engine = InfiniteGalleryEngine()
            engine.isAutoScrolling = autoplay
            engine.scrollY = 269
            engine.pressedTileID = "held"
            engine.pressedPhotoIndex = 4
            engine.pressCharge = 1
            engine.isExploding = true
            for frame in 0...20 { engine.step(now: Double(frame) / 60) }
            precondition(engine.explodeProgress == 1)
            // Navigation can interrupt a pointer sequence before its end event.
            engine.isDragging = true
            engine.finishTransitionReset()
            precondition(!engine.isExploding && engine.explodeProgress == 0)
            precondition(!engine.isDragging && engine.pressedTileID == nil)
            precondition(engine.pressedPhotoIndex == nil && engine.pressCharge == 0)
            precondition(engine.lastFrameTime == nil && engine.isAutoScrolling == autoplay)
            engine.step(now: 60)
            precondition(engine.scrollY == 269)
            engine.step(now: 60.02)
            precondition(autoplay ? engine.scrollY > 269 : engine.scrollY == 269)
        }
    }

    static func passageChecks() async throws {
        precondition(MemoryLayout<PassageFrame>.stride == 144)
        for count in [1, 35, 36, 37, 10000] {
            for selected in [0, count / 2, count - 1] {
                let range = JourneySpaceGallery.corridorRange(count: count, selected: selected)
                precondition(range.count == min(36, count) && range.contains(selected))
                precondition(range.lowerBound >= 0 && range.upperBound <= count)
            }
        }
        let size = CGSize(width: 1280, height: 765)
        let original = PassageFrame(pose: PassagePose(), photoAspect: 1.5, size: size, hasDepth: true)
        let uv = SIMD2<Float>(0.55, 0.42)
        let flat = original.project(uv, depth: 0)
        precondition(simd_distance(flat, original.project(uv, depth: 1)) < 0.00001)
        precondition(abs(flat.x - (0.5 + (uv.x - 0.5) * 0.785 * 1.5 * 765 / 1280)) < 0.0001)
        let cloud = PassageFrame(pose: PassagePose(travel: PassagePose.cloud), photoAspect: 1.5,
                                 size: size, hasDepth: true)
        let near = cloud.project(uv, depth: 1)
        let far = cloud.project(uv, depth: 0)
        precondition(near.z < far.z && abs(near.x - far.x) > 0.04)
        let inside = PassageFrame(pose: PassagePose(travel: 1, anchor: uv), photoAspect: 1.5,
                                  size: size, hasDepth: true)
        for d: Float in [0, 0.5, 1] {
            let aimed = inside.project(uv, depth: d)
            precondition(abs(aimed.x - 0.5) < 0.001 && abs(aimed.y - 0.5) < 0.001)
        }
        for i in 0..<PassageMovie.frames {
            let pose = PassagePose.film(at: Float(i) / Float(PassageMovie.frames - 1), anchor: uv, orbit: .zero)
            precondition((0...1).contains(pose.travel))
            if i == 0 || i == PassageMovie.frames - 1 { precondition(pose.travel < 0.0001) }
            for aspect: Float in [0.55, 1.5, 3.4] {
                let frame = PassageFrame(pose: pose, photoAspect: aspect, size: size, hasDepth: true)
                let projected = frame.project(uv, depth: 0.85)
                precondition(projected.z > 0.05 && projected.x.isFinite && projected.y.isFinite)
            }
        }

        let ridge = JourneyPhoto(id: "27586826", name: "山脊")
        let artwork = try await PassageArtwork.load(photo: ridge, source: ridge.imageSource(archiveFolder: nil)!,
                                                    recipe: .default)
        let picked = artwork.scene.pick(SIMD2(flat.x, flat.y), frame: original)
        precondition(artwork.scene.hasDepth && picked != nil && simd_distance(picked!, uv) < 0.02)
        precondition(artwork.scene.pick(SIMD2(0.01, 0.01), frame: original) == nil)
        let output = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: output) }
        let marker = Data("previous movie".utf8)
        try marker.write(to: output)
        let cancelled = Task {
            try await PassageMovie.save(artwork, anchor: uv, orbit: .zero, to: output) { _ in }
        }
        cancelled.cancel()
        do { try await cancelled.value; preconditionFailure("Cancelled movie was saved") }
        catch is CancellationError {}
        let untouched = try Data(contentsOf: output)
        precondition(untouched == marker)
        try await PassageMovie.save(artwork, anchor: uv, orbit: .zero, to: output) { _ in }
        let movie = AVURLAsset(url: output)
        let duration = try await movie.load(.duration)
        let tracks = try await movie.loadTracks(withMediaType: .video)
        precondition(tracks.count == 1 && abs(duration.seconds - 8) < 0.001)
        let dimensions = try await tracks[0].load(.naturalSize)
        let fps = try await tracks[0].load(.nominalFrameRate)
        precondition(dimensions == CGSize(width: 1920, height: 1080) && abs(fps - 30) < 0.01)
        print("Projection, picking, corridor, cancellation and 8s Metal movie passed.")
    }

    static func archiveChecks() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "JourneyTest-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        let archive = LocalPhotoArchive(root: root)
        let url = Bundle.main.url(forResource: "journey-27586826", withExtension: "webp")!
        let other = Bundle.main.url(forResource: "journey-31419678", withExtension: "webp")!
        var log: [Int] = []
        let (a, first) = try await archive.importItems([
            .picked(name: "1") { try Data(contentsOf: url) },
            .file(url), .picked(name: "2") { try Data(contentsOf: other) },
            .picked(name: "empty") { nil }, .picked(name: "broken") { Data([0, 1]) }
        ]) { log.append($0) }
        print(first, log)
        precondition(log == [1,2,3,4,5] && first.imported == 2 && first.duplicates == 1 && first.failed == ["empty","broken"])
        precondition(a.photos.count == 2 && a.photos.first?.batch == a.photos.last?.batch)
        let image = a.folder.appending(path: a.photos[0].filename!)
        try fm.removeItem(at: image)
        let (b, second) = try await archive.importItems([.picked(name:"again") {
            _ = try await archive.assignJourney(photoIDs: [a.photos[1].id], journeyID:"kept")
            return try Data(contentsOf: url)
        }]) { _ in }
        precondition(second.restored == 1 && fm.fileExists(atPath: image.path))
        precondition(b.photos[1].assignedJourneyID == "kept")
        let archive2 = LocalPhotoArchive(root: root)
        let c = try await archive2.snapshot()
        precondition(c.photos == b.photos)
        let staging = try fm.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix(".import") }
        precondition(staging.isEmpty)
        print("Import, deduplication, failures, restore, interleaved assignment, reload and cleanup OK")
    }
}
