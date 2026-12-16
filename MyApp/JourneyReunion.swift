import SwiftUI

/// A return to the same vicinity, never a claim that two pictures have the same framing.
nonisolated struct JourneyReunion: Hashable, Sendable {
    struct Visit: Hashable, Sendable {
        let tripID: String
        let dayID: String
        let photoID: String
    }

    let earlier: Visit
    let later: Visit
    let days: Int

    private struct Point {
        let visit: Visit
        let photo: JourneyPhoto
        let date: Date
        let score: Int
    }

    private static let radius = 0.15 // kilometres
    private static let offsets = (-1...1).flatMap { x in
        (-1...1).flatMap { y in (-1...1).map { z in SIMD3(x, y, z) } }
    }

    /// Cartesian bins retain neighbours across 180° longitude. Keep one representative
    /// per visit per bin and skip bins with many repeated visits (e.g. a daily commute).
    @concurrent static func find(in trips: [Journey], favorites: Set<String> = [],
                                 reviews: [String: PhotoReview] = [:]) async -> Self? {
        guard trips.count > 1 else { return nil }
        var bins: [SIMD3<Int>: [Point]] = [:]
        for trip in trips {
            for day in trip.days {
                guard let date = DayFormat.date(day.date) else { continue }
                for photo in day.photos {
                    guard !Task.isCancelled else { return nil }
                    guard photo.isScreenshot != true, photo.hasValidCoordinate,
                          let lat = photo.lat, let lon = photo.lon, lat != 0 || lon != 0,
                          reviews[photo.id]?.decision != .skipped else { continue }
                    let a = lat * .pi / 180, b = lon * .pi / 180
                    let u = 6_371.0 / radius
                    let key = SIMD3(Int(floor(u * cos(a) * cos(b))), Int(floor(u * cos(a) * sin(b))),
                                    Int(floor(u * sin(a))))
                    guard (bins[key]?.count ?? 0) <= 6 else { continue }
                    let score = (favorites.contains(photo.id) ? 8 : 0) + (trip.cover == photo.id ? 3 : 0)
                        + (reviews[photo.id]?.rating ?? 0)
                    let point = Point(visit: Visit(tripID: trip.id, dayID: day.date, photoID: photo.id),
                                      photo: photo, date: date, score: score)
                    if let index = bins[key]?.firstIndex(where: { $0.visit.tripID == trip.id }),
                       let previous = bins[key]?[index] {
                        if score > previous.score || (score == previous.score && photo.id < previous.photo.id) {
                            bins[key]?[index] = point
                        }
                    } else {
                        bins[key, default: []].append(point)
                    }
                }
            }
        }

        var best: (pair: Self, score: Int)?
        for (key, points) in bins where points.count <= 6 {
            guard !Task.isCancelled else { return nil }
            for offset in offsets {
                guard let others = bins[key &+ offset], others.count <= 6 else { continue }
                for a in points {
                    for b in others where a.date < b.date && a.visit.tripID != b.visit.tripID {
                        let gap = Int(b.date.timeIntervalSince(a.date) / 86_400)
                        guard gap >= 30, a.photo.id != b.photo.id else { continue }
                        let distance = JourneyClustering.haversineKm(a.photo, b.photo)
                        guard distance <= radius else { continue }
                        let score = a.score + b.score + min(12, gap / 30) + Int((radius - distance) * 100)
                        let pair = Self(earlier: a.visit, later: b.visit, days: gap)
                        if let current = best {
                            let lhs = (score, b.visit.dayID, a.photo.id, b.photo.id)
                            let rhs = (current.score, current.pair.later.dayID, current.pair.earlier.photoID,
                                       current.pair.later.photoID)
                            if lhs <= rhs { continue }
                        }
                        best = (pair, score)
                    }
                }
            }
        }
        return best?.pair
    }
}

extension JourneyLibrary {
    func reunionPhoto(_ visit: JourneyReunion.Visit) -> JourneyPhoto? {
        guard review(for: visit.photoID).decision != .skipped else { return nil }
        return journey(for: visit.tripID)?.days.first(where: { $0.id == visit.dayID })?
            .photos.first { $0.id == visit.photoID }
    }
}

struct JourneyReunionCard: View {
    @Environment(JourneyLibrary.self) private var library
    let pair: JourneyReunion
    let open: () -> Void

