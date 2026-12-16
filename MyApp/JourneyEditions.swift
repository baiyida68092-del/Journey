#if os(macOS)
import SwiftUI
import AppKit

enum JourneyAppearance: String, CaseIterable {
    case system = "跟随系统", light = "浅色", dark = "深色"
    static let key = "journey.library.appearance"
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Layout in points. Category illustrations and the library have independent breakpoints.
struct EditionLayout {
    let width: CGFloat
    let columns: Int
    let gap: CGFloat
    let stacked: Bool
    let topicColumns: Int
    let topicSide: CGFloat
    let brandWidth: CGFloat
    var bookWidth: CGFloat { (width - gap * CGFloat(columns - 1)) / CGFloat(columns) }
    var plateHeight: CGFloat { bookWidth * 0.75 }

    init(window: CGFloat, posters: Bool = true) {
        let inset = window < 640 ? 18 : min(90, window * 0.058)
        let span = max(1, min(Darkroom.LibraryPage.maximumWidth, window - 2 * inset))
        width = span
        gap = span < 570 ? 10 : (span < 900 ? 16 : 24)
        if posters {
            columns = span >= 1250 ? 4 : span >= 804 ? 3 : span >= 478 ? 2 : 1
        } else {
            columns = span >= 1280 ? 5 : span >= 908 ? 4 : span >= 632 ? 3 : span >= 302 ? 2 : 1
        }
        stacked = span < 680
        topicColumns = 3
        brandWidth = stacked ? 0 : span - 3 * min(148, span * 0.15) - 2 * gap
        topicSide = (span - brandWidth - CGFloat(topicColumns - 1) * gap) / CGFloat(topicColumns)
    }
}

enum EditionInk {
    private static func adaptive(_ light: Color, _ dark: Color) -> Color {
        let day = NSColor(light), night = NSColor(dark)
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? night : day
        })
    }
    static let paper = adaptive(Radix.SandLight.s1, Radix.Sand.s1)
    static let mount = adaptive(Color(white: 0.951), Radix.Sand.s3)
    static let text = adaptive(Color(white: 0.078), Radix.Sand.s12)
    static let soft = adaptive(Radix.SandLight.s11, Radix.Sand.s11)
    static let line = adaptive(Radix.SandLight.s6, Radix.Sand.s6)
    static let vermilion = Color(red: 0.87, green: 0.23, blue: 0.095)
}

/// One small, stable edit for each visible book. Use the archive's existing evidence.
/// Never decode originals, query a network or run a vision model to rank these pictures.
nonisolated struct JourneyEdition: Sendable {
    struct Frame: Sendable, Identifiable {
        let photo: JourneyPhoto
        let day: Int
        let ordinal: Int
        var id: String { photo.id }
    }
    let frames: [Frame]  // cover first, then the two companion prints in reading order
    let count: Int

    @concurrent static func prepare(_ trip: Journey, override: String?, favorites: Set<String>,
                                    reviews: [String: PhotoReview]) async -> Self? {
        guard !Task.isCancelled else { return nil }
        let total = trip.photoCount
        var selected = [Frame]()
        // At most three linear passes. Memory use is independent of the number of photos.
        for slot in 0..<3 {
            var best: Frame?
            var bestScore = -Double.infinity
            var index = 0
            for (dayIndex, day) in trip.days.enumerated() {
                for photo in day.photos {
                    defer { index += 1 }
                    if index.isMultiple(of: 128), Task.isCancelled { return nil }
                    let review = reviews[photo.id]
                    guard review?.decision != .skipped else { continue }
                    let evidence = photo.visualEvidence
                    var score = Double(evidence?.quality ?? 0) * 0.34
                    if favorites.contains(photo.id) { score += 0.54 }
                    if review?.decision == .picked { score += 0.44 }
                    score += Double(review?.rating ?? 0) * 0.069
                    if slot == 0 {
                        if photo.id == trip.cover { score += 3 }
                        if photo.id == override { score += 8 }
                    } else {
                        var gap = total
                        var duplicate = false
                        var newDay = true
                        var newScene = true
                        for frame in selected {
                            if photo.id == frame.id { duplicate = true; break }
                            let prior = frame.photo.visualEvidence
                            if let a = evidence?.fingerprint, let b = prior?.fingerprint,
                               (a ^ b).nonzeroBitCount <= 3,
                               abs(Int(evidence?.brightness ?? 0) - Int(prior?.brightness ?? 0)) < 22 {
                                duplicate = true
                                break
                            }
                            if frame.day == dayIndex { newDay = false }
                            if evidence?.scene == prior?.scene { newScene = false }
                            gap = min(gap, abs(frame.ordinal - index))
                        }
                        if duplicate { continue }
                        score += 0.88 * Double(gap) / Double(max(1, total - 1))
                        if newDay { score += 0.72 }
                        if newScene && evidence?.scene != nil { score += 0.33 }
                    }
                    if score > bestScore {
                        best = Frame(photo: photo, day: dayIndex, ordinal: index)
                        bestScore = score
                    }
                }
            }
            guard let best else { break }
            selected.append(best)
        }
        if selected.count == 3 && selected[1].ordinal > selected[2].ordinal {
            selected.swapAt(1, 2)
        }
        return Self(frames: selected, count: total)
    }

    @MainActor static func caption(for trip: Journey, title: String, frame: Frame?,
                        inscription: String?, notes: [String: String]) -> String {
        if let inscription, !inscription.isEmpty { return inscription }
        let day = frame.flatMap { trip.days.indices.contains($0.day) ? trip.days[$0.day] : nil }
        if let day, let note = notes["\(trip.id):\(day.date)"]?.split(whereSeparator: \.isNewline).first {
            return String(note)
        }
        let locality = day.flatMap { Journey.displayPlace($0.place) }
            ?? Journey.displayPlace(trip.displayRegion)
        let place = locality.flatMap { title.contains($0) ? nil : $0 }
        let date = trip.dotDateCaption
        let parts = [place, date.isEmpty || date == title ? nil : date].compactMap { $0 }
        return parts.isEmpty ? JourneyDay.keepsakes : parts.joined(separator: "  ·  ")
    }
}
#endif
