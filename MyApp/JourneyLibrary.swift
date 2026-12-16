import CoreLocation
import CryptoKit
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers

nonisolated struct JourneySpot: Codable, Identifiable, Hashable, Sendable {
    let name: String
    let coords: [Double]
    let photoIDs: [String]

    var id: String { name }

    var coordinate: CLLocationCoordinate2D? {
        guard coords.count == 2 else { return nil }
        let c = CLLocationCoordinate2D(latitude: coords[0], longitude: coords[1])
        return CLLocationCoordinate2DIsValid(c) ? c : nil
    }
}

nonisolated struct JourneyArea: Codable, Hashable, Sendable {
    let name: String
    let coords: [Double]

    var coordinate: CLLocationCoordinate2D? {
        guard coords.count == 2 else { return nil }
        let c = CLLocationCoordinate2D(latitude: coords[0], longitude: coords[1])
        return CLLocationCoordinate2DIsValid(c) ? c : nil
    }
}

nonisolated struct JourneyPhoto: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    var source: URL?
    var filename: String?
    var capturedDay: String?
    var width: Int?
    var height: Int?
    var colors: [String]?
    var hasHDR: Bool?
    var hasSpatial: Bool?
    var hasDepth: Bool?
    var lat: Double?
    var lon: Double?
    var capturedTimestamp: Double?
    var capturedClock: String?
    var device: String?
    var sourceKey: String?
    var batch: String?
    var format: String?
    var assignedJourneyID: String?
    var isScreenshot: Bool?
    var systemAssetID: String?
    var systemAssetVersion: Double?
    var isLivePhoto: Bool?
    var isSystemFavorite: Bool?
    var hasCameraCaptureMetadata: Bool?
    var isVerifiedJourneyPhoto: Bool?
    var visualEvidence: JourneyVisualEvidence?

    var aspectRatio: Double {
        guard let w = width, let h = height, w > 0, h > 0 else { return 1.5 }
        return Double(w) / Double(h)
    }

    var isHDRCapable: Bool {
        hasHDR == true
    }

    var isSpatialCapable: Bool {
        hasSpatial == true || hasDepth == true || id == "27586826"
    }

    var hasValidCoordinate: Bool {
        guard let lat, let lon else { return false }
        return lat.isFinite && lon.isFinite && abs(lat) <= 90 && abs(lon) <= 180
    }

    var coordinate: CLLocationCoordinate2D? {
        guard hasValidCoordinate, let lat, let lon else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    func imageSource(archiveFolder: URL?) -> JourneyImageSource? {
        if let filename, let archiveFolder {
            return .file(archiveFolder.appending(path: filename))
        }
        if let systemAssetID {
            return .photos(id: systemAssetID, version: systemAssetVersion)
        }
        return imageURL(archiveFolder: archiveFolder).map(JourneyImageSource.file)
    }

    func imageURL(archiveFolder: URL?) -> URL? {
        if let filename {
            return archiveFolder?.appending(path: filename)
        }
        return Self.exampleURL(id)
    }

    static func exampleURL(_ id: String) -> URL? {
        let ext = id == "sunlit-cafe" ? "png" : "webp"
        return Bundle.main.url(forResource: "journey-" + id, withExtension: ext)
            ?? Bundle.main.url(forResource: "journey-" + id, withExtension: ext, subdirectory: "ExampleMedia")
    }

}

nonisolated struct JourneyDay: Codable, Identifiable, Hashable, Sendable {
    static let undatedID = "未知日期"
    static let keepsakes = "散落的时光"
    var captureDate: String? { date == Self.undatedID ? nil : date }
    let date: String
    let title: String
    let place: String
    let note: String
    let coords: [Double]?
    let times: [String]?
    let spots: [JourneySpot]?
    let area: JourneyArea?
    let photos: [JourneyPhoto]

    var id: String { date }

    var coordinate: CLLocationCoordinate2D? {
        guard let coords, coords.count == 2 else { return nil }
        let c = CLLocationCoordinate2D(latitude: coords[0], longitude: coords[1])
        return CLLocationCoordinate2DIsValid(c) ? c : nil
    }

    var timeRangeCaption: String {
        guard let times, !times.isEmpty else { return "" }
        let unique = Array(NSOrderedSet(array: times)).compactMap { $0 as? String }.filter { !$0.isEmpty }
        return unique.joined(separator: "–")
    }

    var sampleHexLists: [[String]] {
        guard !photos.isEmpty else { return [] }
        let indices = [0, photos.count / 2, photos.count - 1]
        return indices.compactMap { photos[$0].colors }
    }
}

nonisolated struct Journey: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let latin: String
    let region: String
    var start: String?
    let cover: String
    var coords: [Double]?
    let days: [JourneyDay]
    var isLocalCluster: Bool?
    var experience: JourneyExperience?

    var photos: [JourneyPhoto] { days.flatMap(\.photos) }
    var photoCount: Int { days.reduce(0) { $0 + $1.photos.count } }
    var coverPhoto: JourneyPhoto? { photo(id: cover) ?? days.lazy.compactMap(\.photos.first).first }

    func photo(id: String) -> JourneyPhoto? {
        for day in days {
            if let match = day.photos.first(where: { $0.id == id }) { return match }
        }
        return nil
    }
    var firstDay: String {
        if let start, start != JourneyDay.undatedID { return start }
        return days.first(where: { $0.captureDate != nil })?.date ?? ""
    }
    var latestDay: String { days.last(where: { $0.captureDate != nil })?.date ?? "" }
    var year: String { String(latestDay.prefix(4)) }
    var hasSpatialCover: Bool { days.contains { $0.photos.contains(where: \.isSpatialCapable) } }
    var isSystemPhotoDay: Bool { id.hasPrefix("photos-day-") }
    var openingLine: String? {
        let datedCount = days.count(where: { $0.captureDate != nil })
        guard datedCount > 0 else { return nil }
        let type = experience ?? (datedCount > 1 ? .travel : nil)
        let stops = days.reduce(0) { $0 + ($1.spots?.count ?? 0) }
        return type?.openingLine(days: datedCount, stops: stops)
    }

    func filterLabel(for day: JourneyDay) -> String {
        guard let date = day.captureDate else { return JourneyDay.keepsakes }
        guard let place = Self.displayPlace(day.place) else { return EditorialDate.monthDay(date) }
        if days.contains(where: { $0.id != day.id && Self.displayPlace($0.place) == place }) {
            return "\(place) · \(EditorialDate.monthDay(date))"
        }
        return place
    }

    var dateCaption: String {
        latestDay.isEmpty ? "" : EditorialDate.outingRange(start: firstDay, end: latestDay)
    }

    var dotDateCaption: String {
        latestDay.isEmpty ? "" : EditorialDate.dotRange(start: firstDay, end: latestDay)
    }

    var shortRegionTag: String {
        if isSystemPhotoDay || region == "本地归档" { return "" }
        return region.components(separatedBy: " · ").first ?? region
    }

    static func examples() throws -> [Journey] {
        guard let url = Bundle.main.url(forResource: "JourneyExamples", withExtension: "json")
            ?? Bundle.main.url(forResource: "JourneyExamples", withExtension: "json", subdirectory: "ExampleMedia")
        else { throw CocoaError(.fileNoSuchFile) }

        return try JSONDecoder().decode([Journey].self, from: Data(contentsOf: url))
            .sorted { $0.latestDay > $1.latestDay }
    }
}

nonisolated struct PhotoContext: Identifiable, Hashable, Sendable {
    let photo: JourneyPhoto
    var journeyID: String?
    var journeyName: String = "待归类"
    var day: String?
    var place: String?

    var id: String { photo.id }
}

struct PhotoSelection: Identifiable {
    enum InitialPanel: Hashable {
        case none
        case info
        case edit
    }

    let sequence: [PhotoContext]
    let index: Int
    var initialPanel: InitialPanel = .none
    var initialSpatial: Bool = false

    var id: String { "\(sequence[index].id)-\(initialPanel)-\(initialSpatial)" }
}

struct RecallEntry: Identifiable {
    let journey: Journey
    let day: JourneyDay
    let dayIndex: Int

    var id: String { "\(journey.id):\(day.date)" }
}

struct MapPlaceGroup: Identifiable, Hashable {
    let id: String
    let name: String
    let region: String
    let latitude: Double
    let longitude: Double
    let photos: [PhotoContext]
    let journeyID: String?
    let dayID: String?
    let dayLabel: String?

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var regionDisplay: String {
        region == "本地归档" ? "" : region.replacingOccurrences(of: " · ", with: " ")
    }

    var coverPhoto: JourneyPhoto? {
        photos.first?.photo
    }
}

@MainActor @Observable
final class JourneyLibrary {
    private let archive: LocalPhotoArchive
    private let defaults: UserDefaults

    private let exampleJourneys: [Journey]
    let exampleLoadFailed: Bool

