import Foundation

nonisolated enum PhotoDecision: String, Codable, CaseIterable, Identifiable, Sendable {
    case unreviewed, picked, skipped

    var id: Self { self }

    var title: String {
        switch self {
        case .unreviewed: "未挑片"
        case .picked: "入选"
        case .skipped: "略过"
        }
    }

    var symbol: String {
        switch self {
        case .unreviewed: "flag"
        case .picked: "checkmark.circle.fill"
        case .skipped: "xmark.circle.fill"
        }
    }
}

nonisolated struct PhotoReview: Codable, Equatable, Sendable {
    var decision: PhotoDecision = .unreviewed
    var rating = 0

    var isEmpty: Bool { decision == .unreviewed && rating == 0 }
}

nonisolated struct PhotoCatalogEntry: Identifiable, Sendable {
    let context: PhotoContext
    let day: String?
    let format: String
    let source: PhotoCatalogFilter.Source
    let hasLocation: Bool
    let searchText: String

    var id: String { context.id }

    init(context: PhotoContext, keywords: [String] = [], hasLocation: Bool = false) {
        self.context = context
        let photo = context.photo
        let captureDay = photo.capturedDay ?? context.day
        day = captureDay.flatMap { DayFormat.date($0) == nil ? nil : $0 }
        source = photo.systemAssetID != nil ? .system : (photo.filename != nil ? .archive : .examples)
        format = photo.format?.uppercased() ?? (source == .examples ? "WEBP" : "")
        self.hasLocation = hasLocation || photo.hasValidCoordinate
        searchText = PhotoCatalog.fold(
            ([photo.name, photo.device, format, context.journeyName, context.place, day, photo.capturedClock]
                .compactMap { $0 } + keywords).joined(separator: "\n")
        )
    }
}

nonisolated struct PhotoCatalogFilter: Hashable, Sendable {
    enum Scope: String, CaseIterable, Identifiable, Sendable {
        case all = "全部"
        case favorites = "收藏"
        case unreviewed = "未挑片"
        case picked = "入选"
        case skipped = "略过"

        var id: Self { self }
    }

    enum Source: String, CaseIterable, Identifiable, Sendable {
        case all = "所有来源"
        case system = "系统照片"
        case archive = "本机导入"
        case examples = "内置示例"

        var id: Self { self }
    }

    var query = ""
    var scope: Scope = .all
    var source: Source = .all
    var year: String?
    var format: String?
    var minimumRating = 0
    var hasLocationOnly = false

    var facetCount: Int {
        [source != .all, year != nil, format != nil, minimumRating > 0, hasLocationOnly]
            .filter { $0 }.count
    }
}

nonisolated struct PhotoCatalogDay: Identifiable, Sendable {
    let day: String?
    let entries: [PhotoCatalogEntry]
    let offset: Int
    let commonJourneyTitle: String?
    var id: String { day ?? "" }
}

nonisolated struct PhotoCatalog: Sendable {
    let id = UUID()
    let searchIndex: JourneySearchIndex
    let entries: [PhotoCatalogEntry]
    let years: [String]
    let formats: [String]
    private let offsetsByID: [String: Int]

    init(entries: [PhotoCatalogEntry] = [], searchIndex: JourneySearchIndex = .init()) {
        self.searchIndex = searchIndex
        self.entries = entries.sorted { lhs, rhs in
            if lhs.day != rhs.day { return (lhs.day ?? "") > (rhs.day ?? "") }
            let lhsTime = lhs.context.photo.capturedTimestamp ?? 0
            let rhsTime = rhs.context.photo.capturedTimestamp ?? 0
            if lhsTime != rhsTime { return lhsTime > rhsTime }
            return lhs.id < rhs.id
        }
        years = Set(entries.compactMap { $0.day.map { String($0.prefix(4)) } }).sorted(by: >)
        formats = Set(entries.map(\.format).filter { !$0.isEmpty }).sorted()
        offsetsByID = Dictionary(self.entries.enumerated().map { ($0.element.id, $0.offset) },
                                 uniquingKeysWith: { first, _ in first })
    }

    func context(for id: String) -> PhotoContext? {
        offsetsByID[id].map { entries[$0].context }
    }

    func matching(
        _ filter: PhotoCatalogFilter,
        reviews: [String: PhotoReview],
        favorites: Set<String>,
        limit: Int? = nil
    ) -> [PhotoCatalogEntry] {
        let words = Self.terms(filter.query)
        if filter == PhotoCatalogFilter(), limit == nil { return entries }
        let yearPrefix = filter.year.map { $0 + "-" }
        let needsReview = filter.minimumRating > 0 || (filter.scope != .all && filter.scope != .favorites)
        var matches: [PhotoCatalogEntry] = []
        let maximum = max(0, limit ?? entries.count)
        guard maximum > 0 else { return [] }
        for (index, entry) in entries.enumerated() {
            if index.isMultiple(of: 128), Task.isCancelled { return [] }
            if let yearPrefix, entry.day?.hasPrefix(yearPrefix) != true { continue }
            if let format = filter.format, entry.format != format { continue }
            if filter.hasLocationOnly && !entry.hasLocation { continue }
            if filter.source != .all && filter.source != entry.source { continue }
            if filter.scope == .favorites && !favorites.contains(entry.id) { continue }
            if needsReview {
                let review = reviews[entry.id] ?? PhotoReview()
                if review.rating < filter.minimumRating { continue }
                switch filter.scope {
                case .all, .favorites: break
                case .unreviewed: if review.decision != .unreviewed { continue }
                case .picked: if review.decision != .picked { continue }
                case .skipped: if review.decision != .skipped { continue }
                }
            }
            guard words.allSatisfy({ entry.searchText.contains($0) }) else { continue }
            matches.append(entry)
            if matches.count == maximum { break }
        }
        return matches
    }

    struct Grid: Sendable {
        let groups: [PhotoCatalogDay]
        let sequence: [PhotoContext]
        let ids: Set<String>
    }

    @concurrent func grid(
        for filter: PhotoCatalogFilter, oldestFirst: Bool, reviews: [String: PhotoReview], favorites: Set<String>
    ) async -> Grid? {
        let rows = matching(filter, reviews: reviews, favorites: favorites)
        guard !Task.isCancelled else { return nil }
        // The catalog is already date-sorted. Preserve that order within every
        // section and derive viewer offsets in the same pass. Undated photos go last.
        var dates: [Range<Int>] = []
        var start = 0
        while start < rows.count {
            if Task.isCancelled { return nil }
            var end = start + 1
            while end < rows.count && rows[end].day == rows[start].day { end += 1 }
            dates.append(start..<end)
            start = end
        }
        if oldestFirst {
            let undated = rows.last?.day == nil ? dates.popLast() : nil
            dates.reverse()
            if let undated { dates.append(undated) }
        }
        var sequence: [PhotoContext] = []
        sequence.reserveCapacity(rows.count)
        var groups: [PhotoCatalogDay] = []
        for range in dates {
            guard !Task.isCancelled else { return nil }
            let day = rows[range.lowerBound].day
            let items = oldestFirst && day != nil ? Array(rows[range].reversed()) : Array(rows[range])
            let title = items.first?.context.journeyName
            let shared = items.allSatisfy { $0.context.journeyName == title }
            groups.append(PhotoCatalogDay(day: day, entries: items, offset: sequence.count,
                                          commonJourneyTitle: shared ? title : nil))
            sequence.append(contentsOf: items.lazy.map(\.context))
        }
        return Grid(groups: groups, sequence: sequence, ids: Set(sequence.lazy.map(\.id)))
    }

    static func terms(_ query: String) -> [String] {
        fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
            .precomposedStringWithCanonicalMapping
    }
}