    var body: some View {
        if let old = library.reunionPhoto(pair.earlier), let new = library.reunionPhoto(pair.later) {
            Button(action: open) {
                HStack(spacing: 2) {
                    ForEach([old, new]) { photo in
                        JourneyImage(source: photo.imageSource(archiveFolder: library.archiveFolder), limit: 560,
                                     recipe: library.recipe(for: photo.id))
                    }
                }
                .frame(height: 162)
                .overlay(LinearGradient(colors: [.clear, .black.opacity(0.13), .black.opacity(0.86)],
                                        startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .bottomLeading) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("重逢").font(Darkroom.sectionTitleFont())
                            Text("相隔 \(pair.days) 天").font(.callout.monospacedDigit())
                        }
                        Spacer()
                        Image(systemName: "chevron.forward")
                    }
                    .foregroundStyle(.white)
                    .padding(16)
                }
                .clipShape(.rect(cornerRadius: Darkroom.Radius.large, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(DarkroomPressStyle())
            .accessibilityLabel("重逢，相隔 \(pair.days) 天的两趟旅程")
            .accessibilityHint("对照在附近拍下的两张照片")
            .accessibilityIdentifier("home-reunion")
            .help("看看两次来到这一带，分别拍下了什么")
        }
    }
}

struct JourneyReunionView: View {
    @Environment(JourneyLibrary.self) private var library
    let pair: JourneyReunion
    let open: (String, String?) -> Void
    @State private var overlap = false
    @State private var split = 0.5

    var body: some View {
        if let old = library.reunionPhoto(pair.earlier), let new = library.reunionPhoto(pair.later) {
            JourneyReunionLayout(pair: pair, overlap: $overlap, split: $split, open: open,
                                  title: { library.journey(for: $0.tripID).map(library.title) ?? "" },
                                  before: picture(old), after: picture(new))
        } else {
            ContentUnavailableView("这组照片已不在图库中", systemImage: "photo.on.rectangle")
        }
    }

    private func picture(_ photo: JourneyPhoto) -> some View {
        JourneyImage(source: photo.imageSource(archiveFolder: library.archiveFolder), limit: 1920,
                     recipe: library.recipe(for: photo.id), fadeOnLoad: true)
    }
}

struct JourneyReunionLayout<Picture: View>: View {
    let pair: JourneyReunion
    @Binding var overlap: Bool
    @Binding var split: Double
    let open: (String, String?) -> Void
    let title: (JourneyReunion.Visit) -> String
    let before: Picture
    let after: Picture
    @FocusState private var adjusting: Bool

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("相隔 \(pair.days) 天")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                JourneyFilterPill(title: "并排", isSelected: !overlap) { overlap = false }
                    .help("同时看两张照片")
                JourneyFilterPill(title: "叠看", isSelected: overlap) { overlap = true }
                    .help("拖动分界线对照两次到访")
            }
            ZStack {
                if overlap {
                    comparison
                } else {
                    HStack(spacing: 3) { before; after }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("左边是\(title(pair.earlier))，右边是\(title(pair.later))")
                }
            }
            .clipShape(.rect(cornerRadius: Darkroom.Radius.large, style: .continuous))

            HStack(spacing: 18) {
                visitButton(pair.earlier)
                visitButton(pair.later)
            }
        }
        .padding(24)
        .background(Darkroom.void)
        .foregroundStyle(Darkroom.ink)
    }

    private var comparison: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let x = width * split
            ZStack(alignment: .leading) {
                after
                before.mask(alignment: .leading) { Rectangle().frame(width: x) }
                Rectangle().fill(.white).frame(width: 2).offset(x: x - 1)
                Image(systemName: "arrow.left.and.right")
                    .font(.body.bold())
                    .foregroundStyle(.black)
                    .frame(width: 36, height: 36)
                    .background(.white, in: Circle())
                    .offset(x: min(max(0, width - 36), max(0, x - 18)))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { event in
                split = min(1, max(0, event.location.x / max(1, width)))
            })
            .help("拖动分界线或用左右键对照照片")
            .focusable()
            .focused($adjusting)
            .onAppear { adjusting = true }
            .onKeyPress(.leftArrow) { split = max(0, split - 0.05); return .handled }
            .onKeyPress(.rightArrow) { split = min(1, split + 0.05); return .handled }
            .accessibilityRepresentation {
                Slider(value: $split, in: 0...1, step: 0.05) { Text("较早照片的显示比例") }
                    .accessibilityValue(Text(split, format: .percent))
            }
        }
    }

    private func visitButton(_ visit: JourneyReunion.Visit) -> some View {
        Button { open(visit.tripID, visit.dayID) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(EditorialDate.fullChinese(visit.dayID))
                    .font(.callout.monospacedDigit()).foregroundStyle(Darkroom.inkSecondary)
                HStack(spacing: 6) {
                    Text(title(visit)).font(Darkroom.cardTitleFont()).lineLimit(2)
                    Image(systemName: "chevron.forward").font(.caption.bold()).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(DarkroomPressStyle())
        .accessibilityHint("打开这一天的旅程")
        .help("回到这一天")
    }
}