    private(set) var imported: [JourneyPhoto] = []
    private(set) var localJourneys: [Journey] = []
    private(set) var systemJourneys: [Journey] = []
    private var hasSystemPhotoAccess = false
    private(set) var photoIndexRevision = 0
    // This is the authorized, ungrouped PhotoKit inventory, shared with the original scan.
    private(set) var albumAssets: [JourneyPhoto] = []
    private(set) var albumRevision = 0
    private(set) var albumChoices: [String: JourneyAlbumChoice] = [:]
    var didResolveSystemPhotoIndex = false
    var isPersonalMemorySourceReady: Bool { !isLoading && didResolveSystemPhotoIndex }
    private var savedFavorites: Set<String>
    private var systemFavorites: Set<String> = []
    private var excludedSystemFavorites: Set<String>
    private(set) var favorites: Set<String>
    private(set) var edits: [String: PhotoRecipe]
    private(set) var editRevision = 0
    private(set) var photoReviews: [String: PhotoReview]
    private(set) var catalog = PhotoCatalog()
    private(set) var filterRevision = 0
    private(set) var customTitles: [String: String]
    private(set) var suggestedTitles: [String: String] = [:]
    @ObservationIgnored private var coverSubjects: [String: String]
    @ObservationIgnored private var hasPendingSubjects = false
    private(set) var customNotes: [String: String]
    private(set) var customCovers: [String: String]
    private(set) var bookmarkedJourneys: Set<String>
    private(set) var inscriptions: [String: String]
    #if os(macOS)
    private(set) var coverLayouts: [String: String]
    #endif
    var protectedPhotoIDs: Set<String> { savedFavorites.union(customCovers.values) }
    private(set) var readingMarks: [String: Int]
    private(set) var lastOpenedJourneyID: String
    private(set) var hdrEnabled: Bool
    private(set) var archiveFolder: URL?
    private(set) var importProgress: Double?
    var isImporting: Bool { importProgress != nil }
    private(set) var isLoading = true
    private(set) var toastMessage: String?
    var activeViewer: PhotoSelection?

    func openViewer(_ selection: PhotoSelection) {
        activeViewer = selection
    }

    func closeViewer() {
        activeViewer = nil
    }

    private var hasStartedLoading = false
    private var appliedArchiveRevision = -1
    private var toastTask: Task<Void, Never>?

    private enum Keys {
        static let coverSubjects = "journey.coverSubjects.v1"
        static let favorites = "journey.v08.favorites"
        static let excludedSystemFavorites = "journey.photos.favoriteExclusions"
        static let favoritesSeeded = "journey.v08.favoritesSeeded"
        static let edits = "journey.v08.edits"
        static let photoReviews = "journey.photoReviews"
        static let titles = "journey.v08.titles"
        static let notes = "journey.v08.notes"
        static let covers = "journey.v08.covers"
        static let bookmarks = "journey.collection.bookmarks"
        static let inscriptions = "journey.collection.inscriptions"
        static let coverLayouts = "journey.collection.coverLayouts"
        static let marks = "journey.v08.marks"
        static let migratedPhotoDays = "journey.photos.migratedDays"
        static let lastJourney = "journey.v08.lastJourney"
        static let hdrEnabled = "journey.v08.hdrEnabled"
    }

    init(defaults: UserDefaults = .standard, archive: LocalPhotoArchive = LocalPhotoArchive()) {
        self.archive = archive
        self.defaults = defaults
        if let data = defaults.data(forKey: "journey.albumChoices.v1"),
           let values = try? JSONDecoder().decode([String: JourneyAlbumChoice].self, from: data) {
            albumChoices = values
        }
        coverSubjects = defaults.dictionary(forKey: Keys.coverSubjects) as? [String: String] ?? [:]

        excludedSystemFavorites = Set(defaults.stringArray(forKey: Keys.excludedSystemFavorites) ?? [])
        let initialFavorites: Set<String>
        if defaults.bool(forKey: Keys.favoritesSeeded) {
            initialFavorites = Set(defaults.stringArray(forKey: Keys.favorites) ?? [])
        } else {
            initialFavorites = Set(defaults.stringArray(forKey: "journey.favorites") ?? [])
            defaults.set(initialFavorites.sorted(), forKey: Keys.favorites)
            defaults.set(true, forKey: Keys.favoritesSeeded)
        }

        favorites = initialFavorites
        savedFavorites = initialFavorites

        if let data = defaults.data(forKey: Keys.edits),
           let decoded = try? JSONDecoder().decode([String: PhotoRecipe].self, from: data) {
            edits = decoded
        } else {
            edits = [:]
        }

        photoReviews = defaults.data(forKey: Keys.photoReviews)
            .flatMap { try? JSONDecoder().decode([String: PhotoReview].self, from: $0) } ?? [:]

        customTitles = (defaults.dictionary(forKey: Keys.titles) as? [String: String]) ?? [:]
        customNotes = (defaults.dictionary(forKey: Keys.notes) as? [String: String]) ?? [:]
        customCovers = (defaults.dictionary(forKey: Keys.covers) as? [String: String]) ?? [:]
        bookmarkedJourneys = Set(defaults.stringArray(forKey: Keys.bookmarks) ?? [])
        inscriptions = defaults.dictionary(forKey: Keys.inscriptions) as? [String: String] ?? [:]
        #if os(macOS)
        coverLayouts = defaults.dictionary(forKey: Keys.coverLayouts) as? [String: String] ?? [:]
        #endif
        readingMarks = (defaults.dictionary(forKey: Keys.marks) as? [String: Int]) ?? [:]
        lastOpenedJourneyID = defaults.string(forKey: Keys.lastJourney) ?? ""
        hdrEnabled = defaults.object(forKey: Keys.hdrEnabled) == nil ? true : defaults.bool(forKey: Keys.hdrEnabled)

        do {
            exampleJourneys = try Journey.examples()
            exampleLoadFailed = false
        } catch {
            exampleJourneys = []
            exampleLoadFailed = true
        }
        refreshJourneys()
    }

    private(set) var showingExamples = false
    var canShowExamples: Bool {
        !hasSystemPhotoAccess && imported.isEmpty && systemJourneys.isEmpty && !exampleJourneys.isEmpty
    }
    var previewJourneys: [Journey] { showingExamples && canShowExamples ? exampleJourneys : [] }

    func setShowingExamples(_ show: Bool) {
        guard show != showingExamples, !show || canShowExamples else { return }
        showingExamples = show
        albumRevision += 1
        refreshJourneys()
        photoIndexRevision += 1
    }

    var personalJourneys: [Journey] { localJourneys + systemJourneys }

    private(set) var journeys: [Journey] = []
    private(set) var journeyYears: [String] = []
    private(set) var overviewCoordinates: [CLLocationCoordinate2D] = []
    private(set) var pending: [PhotoContext] = []
    private(set) var lastPendingImport = Set<String>()

    private func refreshJourneys() {
        if !canShowExamples { showingExamples = false }
        let personal = personalJourneys
        journeys = (personal.isEmpty ? previewJourneys : personal).sorted { a, b in
            if a.latestDay != b.latestDay { return a.latestDay > b.latestDay }
            let aTime = a.days.last?.times?.last ?? ""
            let bTime = b.days.last?.times?.last ?? ""
            if aTime != bTime { return aTime > bTime }
            return a.id < b.id
        }
        refreshSuggestedTitles()
        journeyYears = Set(journeys.map(\.year)).sorted(by: >)
        overviewCoordinates = journeys.flatMap { journey in
            journey.days.flatMap { day -> [CLLocationCoordinate2D] in
                guard let spots = day.spots, !spots.isEmpty else {
                    return day.coordinate.map { [$0] } ?? []
                }
                let ids = Set(day.photos.map(\.id))
                return spots.compactMap { ids.isDisjoint(with: $0.photoIDs) ? nil : $0.coordinate }
            }
        }
        refreshCatalog()
    }

    var totalArchiveCount: Int {
        imported.count + systemJourneys.reduce(0) { $0 + $1.photoCount }
    }

    var allJourneyPhotos: [PhotoContext] {
        journeys.flatMap { photoContexts(for: $0) }
    }

    var favoritePhotos: [PhotoContext] {
        let original = (allJourneyPhotos + pending).filter { favorites.contains($0.id) }
        let extra = favorites.subtracting(original.map(\.id))
        guard !extra.isEmpty else { return original }
        return original + albumAssets.filter { extra.contains($0.id) }.map { PhotoContext.systemImage($0) }
    }

    func journey(for id: String) -> Journey? {
        systemJourneys.first { $0.id == id }
            ?? localJourneys.first { $0.id == id }
            ?? previewJourneys.first { $0.id == id }
    }

    func title(for journey: Journey) -> String {
        let custom = customTitles[journey.id]?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let custom, !custom.isEmpty { return custom }
        return suggestedTitles[journey.id] ?? journey.name
    }

    private func subjectKey(_ photo: JourneyPhoto) -> String {
        "\(photo.id)#\(photo.systemAssetVersion ?? 0)"
    }