nonisolated struct JourneySearchIndex: Sendable {
    struct Day: Identifiable, Sendable {
        let journey: Journey
        let day: JourneyDay
        let text: String
        var id: String { "\(journey.id):\(day.id)" }
    }

    struct Results: Sendable {
        let journeys: [Journey]
        let days: [Day]
        let photos: [PhotoContext]
        var isEmpty: Bool { journeys.isEmpty && days.isEmpty && photos.isEmpty }
    }

    private struct Book: Sendable {
        let journey: Journey
        let title: String
        let text: String
        let days: [Day]
    }

    private var books: [Book] = []
    private(set) var suggestions: [String] = []

    mutating func add(_ journey: Journey, title: String, notes: [String: String]) {
        let text = PhotoCatalog.fold([title, journey.name, journey.latin, journey.region,
                                      journey.dateCaption, journey.firstDay].joined(separator: "\n"))
        let days = journey.days.map { day in
            let note = notes["\(journey.id):\(day.date)"] ?? day.note
            let terms = [day.title, day.place, day.captureDate ?? "", EditorialDate.fullChinese(day.date),
                         note, day.area?.name ?? ""] + (day.spots ?? []).map(\.name)
            return Day(journey: journey, day: day, text: PhotoCatalog.fold(terms.joined(separator: "\n")))
        }
        books.append(Book(journey: journey, title: PhotoCatalog.fold(title), text: text, days: days))
        if suggestions.count < 6 {
            let place = journey.days.lazy.compactMap { Journey.displayPlace($0.place) }
                .first { !$0.hasPrefix("多个拍摄地点") }
            let suggestion = place ?? title
            if !suggestion.isEmpty && !suggestions.contains(suggestion) { suggestions.append(suggestion) }
        }
    }

    @concurrent func search(_ query: String, in catalog: PhotoCatalog) async -> Results? {
        let words = PhotoCatalog.terms(query)
        if words.isEmpty { return Results(journeys: books.map(\.journey), days: [], photos: []) }
        var titles: [Journey] = []
        var others: [Journey] = []
        var dates: [Day] = []
        for book in books {
            guard !Task.isCancelled else { return nil }
            let remaining = words.filter { !book.text.contains($0) }
            var matched = remaining.isEmpty
            for day in book.days {
                if matched && dates.count >= 12 { break }
                guard remaining.allSatisfy({ day.text.contains($0) }) else { continue }
                matched = true
                if dates.count < 12, words.contains(where: { day.text.contains($0) }) { dates.append(day) }
            }
            guard matched else { continue }
            if words.allSatisfy({ book.title.contains($0) }) { titles.append(book.journey) }
            else { others.append(book.journey) }
        }
        let photos = catalog.matching(.init(query: query), reviews: [:], favorites: [], limit: 16)
        guard !Task.isCancelled else { return nil }
        return Results(journeys: titles + others, days: dates, photos: photos.map(\.context))
    }
}