    #if os(macOS)
    private func titleIdeas(_ trip: Journey) -> [String] {
        var notes: [String] = []
        if let line = inscriptions[trip.id] { notes.append(line) }
        for day in trip.days {
            let text = note(for: trip, day: day)
            if !text.isEmpty { notes.append(text) }
        }
        let cover = coverPhoto(for: trip)
        let hint = cover.flatMap { coverSubjects[subjectKey($0)] }.flatMap(JourneySubject.init(rawValue:))
        return JourneyTitleIdeas.ranked(trip, notes: notes, cover: cover?.id ?? trip.cover,
                                        hint: hint, favorites: favorites, reviews: photoReviews)
    }

    func alternativeTitles(for trip: Journey) -> [String] {
        let otherTitles = Set(journeys.lazy.filter { $0.id != trip.id }.map { self.title(for: $0) })
        var seen: Set<String> = [title(for: trip)]
        let options = (titleIdeas(trip) + JourneyTitleIdeas.quiet(trip)).filter { seen.insert($0).inserted }
        let preferred = options.filter { !otherTitles.contains($0) }
        return Array((preferred + options.filter { otherTitles.contains($0) }).prefix(3))
    }
    #endif

    private func refreshSuggestedTitles() {
        let personal = personalJourneys
        var overrides: [String: String] = [:]
        let automatic = personal.filter { customTitles[$0.id] == nil }
        let reserved = Set(customTitles.values)
        #if os(macOS)
        // Use the least recently chosen line once the vocabulary for a scene
        // runs out. Inserting newer journeys must not shuffle earlier ones.
        var lastUsed: [String: Int] = [:]
        var recent = [String]()
        for trip in personal.sorted(by: { ($0.firstDay, $0.id) < ($1.firstDay, $1.id) }) {
            let place = trip.days.first?.place ?? ""
            defer {
                recent.append(place)
                if recent.count > 8 { recent.removeFirst() }
            }
            guard customTitles[trip.id] == nil else { continue }
            var ideas = titleIdeas(trip)
            if !place.isEmpty, recent.contains(place) {
                // The location is already printed with the date. Avoid rows
                // of "eight o'clock in X", "nine o'clock in X" substitutions.
                let different = ideas.filter {
                    !$0.hasSuffix("点的\(place)") && $0 != "在\(place)停一停" && $0 != "镜头里的\(place)"
                }
                if !different.isEmpty { ideas = different }
                else { ideas = JourneyTitleIdeas.quiet(trip) + ideas }
            }
            if ideas.isEmpty { ideas = JourneyTitleIdeas.quiet(trip) }
            var available = ideas.filter { !reserved.contains($0) }
            if available.isEmpty { available = JourneyTitleIdeas.quiet(trip).filter { !reserved.contains($0) } }
            let name = available.min { lastUsed[$0, default: -1] < lastUsed[$1, default: -1] }
                ?? ideas.first ?? trip.name
            lastUsed[name] = overrides.count
            overrides[trip.id] = name
        }
        #else
        var used = reserved
        for trip in personal where trip.days.count == 1 && customTitles[trip.id] == nil {
            guard let cover = trip.coverPhoto, cover.visualEvidence?.subject == nil,
                  let raw = coverSubjects[subjectKey(cover)], let hint = JourneySubject(rawValue: raw),
                  hint != .other else { continue }
            overrides[trip.id] = JourneyNaming.title(days: trip.days, kind: trip.experience,
                                                     cover: trip.cover, coverHint: hint)
        }
        for trip in automatic.filter({ $0.latestDay.isEmpty }).sorted(by: { $0.id < $1.id }) {
            let preferred = overrides[trip.id] ?? trip.name
            guard !used.insert(preferred).inserted else { continue }
            if let other = keepsakeNames(for: trip).first(where: { !used.contains($0) }) {
                used.insert(other)
                overrides[trip.id] = other
            }
        }
        #endif
        let result = JourneyNaming.distinctTitles(for: automatic, overrides: overrides)
        if suggestedTitles != result { suggestedTitles = result }
    }

    /// Give newly created keepsakes distinct labels without rewriting a chosen name.
    func suggestedKeepsakeName(from names: [String]) -> String? {
        guard let first = names.first else { return nil }
        let taken = Set(personalJourneys.map { title(for: $0) })
        return names.first { !taken.contains($0) } ?? first
    }

    func keepsakeNames(for trip: Journey) -> [String] {
        guard trip.latestDay.isEmpty, let cover = trip.coverPhoto else { return [] }
        let topic = cover.visualEvidence?.subject ?? coverSubjects[subjectKey(cover)].flatMap(JourneySubject.init)
        return JourneyNaming.keepsakeNames(topic: topic, place: trip.days.first.flatMap { Journey.displayPlace($0.place) },
                                          count: trip.photoCount, seed: cover.id)
    }

    func refineJourneyTitles() async {
        // Let an incremental Photos update settle. Keep completed work across
        // cancellations, and only inspect covers that predate scene classification.
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled, !personalJourneys.isEmpty else { return }
        let revision = photoIndexRevision
        var newCount = 0
        for trip in journeys where trip.isLocalCluster == true && trip.days.count == 1 {
            guard !Task.isCancelled, revision == photoIndexRevision else { return }
            guard customTitles[trip.id] == nil, let cover = trip.coverPhoto,
                  cover.visualEvidence?.subject == nil, coverSubjects[subjectKey(cover)] == nil,
                  let source = cover.imageSource(archiveFolder: archiveFolder) else { continue }
            if let subject = await JourneyPhotoScreening.coverSubject(source) {
                guard !Task.isCancelled, revision == photoIndexRevision else { return }
                coverSubjects[subjectKey(cover)] = subject.rawValue
                hasPendingSubjects = true
                newCount += 1
                // Show the newest cards early without rebuilding the whole search index per cover.
                if newCount == 12 { publishCoverSubjects() }
            }
        }
        guard !Task.isCancelled, revision == photoIndexRevision else { return }
        publishCoverSubjects()
    }

    private func publishCoverSubjects() {
        guard hasPendingSubjects else { return }
        hasPendingSubjects = false
        let current = Set(journeys.compactMap { $0.coverPhoto.map(subjectKey) })
        coverSubjects = coverSubjects.filter { current.contains($0.key) }
        defaults.set(coverSubjects, forKey: Keys.coverSubjects)
        let previous = suggestedTitles
        refreshSuggestedTitles()
        if previous != suggestedTitles { refreshCatalog() }
    }

    func renameJourney(_ id: String, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        customTitles[id] = trimmed
        defaults.set(customTitles, forKey: Keys.titles)
        refreshSuggestedTitles()
        refreshCatalog()
        showToast("已更新旅程名称")
    }

    func coverPhoto(for journey: Journey) -> JourneyPhoto? {
        if let customID = customCovers[journey.id],
           let found = journey.photo(id: customID) {
            return found
        }
        return journey.coverPhoto
    }

    func setCoverPhoto(_ photoID: String, for journeyID: String) {
        customCovers[journeyID] = photoID
        defaults.set(customCovers, forKey: Keys.covers)
        showToast("已设为旅程封面")
    }

    #if os(macOS)
    func setCoverLayout(_ layout: CoverLayout?, for id: String) {
        guard journey(for: id) != nil, coverLayouts[id] != layout?.rawValue else { return }
        coverLayouts[id] = layout?.rawValue
        defaults.set(coverLayouts, forKey: Keys.coverLayouts)
    }
    #endif

    func toggleBookmark(for id: String) {
        guard journey(for: id) != nil else { return }
        if !bookmarkedJourneys.insert(id).inserted { bookmarkedJourneys.remove(id) }
        defaults.set(bookmarkedJourneys.sorted(), forKey: Keys.bookmarks)
    }

    static let inscriptionLimit = 48

    /// A book's inscription is independent of the notes written for individual days.
    func inscribe(_ text: String, for id: String) {
        guard journey(for: id) != nil else { return }
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        inscriptions[id] = line.isEmpty ? nil : String(line.prefix(Self.inscriptionLimit))
        defaults.set(inscriptions, forKey: Keys.inscriptions)
        #if os(macOS)
        let previous = suggestedTitles
        refreshSuggestedTitles()
        if previous != suggestedTitles { refreshCatalog() }
        #endif
    }

    func note(for journey: Journey, day: JourneyDay) -> String {
        let key = "\(journey.id):\(day.date)"
        return customNotes[key] ?? day.note
    }

    func setNote(_ text: String, for journey: Journey, day: JourneyDay) {
        let key = "\(journey.id):\(day.date)"
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        customNotes[key] = trimmed
        defaults.set(customNotes, forKey: Keys.notes)
        refreshSuggestedTitles()
        refreshCatalog()
        showToast(trimmed.isEmpty ? "已清空当天手记" : "手记已保存")
    }

    func recipe(for photoID: String) -> PhotoRecipe {
        edits[photoID] ?? .default
    }

    func hasCustomEdit(for photoID: String) -> Bool {
        if let r = edits[photoID] { return !r.isDefault }
        return false
    }

    func hasAutoHDR(for photo: JourneyPhoto) -> Bool {
        photo.isHDRCapable && !hasCustomEdit(for: photo.id)
    }

    func saveRecipe(_ recipe: PhotoRecipe, for photoID: String) {
        let previous = self.recipe(for: photoID)
        if recipe.isDefault {
            edits.removeValue(forKey: photoID)
        } else {
            edits[photoID] = recipe
        }
        if let data = try? JSONEncoder().encode(edits) {
            defaults.set(data, forKey: Keys.edits)
        }
        if previous != recipe {
            editRevision += 1
            showToast("调整已保存")
        }
    }

    func review(for photoID: String) -> PhotoReview {
        photoReviews[photoID] ?? PhotoReview()
    }

    func setDecision(_ decision: PhotoDecision, for photoIDs: Set<String>) {
        updateReviews(for: photoIDs) { $0.decision = decision }
    }

    func setRating(_ rating: Int, for photoIDs: Set<String>) {
        updateReviews(for: photoIDs) { $0.rating = min(5, max(0, rating)) }
    }

    private func updateReviews(for photoIDs: Set<String>, _ update: (inout PhotoReview) -> Void) {
        var updated = photoReviews
        for id in photoIDs {
            var review = review(for: id)
            update(&review)
            updated[id] = review.isEmpty ? nil : review
        }
        guard updated != photoReviews, let data = try? JSONEncoder().encode(updated) else { return }
        defaults.set(data, forKey: Keys.photoReviews)
        photoReviews = updated
        filterRevision += 1
    }

    func toggleFavorite(_ id: String) {
        let added = !favorites.contains(id)
        if added {
            savedFavorites.insert(id)
            excludedSystemFavorites.remove(id)
        } else {
            savedFavorites.remove(id)
            if systemFavorites.contains(id) { excludedSystemFavorites.insert(id) }
        }
        updateFavorites()
        defaults.set(savedFavorites.sorted(), forKey: Keys.favorites)
        defaults.set(excludedSystemFavorites.sorted(), forKey: Keys.excludedSystemFavorites)
        defaults.set(true, forKey: Keys.favoritesSeeded)
        showToast(added ? "已加入收藏" : "已移出收藏")
    }

    private func updateFavorites() {
        favorites = savedFavorites.union(systemFavorites.subtracting(excludedSystemFavorites))
        filterRevision += 1
    }

    func toggleHDR() {
        hdrEnabled.toggle()
        defaults.set(hdrEnabled, forKey: Keys.hdrEnabled)
        showToast(hdrEnabled ? "已开启高动态范围显示 (HDR)" : "已切换为标准亮度预览")
    }

    func markRead(journeyID: String, dayIndex: Int) {
        lastOpenedJourneyID = journeyID
        readingMarks[journeyID] = dayIndex
        defaults.set(lastOpenedJourneyID, forKey: Keys.lastJourney)
        defaults.set(readingMarks, forKey: Keys.marks)
    }

    func lastReadDayIndex(for journey: Journey) -> Int {
        let stored = readingMarks[journey.id] ?? 0
        return max(0, min(max(0, journey.days.count - 1), stored))
    }

    func photoContexts(for journey: Journey, dayID: String? = nil) -> [PhotoContext] {
        let name = title(for: journey)
        return journey.days.filter { dayID == nil || $0.id == dayID }.flatMap { day in
            day.photos.map {
                PhotoContext(
                    photo: $0,
                    journeyID: journey.id,
                    journeyName: name,
                    day: day.captureDate,
                    place: Journey.displayPlace(day.place)
                )
            }
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            toastMessage = nil
        }
    }

    // MARK: - On This Day (往年今日)

    func todayMonthDay() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd"
        return formatter.string(from: .now)
    }

    func recallEntries(for monthDay: String) -> [RecallEntry] {
        var result: [RecallEntry] = []
        for journey in journeys {
            for (idx, day) in journey.days.enumerated() {
                if let date = day.captureDate, String(date.suffix(5)) == monthDay {
                    result.append(RecallEntry(journey: journey, day: day, dayIndex: idx))
                }
            }
        }
        return result.sorted { $0.day.date > $1.day.date }
    }

    func availableRecallMonthDays() -> [String] {
        let set = Set(journeys.flatMap { $0.days.compactMap(\.captureDate).map { String($0.suffix(5)) } })
        return set.sorted()
    }

    func nearestRecallMonthDay(to target: String) -> String? {
        let available = availableRecallMonthDays()
        guard !available.isEmpty else { return nil }
        func dayOfYear(_ mmdd: String) -> Int {
            let parts = mmdd.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 2 else { return 0 }
            let daysInMonth = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
            let prefix = daysInMonth.prefix(max(0, parts[0] - 1)).reduce(0, +)
            return prefix + parts[1]
        }
        let t = dayOfYear(target)
        return available.min { a, b in
            let da = abs(dayOfYear(a) - t)
            let db = abs(dayOfYear(b) - t)
            let wa = min(da, 366 - da)
            let wb = min(db, 366 - db)
            return wa < wb
        }
    }

    // MARK: - Map Place Index

    func allMapPlaces() -> [MapPlaceGroup] {
        var groups: [MapPlaceGroup] = []
        for journey in journeys {
            let jName = title(for: journey)
            for day in journey.days {
                if let spots = day.spots, !spots.isEmpty {
                    let photosByID = Dictionary(uniqueKeysWithValues: day.photos.map { ($0.id, $0) })
                    for spot in spots {
                        guard let c = spot.coordinate else { continue }
                        let spotPhotos = spot.photoIDs.compactMap { pid in
                            photosByID[pid].map {
                                PhotoContext(photo: $0, journeyID: journey.id, journeyName: jName, day: day.captureDate, place: spot.name)
                            }
                        }
                        guard !spotPhotos.isEmpty else { continue }
                        groups.append(MapPlaceGroup(
                            id: "\(journey.id)-\(day.id)-\(spot.name)",
                            name: spot.name,
                            region: journey.region,
                            latitude: c.latitude,
                            longitude: c.longitude,
                            photos: spotPhotos,
                            journeyID: journey.id,
                            dayID: day.id,
                            dayLabel: EditorialDate.monthDay(day.date)
                        ))
                    }
                } else if let c = day.coordinate {
                    let contexts = day.photos.map {
                        PhotoContext(photo: $0, journeyID: journey.id, journeyName: jName, day: day.captureDate, place: day.place)
                    }
                    groups.append(MapPlaceGroup(
                        id: "\(journey.id)-\(day.id)",
                        name: day.place.isEmpty ? day.title : day.place,
                        region: journey.region,
                        latitude: c.latitude,
                        longitude: c.longitude,
                        photos: contexts,
                        journeyID: journey.id,
                        dayID: day.id,
                        dayLabel: EditorialDate.monthDay(day.date)
                    ))
                }
            }
        }
        return groups
    }

    func mapPlaces(for journey: Journey, dayID: String? = nil) -> [MapPlaceGroup] {
        let jName = title(for: journey)
        let targetDays = journey.days.filter { dayID == nil || $0.id == dayID }
        var groups: [MapPlaceGroup] = []
        for day in targetDays {
            if let spots = day.spots, !spots.isEmpty {
                let photosByID = Dictionary(uniqueKeysWithValues: day.photos.map { ($0.id, $0) })
                for spot in spots {
                    guard let c = spot.coordinate else { continue }
                    let spotPhotos = spot.photoIDs.compactMap { pid in
                        photosByID[pid].map {
                            PhotoContext(photo: $0, journeyID: journey.id, journeyName: jName, day: day.captureDate, place: spot.name)
                        }
                    }
                    guard !spotPhotos.isEmpty else { continue }
                    groups.append(MapPlaceGroup(
                        id: "\(journey.id)-\(day.id)-\(spot.name)",
                        name: spot.name,
                        region: journey.region,
                        latitude: c.latitude,
                        longitude: c.longitude,
                        photos: spotPhotos,
                        journeyID: journey.id,
                        dayID: day.id,
                        dayLabel: EditorialDate.monthDay(day.date)
                    ))
                }
            } else if let c = day.coordinate {
                let contexts = day.photos.map {
                    PhotoContext(photo: $0, journeyID: journey.id, journeyName: jName, day: day.captureDate, place: day.place)
                }
                groups.append(MapPlaceGroup(
                    id: "\(journey.id)-\(day.id)",
                    name: day.place.isEmpty ? day.title : day.place,
                    region: journey.region,
                    latitude: c.latitude,
                    longitude: c.longitude,
                    photos: contexts,
                    journeyID: journey.id,
                    dayID: day.id,
                    dayLabel: EditorialDate.monthDay(day.date)
                ))
            } else if let area = day.area, let c = area.coordinate {
                let contexts = day.photos.map {
                    PhotoContext(photo: $0, journeyID: journey.id, journeyName: jName, day: day.captureDate, place: area.name)
                }
                groups.append(MapPlaceGroup(
                    id: "\(journey.id)-\(day.id)-area",
                    name: "\(area.name)一带",
                    region: "区域参考",
                    latitude: c.latitude,
                    longitude: c.longitude,
                    photos: contexts,
                    journeyID: journey.id,
                    dayID: day.id,
                    dayLabel: EditorialDate.monthDay(day.date)
                ))
            }
        }
        return groups
    }

    func distinctMapRegionCount() -> Int {
        let cities = Set(
            journeys
                .map(\.shortRegionTag)
                .filter { !$0.isEmpty }
        )
        return max(1, cities.count)
    }

    /// A confirmation always applies to the explicit selection in the sheet.
    /// Imports and another window can change the pending set while it is open.
    func createJourneyFromPending(title: String, photoIDs: Set<String>) async -> String? {
        guard !photoIDs.isEmpty, photoIDs.isSubset(of: Set(pending.map(\.id))) else { return nil }
        let newID = "local-manual-" + UUID().uuidString.lowercased()
        do {
            let snapshot = try await archive.assignJourney(photoIDs: photoIDs, journeyID: newID)
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                customTitles[newID] = trimmed
                defaults.set(customTitles, forKey: Keys.titles)
            }
            applySnapshot(snapshot)
            guard let trip = journey(for: newID) else { return nil }
            showToast("已归入「\(self.title(for: trip))」（\(photoIDs.count) 张）")
            return newID
        } catch {
            return nil
        }
    }

    @discardableResult
    func assignPendingPhotos(_ photoIDs: Set<String>, toJourneyID journeyID: String) async -> Bool {
        guard !photoIDs.isEmpty, localJourneys.contains(where: { $0.id == journeyID }) else { return false }
        do {
            let snapshot = try await archive.assignJourney(photoIDs: photoIDs, journeyID: journeyID)
            applySnapshot(snapshot)
            let name = journey(for: journeyID).map { title(for: $0) } ?? "旅程"
            showToast("已归入「\(name)」（\(photoIDs.count) 张）")
            return true
        } catch {
            return false
        }
    }

    // MARK: - Local Archive Loading & Importing

    func load() async throws {
        guard !hasStartedLoading else { return }
        hasStartedLoading = true
        defer { isLoading = false }
        async let places: Void = JourneyPlaces.prepare()
        let snapshot = try await archive.snapshot()
        await places
        applySnapshot(snapshot)
    }

    func importPhotos(_ inputs: [ArchiveInput]) async throws -> ArchiveReport {
        guard !isImporting, !inputs.isEmpty else { return ArchiveReport() }
        importProgress = 0
        defer { importProgress = nil }
        let (snapshot, report) = try await archive.importItems(inputs) { [weak self] completed in
            self?.importProgress = Double(completed) / Double(inputs.count)
        }
        applySnapshot(snapshot)
        if report.imported > 0 { lastPendingImport = report.pendingIDs }
        presentImportToast(report)
        return report
    }

    func setAlbumMembership(_ included: Bool, in album: JourneyAlbum, ids: Set<String>) {
        guard !ids.isEmpty else { return }
        for id in ids {
            albumChoices[id, default: JourneyAlbumChoice()].set(album, included: included)
        }
        if let data = try? JSONEncoder().encode(albumChoices) {
            defaults.set(data, forKey: "journey.albumChoices.v1")
        }
        albumRevision += 1
        showToast(included ? "已加入\(album.rawValue)专辑" : "已从\(album.rawValue)专辑移出")
    }

    func updateAlbumAssets(_ assets: [JourneyPhoto]) {
        guard !assets.isEmpty || !albumAssets.isEmpty else { return }
        albumAssets = assets
        albumRevision += 1
        validateViewer()
    }

    private func validateViewer() {
        guard let activeViewer, activeViewer.sequence.contains(where: { $0.photo.systemAssetID != nil }) else { return }
        var accessible = Set(albumAssets.map(\.id))
        for trip in systemJourneys {
            for day in trip.days { accessible.formUnion(day.photos.lazy.filter { $0.filename != nil }.map(\.id)) }
        }
        if activeViewer.sequence.contains(where: {
            $0.photo.systemAssetID != nil && !accessible.contains($0.id)
        }) { closeViewer() }
    }

    func applySystemPhotos(_ snapshot: SystemPhotoSnapshot, isConnected: Bool) {
        if !isConnected { updateAlbumAssets([]) }
        guard hasSystemPhotoAccess != isConnected || systemJourneys != snapshot.journeys
                || systemFavorites != snapshot.favorites else { return }
        if hasSystemPhotoAccess != isConnected || !isConnected { albumRevision += 1 }
        hasSystemPhotoAccess = isConnected
        systemJourneys = snapshot.journeys
        systemFavorites = snapshot.favorites
        updateFavorites()
        refreshJourneys()
        validateViewer()
        photoIndexRevision += 1
    }

    func migrateUnambiguousPhotoDayEdits() {
        var migrated = Set(defaults.stringArray(forKey: Keys.migratedPhotoDays) ?? [])
        let dates = Dictionary(grouping: systemJourneys.flatMap { journey in
            journey.days.enumerated().map { (date: $0.element.date, id: journey.id, day: $0.offset) }
        }, by: \.date)
        var changed = false
        for date in dates.keys.sorted() where !migrated.contains(date) {
            guard let matches = dates[date], matches.count == 1, let match = matches.first else { continue }
            let former = "photos-day-\(date)"
            let oldNote = customNotes["\(former):\(date)"]
            let oldTitle = customTitles[former]
            let oldCover = customCovers[former]
            guard oldNote != nil || oldTitle != nil || oldCover != nil
                    || readingMarks[former] != nil || lastOpenedJourneyID == former else { continue }
            if customTitles[match.id] == nil { customTitles[match.id] = oldTitle }
            let noteKey = "\(match.id):\(date)"
            if customNotes[noteKey] == nil { customNotes[noteKey] = oldNote }
            if customCovers[match.id] == nil, let oldCover,
               journey(for: match.id)?.photos.contains(where: { $0.id == oldCover }) == true {
                customCovers[match.id] = oldCover
            }
            if readingMarks[match.id] == nil, readingMarks[former] != nil { readingMarks[match.id] = match.day }
            if lastOpenedJourneyID == former { lastOpenedJourneyID = match.id }
            migrated.insert(date)
            changed = true
        }
        guard changed else { return }
        defaults.set(migrated.sorted(), forKey: Keys.migratedPhotoDays)
        defaults.set(customTitles, forKey: Keys.titles)
        defaults.set(customNotes, forKey: Keys.notes)
        defaults.set(customCovers, forKey: Keys.covers)
        defaults.set(readingMarks, forKey: Keys.marks)
        defaults.set(lastOpenedJourneyID, forKey: Keys.lastJourney)
        refreshSuggestedTitles()
        refreshCatalog()
    }

    private func applySnapshot(_ snapshot: ArchiveSnapshot) {
        guard snapshot.revision > appliedArchiveRevision else { return }
        appliedArchiveRevision = snapshot.revision
        archiveFolder = snapshot.folder
        imported = snapshot.photos
        albumRevision += 1
        pending = imported.compactMap { photo in
            guard photo.assignedJourneyID?.isEmpty != false else { return nil }
            return PhotoContext(photo: photo, day: photo.capturedDay)
        }
        lastPendingImport.formIntersection(pending.map(\.id))
        localJourneys = JourneyClustering.buildLocalJourneys(from: snapshot.photos)
        refreshJourneys()
        photoIndexRevision += 1
    }

    private func refreshCatalog() {
        var searchIndex = JourneySearchIndex()
        var entries: [PhotoCatalogEntry] = []
        var indexed: Set<String> = []
        for journey in journeys {
            let journeyTitle = title(for: journey)
            searchIndex.add(journey, title: journeyTitle, notes: customNotes)
            for day in journey.days {
                let keywords = [journey.name, journey.latin, journey.region, day.title, day.place,
                                note(for: journey, day: day), EditorialDate.fullChinese(day.date)]
                var spotsByPhoto: [String: JourneySpot] = [:]
                for spot in day.spots ?? [] {
                    for id in spot.photoIDs where spotsByPhoto[id] == nil {
                        spotsByPhoto[id] = spot
                    }
                }
                for photo in day.photos where indexed.insert(photo.id).inserted {
                    let spot = spotsByPhoto[photo.id]
                    let place = photo.systemAssetID != nil && !photo.hasValidCoordinate
                        ? nil : (spot.flatMap { Journey.displayPlace($0.name) } ?? day.area?.name ?? Journey.displayPlace(day.place))
                    let context = PhotoContext(
                        photo: photo, journeyID: journey.id, journeyName: journeyTitle,
                        day: day.captureDate, place: place
                    )
                    let knownLocation = photo.systemAssetID == nil && photo.filename == nil
                        && (spot?.coordinate != nil || day.area?.coordinate != nil || day.coordinate != nil)
                    entries.append(PhotoCatalogEntry(context: context, keywords: keywords, hasLocation: knownLocation))
                }
            }
        }
        for photo in imported where indexed.insert(photo.id).inserted {
            let context = PhotoContext(photo: photo, journeyID: nil, day: photo.capturedDay)
            entries.append(PhotoCatalogEntry(context: context))
        }
        catalog = PhotoCatalog(entries: entries, searchIndex: searchIndex)
    }

    private func presentImportToast(_ report: ArchiveReport) {
        var parts: [String] = []
        if report.imported > 0 {
            let clusteredCount = max(0, report.imported - report.pendingCount)
            if clusteredCount > 0 && report.clusteredJourneys > 0 {
                parts.append("已归入 \(report.clusteredJourneys) 趟旅程（\(clusteredCount) 张）")
            }
            if report.pendingCount > 0 {
                parts.append("\(report.pendingCount) 张暂存待归类")
            }
        }
        if report.duplicates > 0 {
            parts.append("\(report.duplicates) 张已在本机")
        }
        if report.restored > 0 {
            parts.append("已补回 \(report.restored) 张原件")
        }
        if !report.failed.isEmpty {
            parts.append("\(report.failed.count) 个文件无法读取")
        }
        if !parts.isEmpty {
            showToast(EditorialDate.join(parts))
        }
    }
}

// MARK: - Auto-Clustering Engine (Port of Journey V0.8 `cluster(all)`)

nonisolated enum JourneyClustering {
    private static let hour: Double = 3600

    enum Source { case files, systemPhotos }

    static func haversineKm(_ a: JourneyPhoto, _ b: JourneyPhoto) -> Double {
        guard let lat1 = a.lat, let lon1 = a.lon, let lat2 = b.lat, let lon2 = b.lon,
              a.hasValidCoordinate, b.hasValidCoordinate else {
            return .infinity
        }
        let rad = Double.pi / 180
        let u = sin((lat1 - lat2) * rad / 2)
        let v = sin((lon1 - lon2) * rad / 2)
        return 12742 * asin(min(1, sqrt(u * u + cos(lat1 * rad) * cos(lat2 * rad) * v * v)))
    }

    private static func captureSource(_ p: JourneyPhoto) -> String {
        if let key = p.sourceKey, !key.isEmpty, key != "manual", key != p.device {
            return "device/\(key)"
        }
        return "batch/\(p.batch ?? p.id)/\(p.device ?? "")"
    }

    // Unit-sphere chord lengths preserve great-circle distance ordering, including
    // across the antimeridian. Only the threshold conversion needs trigonometry.
    private struct Location {
        let index: Int
        let x, y, z: Double

        init?(_ photo: JourneyPhoto, index: Int) {
            guard photo.hasValidCoordinate, let lat = photo.lat, let lon = photo.lon else { return nil }
            self.index = index
            let latitude = lat * .pi / 180
            let longitude = lon * .pi / 180
            x = cos(latitude) * cos(longitude)
            y = cos(latitude) * sin(longitude)
            z = sin(latitude)
        }

        static func threshold(_ km: Double) -> Double {
            let chord = 2 * sin(km / 12_742)
            return chord * chord
        }

        func squaredDistance(to other: Self) -> Double {
            let dx = x - other.x, dy = y - other.y, dz = z - other.z
            return dx * dx + dy * dy + dz * dz
        }
    }

    private static let nearby = Location.threshold(1)
    private static let distinctStops = Location.threshold(2)
    private static let cityLimit = Location.threshold(32)

    // A stop is a shot with at least two neighbors in the current time window.
    // Maintain the count of separated stop pairs as shots enter and leave.
    private struct MovingStops {
        let points: [Location]
        var lower = 0
        var upper = 0
        private var neighbors: [Int]
        private var stops: Set<Int> = []
        private var pairs = 0

        init(_ points: [Location]) {
            self.points = points
            neighbors = Array(repeating: 0, count: points.count)
        }

        private mutating func changeStop(_ i: Int, entering: Bool) {
            for j in stops where points[i].squaredDistance(to: points[j]) > distinctStops {
                pairs += entering ? 1 : -1
            }
            if entering { stops.insert(i) } else { stops.remove(i) }
        }

        mutating func containsTrip(in range: Range<Int>, withinCity: Bool) -> Bool {
            while lower < upper && points[lower].index < range.lowerBound {
                let leaving = lower
                lower += 1
                if neighbors[leaving] >= 2 { changeStop(leaving, entering: false) }
                for j in lower..<upper where points[leaving].squaredDistance(to: points[j]) <= nearby {
                    neighbors[j] -= 1
                    if neighbors[j] == 1 { changeStop(j, entering: false) }
                }
            }
            while upper < points.count && points[upper].index < range.upperBound {
                for j in lower..<upper where points[upper].squaredDistance(to: points[j]) <= nearby {
                    neighbors[j] += 1
                    neighbors[upper] += 1
                    if neighbors[j] == 2 { changeStop(j, entering: true) }
                }
                if neighbors[upper] >= 2 { changeStop(upper, entering: true) }
                upper += 1
            }
            guard range.count >= 10, pairs > 0 else { return false }
            if withinCity {
                for j in lower..<upper where points[lower].squaredDistance(to: points[j]) > cityLimit {
                    return false
                }
            }
            return true
        }
    }

    static func cluster(_ input: [JourneyPhoto], source: Source = .files) -> [JourneyPhoto] {
        // Keep original offsets so the output retains its input order, even on timestamp ties.
        let indices = input.indices.filter {
            input[$0].capturedTimestamp?.isFinite == true && input[$0].isScreenshot != true
        }.sorted {
            (input[$0].capturedTimestamp!, input[$0].id) < (input[$1].capturedTimestamp!, input[$1].id)
        }
        let eligible = indices.map { input[$0] }
        let times = eligible.map { $0.capturedTimestamp! }
        var parents = Array(eligible.indices)
        var seeded = Array(repeating: false, count: eligible.count)
        var assignments = eligible.map { $0.assignedJourneyID.flatMap { $0.isEmpty ? nil : $0 } }

        func root(_ index: Int) -> Int {
            var node = index
            while parents[node] != node {
                parents[node] = parents[parents[node]]
                node = parents[node]
            }
            return node
        }

        func join<C: Collection>(_ list: C) where C.Element == Int {
            guard let first = list.first else { return }
            let r = root(first)
            var existing = assignments[r]
            // Check conflicts before mutating any memberships.
            for index in list {
                if let other = assignments[root(index)] {
                    if let existing, existing != other { return }
                    existing = other
                }
            }
            for index in list { parents[root(index)] = r }
            assignments[r] = existing
            seeded[r] = true
        }

        var knownBooks: [String: Int] = [:]
        for i in eligible.indices {
            if let id = assignments[i] {
                if let previous = knownBooks[id] {
                    parents[i] = previous
                } else {
                    knownBooks[id] = i
                    seeded[i] = true
                }
            }
        }

        // A three-hour window around a geographic center must contain eight shots.
        let geo = eligible.indices.compactMap { Location(eligible[$0], index: $0) }
        var lower = 0, upper = 0
        var near: [Int] = []
        for center in geo {
            let ct = times[center.index]
            while times[geo[lower].index] < ct - 3 * hour { lower += 1 }
            while upper < geo.count, times[geo[upper].index] <= ct + 3 * hour { upper += 1 }
            guard upper - lower >= 8 else { continue }
            near.removeAll(keepingCapacity: true)
            for j in lower..<upper where center.squaredDistance(to: geo[j]) <= nearby {
                near.append(geo[j].index)
            }
            guard near.count >= 8 else { continue }
            var right = 0, start = near.count, end = 0
            for left in near.indices {
                if times[near[left]] > ct { break }
                while right < near.count && times[near[right]] - times[near[left]] <= 3 * hour {
                    right += 1
                }
                if right - left >= 8 && times[near[right - 1]] >= ct {
                    start = min(start, left)
                    end = right
                }
            }
            if end > start { join(near[start..<end]) }
        }

        // Partition once. Each camera's right boundary only moves forward.
        let unlocated = eligible.indices.filter { !eligible[$0].hasValidCoordinate }
        let sources = Dictionary(grouping: unlocated) { captureSource(eligible[$0]) }
        for list in sources.values where list.count >= 12 {
            var end = 0
            for start in list.indices {
                while end < list.count, times[list[end]] - times[list[start]] <= 3 * hour {
                    end += 1
                }
                if end - start >= 12 && times[list[end - 1]] - times[list[start]] >= 0.5 * hour {
                    join(list[start..<end])
                }
            }
        }

        let batched = eligible.indices.filter { eligible[$0].batch != nil }
        let batches = Dictionary(grouping: batched) { eligible[$0].batch! }
        for list in batches.values where list.count >= 8 {
            var start = 0
            for end in 1...list.count {
                guard end == list.count || times[list[end]] - times[list[end - 1]] > 36 * hour else { continue }
                let chunk = list[start..<end]
                if chunk.count >= 8, Set(chunk.compactMap { eligible[$0].capturedDay }).count >= 2 {
                    join(chunk)
                }
                start = end
            }
        }

        if geo.count >= 6 {
            let movingGap = source == .systemPhotos ? 1.5 * hour : 3 * hour
            var stops = MovingStops(geo)
            var end = 0
            for start in eligible.indices {
                end = max(end, start + 1)
                while end < times.count, times[end] - times[start] <= 12 * hour,
                      times[end] - times[end - 1] <= movingGap {
                    end += 1
                }
                let window = start..<end
                if stops.containsTrip(in: window, withinCity: source == .systemPhotos) {
                    join(window)
                }
            }
        }

        var result = input
        for i in eligible.indices {
            let r = root(i)
            guard seeded[r] else { continue }
            if assignments[r] == nil {
                assignments[r] = source == .systemPhotos
                    ? "photos-trip-\(eligible[i].id.suffix(24))"
                    : "local-\(eligible[i].id.prefix(12))"
            }
            result[indices[i]].assignedJourneyID = assignments[r]
        }

        // Only seeded photos can fill gaps. An inferred match never seeds another match.
        let locatedAssigned = geo.filter { result[indices[$0.index]].assignedJourneyID != nil }
        func groupID(_ point: Location) -> String? { result[indices[point.index]].assignedJourneyID }
        var windowStart = 0, windowEnd = 0
        var previousEnd = 0, nextStart = 0
        for i in eligible.indices where result[indices[i]].assignedJourneyID == nil {
            let pt = times[i]
            if let point = Location(eligible[i], index: i) {
                while windowStart < locatedAssigned.count, times[locatedAssigned[windowStart].index] < pt - 3 * hour {
                    windowStart += 1
                }
                while windowEnd < locatedAssigned.count, times[locatedAssigned[windowEnd].index] <= pt + 3 * hour {
                    windowEnd += 1
                }
                var match: String?
                for j in windowStart..<windowEnd where locatedAssigned[j].squaredDistance(to: point) <= nearby {
                    let candidate = groupID(locatedAssigned[j])
                    if match != nil && match != candidate {
                        match = nil
                        break
                    }
                    match = candidate
                }
                result[indices[i]].assignedJourneyID = match
            } else {
                while previousEnd < locatedAssigned.count, times[locatedAssigned[previousEnd].index] <= pt {
                    previousEnd += 1
                }
                while nextStart < locatedAssigned.count, times[locatedAssigned[nextStart].index] < pt {
                    nextStart += 1
                }
                guard previousEnd > 0, nextStart < locatedAssigned.count else { continue }
                let prev = locatedAssigned[previousEnd - 1]
                let next = locatedAssigned[nextStart]
                if groupID(prev) == groupID(next), times[next.index] - times[prev.index] <= 6 * hour {
                    result[indices[i]].assignedJourneyID = groupID(prev)
                }
            }
        }
        return result
    }

    static func buildLocalJourneys(from photos: [JourneyPhoto],
                                   mapStops: (([JourneyPhoto]) -> [JourneySpot])? = nil) -> [Journey] {
        let clustered = photos.filter { $0.assignedJourneyID != nil && !($0.assignedJourneyID?.isEmpty ?? true) }
        let grouped = Dictionary(grouping: clustered, by: { $0.assignedJourneyID! })
        return grouped.compactMap { journeyID, items -> Journey? in
            let sorted = items.sorted { ($0.capturedTimestamp ?? 0, $0.id) < ($1.capturedTimestamp ?? 0, $1.id) }
            guard let first = sorted.first else { return nil }
            let byDay = Dictionary(grouping: sorted, by: { $0.capturedDay ?? JourneyDay.undatedID })
            let days: [JourneyDay] = byDay.keys.sorted().map { dateKey in
                let dayPhotos = byDay[dateKey] ?? []
                let located = dayPhotos.filter(\.hasValidCoordinate)
                let stops = mapStops?(located) ?? []
                let avgCoord: [Double]? = located.isEmpty ? nil : [
                    located.compactMap(\.lat).reduce(0, +) / Double(located.count),
                    located.compactMap(\.lon).reduce(0, +) / Double(located.count),
                ]
                let clocks = dayPhotos.compactMap(\.capturedClock)
                let times: [String]? = clocks.isEmpty ? nil : (clocks.count == 1 ? [clocks[0]] : [clocks.first!, clocks.last!])
                return JourneyDay(
                    date: dateKey,
                    title: EditorialDate.monthDay(dateKey),
                    place: JourneyPlaces.representative(in: located) ?? "",
                    note: "",
                    coords: avgCoord,
                    times: times,
                    spots: stops.isEmpty ? nil : stops,
                    area: nil,
                    photos: dayPhotos
                )
            }
            guard let startDay = days.first?.date else { return nil }
            let experience: JourneyExperience? = mapStops == nil ? nil : .kind(of: sorted)
            let cover = experience.flatMap { JourneyExperience.cover(in: sorted, kind: $0)?.id } ?? first.id
            let defaultName = JourneyNaming.title(days: days, kind: experience, cover: cover)
            return Journey(
                id: journeyID,
                name: defaultName,
                latin: "Local Archive",
                region: "本地归档",
                start: startDay,
                cover: cover,
                coords: days.first?.coords,
                days: days,
                isLocalCluster: true,
                experience: experience
            )
        }
    }
}

// MARK: - Local Photo Archive Actor

nonisolated enum ArchiveInput: Sendable {
    case file(URL)
    case picked(name: String, read: @Sendable () async throws -> Data?)

    var name: String {
        switch self {
        case .file(let url): url.lastPathComponent
        case .picked(let name, _): name
        }
    }
}

nonisolated struct ArchiveReport: Sendable {
    var imported = 0
    var duplicates = 0
    var restored = 0
    var clusteredJourneys = 0
    var pendingIDs = Set<String>()
    var pendingCount: Int { pendingIDs.count }
    var failed: [String] = []
}

nonisolated struct ArchiveSnapshot: Sendable {
    let folder: URL
    let photos: [JourneyPhoto]
    let revision: Int
}

actor LocalPhotoArchive {
    private let root: URL?
    private var loaded: ArchiveSnapshot?

    init(root: URL? = nil) {
        self.root = root
    }

    nonisolated static func defaultFolder() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true)
            .appending(path: "Journey/PhotoArchive", directoryHint: .isDirectory)
    }

    func snapshot() throws -> ArchiveSnapshot {
        if let loaded { return loaded }

        let manager = FileManager.default
        let folder = try root ?? Self.defaultFolder()
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let index = folder.appending(path: "index.json")
        let photos: [JourneyPhoto]
        do {
            photos = try JSONDecoder().decode([JourneyPhoto].self, from: Data(contentsOf: index))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            photos = []
        }
        let clustered = JourneyClustering.cluster(photos)
        let snapshot = ArchiveSnapshot(folder: folder, photos: clustered, revision: 0)
        loaded = snapshot
        return snapshot
    }

    func assignJourney(photoIDs: Set<String>, journeyID: String) throws -> ArchiveSnapshot {
        let original = try snapshot()
        let available = original.photos.lazy.filter { $0.assignedJourneyID?.isEmpty != false }.map(\.id)
        guard !journeyID.isEmpty, !photoIDs.isEmpty, photoIDs.isSubset(of: Set(available)) else {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSLocalizedDescriptionKey: "所选照片已发生变化，请重新选择。"])
        }
        let updatedPhotos = original.photos.map { photo -> JourneyPhoto in
            guard photoIDs.contains(photo.id) else { return photo }
            var copy = photo
            copy.assignedJourneyID = journeyID
            return copy
        }
        let updated = ArchiveSnapshot(folder: original.folder, photos: updatedPhotos, revision: original.revision + 1)
        try JSONEncoder().encode(updated.photos).write(
            to: original.folder.appending(path: "index.json"), options: .atomic
        )
        loaded = updated
        return updated
    }

    func importItems(
        _ inputs: [ArchiveInput],
        progress: @MainActor @Sendable (Int) -> Void
    ) async throws -> (ArchiveSnapshot, ArchiveReport) {
        let folder = try snapshot().folder
        let manager = FileManager.default
        let staging = folder.appending(path: ".import-" + UUID().uuidString)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: staging) }

        let batchID = "batch-" + UUID().uuidString
        var report = ArchiveReport()
        var prepared: [JourneyPhoto] = []
        for (index, input) in inputs.enumerated() {
            try Task.checkCancellation()
            do {
                // Keep at most one picker payload alive. Stage the entire selection
                // under one batch ID so overnight trips still cluster together.
                let photo: JourneyPhoto
                switch input {
                case .file(let url):
                    photo = try prepareFile(url, in: staging, batch: batchID)
                case .picked(let name, let read):
                    guard let bytes = try await read() else { throw CocoaError(.fileReadUnknown) }
                    let temporary = staging.appending(path: UUID().uuidString)
                    try bytes.write(to: temporary)
                    photo = try inspectAndStage(
                        temporary, suggestedName: name, sourceExtension: (name as NSString).pathExtension,
                        in: staging, batch: batchID
                    )
                }
                prepared.append(photo)
            } catch {
                report.failed.append(input.name)
            }
            await progress(index + 1)
        }

        // Reading iCloud assets can suspend for a long time. Merge into the latest
        // archive, including manual assignments made while waiting for the picker.
        try Task.checkCancellation()
        let original = try snapshot()
        let archived = Dictionary(original.photos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var known = Set(archived.keys)
        var created: [URL] = []
        var newPhotos: [JourneyPhoto] = []
        for photo in prepared {
            do {
                guard let filename = photo.filename else { throw CocoaError(.fileReadCorruptFile) }
                let staged = staging.appending(path: filename)
                if known.contains(photo.id) {
                    try handleDuplicate(archived[photo.id], staged: staged, folder: folder, report: &report)
                    continue
                }
                let destination = folder.appending(path: filename)
                if manager.fileExists(atPath: destination.path) {
                    _ = try manager.replaceItemAt(destination, withItemAt: staged)
                } else {
                    try manager.moveItem(at: staged, to: destination)
                }
                created.append(destination)
                known.insert(photo.id)
                newPhotos.append(photo)
                report.imported += 1
            } catch {
                report.failed.append(photo.name)
            }
        }
        return try commitBatch(original: original, newPhotos: newPhotos, created: created, batchID: batchID, report: report)
    }

    private func handleDuplicate(_ record: JourneyPhoto?, staged: URL, folder: URL,
                                 report: inout ArchiveReport) throws {
        if let name = record?.filename {
            let destination = folder.appending(path: name)
            if !FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.moveItem(at: staged, to: destination)
                report.restored += 1
                return
            }
        }
        report.duplicates += 1
    }

    private func commitBatch(
        original: ArchiveSnapshot,
        newPhotos: [JourneyPhoto],
        created: [URL],
        batchID: String,
        report initialReport: ArchiveReport
    ) throws -> (ArchiveSnapshot, ArchiveReport) {
        var report = initialReport
        guard !newPhotos.isEmpty else { return (original, report) }

        let manager = FileManager.default
        let clustered = JourneyClustering.cluster(newPhotos + original.photos)
        let fresh = clustered.filter { $0.batch == batchID }
        report.clusteredJourneys = Set(fresh.compactMap(\.assignedJourneyID)).count
        report.pendingIDs = Set(fresh.filter { $0.assignedJourneyID == nil }.map(\.id))

        let updated = ArchiveSnapshot(folder: original.folder, photos: clustered, revision: original.revision + 1)
        do {
            try JSONEncoder().encode(updated.photos).write(
                to: original.folder.appending(path: "index.json"), options: .atomic
            )
        } catch {
            for url in created { try? manager.removeItem(at: url) }
            throw error
        }
        loaded = updated
        return (updated, report)
    }

    private func prepareFile(_ url: URL, in staging: URL, batch: String) throws -> JourneyPhoto {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let manager = FileManager.default
        let temporary = staging.appending(path: UUID().uuidString)
        guard manager.createFile(atPath: temporary.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }

        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: temporary)
        defer { try? output.close() }
        while let chunk = try input.read(upToCount: 1_048_576), !chunk.isEmpty {
            try output.write(contentsOf: chunk)
        }
        try output.synchronize()

        return try inspectAndStage(
            temporary,
            suggestedName: url.deletingPathExtension().lastPathComponent,
            sourceExtension: url.pathExtension,
            in: staging,
            batch: batch
        )
    }

    private func inspectAndStage(
        _ temporary: URL, suggestedName: String, sourceExtension: String, in staging: URL, batch: String
    ) throws -> JourneyPhoto {
        let manager = FileManager.default
        defer { try? manager.removeItem(at: temporary) }

        var hash = SHA256()
        let reader = try FileHandle(forReadingFrom: temporary)
        defer { try? reader.close() }
        while let chunk = try reader.read(upToCount: 1_048_576), !chunk.isEmpty {
            hash.update(data: chunk)
        }

        // Nikon RAW can look like a TIFF thumbnail when ImageIO opens a file without its suffix.
        var sourceOptions: [CFString: Any] = [:]
        if let type = UTType(filenameExtension: sourceExtension), type.conforms(to: .rawImage) {
            sourceOptions[kCGImageSourceTypeIdentifierHint] = type.identifier
        }
        guard let source = CGImageSourceCreateWithURL(temporary as CFURL, sourceOptions as CFDictionary),
              let identifier = CGImageSourceGetType(source) as String?,
              let type = UTType(identifier),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let pixelWidth = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let pixelHeight = properties[kCGImagePropertyPixelHeight as String] as? Int
        else { throw CocoaError(.fileReadCorruptFile) }

        let id = hash.finalize().map { String(format: "%02x", $0) }.joined()
        let ext = type.preferredFilenameExtension ?? "image"
        let filename = id + "." + ext
        let stagedFile = staging.appending(path: filename)
        if !manager.fileExists(atPath: stagedFile.path) {
            try manager.moveItem(at: temporary, to: stagedFile)
        }

        // Parse EXIF date, offset, GPS, device & serial number
        let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any]
        let tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
        let gps = properties[kCGImagePropertyGPSDictionary as String] as? [String: Any]

        let rawDate = (exif?[kCGImagePropertyExifDateTimeOriginal as String] as? String)
            ?? (exif?[kCGImagePropertyExifDateTimeDigitized as String] as? String)
        let rawOffset = exif?[kCGImagePropertyExifOffsetTimeOriginal as String] as? String
        let parsedDate = parseExifTimestamp(rawDate, offset: rawOffset)

        let lat: Double?
        let lon: Double?
        if let rawLat = gps?[kCGImagePropertyGPSLatitude as String] as? Double,
           let rawLon = gps?[kCGImagePropertyGPSLongitude as String] as? Double {
            let latRef = (gps?[kCGImagePropertyGPSLatitudeRef as String] as? String)?.uppercased() ?? "N"
            let lonRef = (gps?[kCGImagePropertyGPSLongitudeRef as String] as? String)?.uppercased() ?? "E"
            lat = latRef == "S" ? -abs(rawLat) : abs(rawLat)
            lon = lonRef == "W" ? -abs(rawLon) : abs(rawLon)
        } else {
            lat = nil
            lon = nil
        }

        let make = (tiff?[kCGImagePropertyTIFFMake as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let model = (tiff?[kCGImagePropertyTIFFModel as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let serial = (exif?[kCGImagePropertyExifBodySerialNumber as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let sourceKey = serial.isEmpty ? "manual" : "\(make)|\(model)|\(serial)"

        let lowerName = suggestedName.lowercased()
        let isScreenshot = lowerName.hasPrefix("screenshot")
            || lowerName.hasPrefix("screen shot")
            || suggestedName.hasPrefix("屏幕截图")
            || suggestedName.hasPrefix("截屏")

        let colors = PhotoProcessor.extractDominantColors(from: stagedFile)

        // Respect EXIF orientation for stored dimensions
        let orientation = properties[kCGImagePropertyOrientation as String] as? Int ?? 1
        let swapped = orientation >= 5 && orientation <= 8
        let finalW = swapped ? pixelHeight : pixelWidth
        let finalH = swapped ? pixelWidth : pixelHeight

        return JourneyPhoto(
            id: id,
            name: suggestedName,
            filename: filename,
            capturedDay: parsedDate.day,
            width: finalW,
            height: finalH,
            colors: colors.isEmpty ? nil : colors,
            hasHDR: false,
            hasSpatial: JourneySpatialMetadata.isStereo(source),
            hasDepth: JourneySpatialMetadata.hasDepth(source),
            lat: lat,
            lon: lon,
            capturedTimestamp: parsedDate.timestamp,
            capturedClock: parsedDate.clock,
            device: model.isEmpty ? nil : model,
            sourceKey: sourceKey,
            batch: batch,
            format: ext.uppercased(),
            assignedJourneyID: nil,
            isScreenshot: isScreenshot
        )
    }

    private func parseExifTimestamp(_ raw: String?, offset: String?) -> (day: String?, timestamp: Double?, clock: String?) {
        guard let raw, raw.count >= 19 else { return (nil, nil, nil) }
        let dayPart = String(raw.prefix(10)).replacingOccurrences(of: ":", with: "-")
        guard DayFormat.date(dayPart) != nil else { return (nil, nil, nil) }
        let startIdx = raw.index(raw.startIndex, offsetBy: 11)
        let timeStr = String(raw[startIdx..<raw.index(startIdx, offsetBy: 8)])
        let clock = String(timeStr.prefix(5))
        let iso = "\(dayPart)T\(timeStr)\(offset?.isEmpty == false ? offset! : "Z")"
        let formatter = ISO8601DateFormatter()
        let date = formatter.date(from: iso) ?? DayFormat.date(dayPart)
        return (dayPart, date?.timeIntervalSince1970, clock)
    }
}

nonisolated enum DayFormat {
    private static let style = Date.ISO8601FormatStyle(timeZone: .gmt)
        .year().month().day().dateSeparator(.dash)

    static func date(_ key: String) -> Date? {
        guard let value = try? style.parse(key), style.format(value) == key else { return nil }
        return value
    }

    static func key(_ date: Date) -> String {
        style.format(date)
    }
}
