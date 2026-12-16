import Foundation

nonisolated enum JourneyScene: String, Codable, Sendable {
    case art, street, landscape, detail
}

nonisolated struct JourneyVisualEvidence: Codable, Hashable, Sendable {
    let quality: Float?
    let scene: JourneyScene?
    let fingerprint: UInt64?
    let brightness: UInt8?
    var subject: JourneySubject?
}

nonisolated enum JourneyExperience: String, Codable, Sendable {
    case exhibition, walk, travel, outing

    var title: String {
        switch self {
        case .exhibition: "去看展"
        case .walk: "城市漫步"
        case .travel: "几日行程"
        case .outing: "一次出行"
        }
    }

    func openingLine(days: Int, stops: Int) -> String? {
        switch self {
        case .exhibition: "几次驻足，留在了展厅的光里。"
        case .walk: "从一个街角走到下一个，照片记下了顺序。"
        case .travel: days > 2 && stops > 1 ? "沿途换了几处风景，一天一天翻过去。" : "把这几天的光景，按走过的顺序翻看。"
        case .outing: nil
        }
    }

    private static let hour: TimeInterval = 3_600
    private static let kilometer = JourneyClustering.haversineKm

    /// A place is familiar only when it appears repeatedly over several weeks.
    static func familiarPlace(in photos: [JourneyPhoto]) -> JourneyPhoto? {
        struct Cell: Hashable {
            let x: Int
            let y: Int
            let z: Int
        }
        let located = photos.filter(\.hasValidCoordinate)
        let buckets = Dictionary(grouping: located) { photo in
            let latitude = photo.lat! * .pi / 180
            let longitude = photo.lon! * .pi / 180
            let unit = 6_371.0 / 65
            return Cell(x: Int((unit * cos(latitude) * cos(longitude)).rounded()),
                        y: Int((unit * cos(latitude) * sin(longitude)).rounded()),
                        z: Int((unit * sin(latitude)).rounded()))
        }
        let centers = buckets.values.compactMap { photos -> (JourneyPhoto, Int)? in
            guard let center = photos.min(by: { $0.id < $1.id }) else { return nil }
            return (center, Set(photos.compactMap(\.capturedDay)).count)
        }.sorted { a, b in a.1 == b.1 ? a.0.id < b.0.id : a.1 > b.1 }
        let activeDays = Set(located.compactMap(\.capturedDay)).count
        guard activeDays >= 7 else { return nil }
        var best: (photo: JourneyPhoto, days: Int)?
        for (center, _) in centers.prefix(12) {
            let dates = Set(located.lazy.filter { kilometer(center, $0) <= 48 }.compactMap(\.capturedDay))
            guard dates.count >= max(7, Int(Double(activeDays) * 0.32)),
                  let earliest = dates.min().flatMap(DayFormat.date), let latest = dates.max().flatMap(DayFormat.date),
                  latest.timeIntervalSince(earliest) >= 21 * 24 * hour else { continue }
            if best == nil || dates.count > best!.days { best = (center, dates.count) }
        }
        return best?.photo
    }

    static func groups(from input: [JourneyPhoto], around familiar: JourneyPhoto?, preliminary: Bool,
                       favorites: Set<String>) -> [[JourneyPhoto]] {
        let photos = input.filter { $0.capturedTimestamp?.isFinite == true && $0.isScreenshot != true }.sorted(by: byTime)
        let distinct = preliminary ? photos : withoutNearDuplicates(photos, favorites: favorites)
        var remaining = Set(distinct.map(\.id))
        var collected: [[JourneyPhoto]] = []

        func add(_ group: [JourneyPhoto]) {
            let ordered = group.sorted(by: byTime)
            guard let first = ordered.first else { return }
            let id = "photos-trip-\(first.id.suffix(24))"
            collected.append(ordered.map { photo in
                remaining.remove(photo.id)
                var photo = photo
                photo.assignedJourneyID = id
                return photo
            })
        }

        for trip in travelGroups(in: distinct, around: familiar) { add(trip) }
        if let familiar {
            let unused = distinct.filter { remaining.contains($0.id) }
            for trip in travelGroups(in: unused, around: familiar, nearby: true) { add(trip) }
        }
        let unmatched = distinct.filter { remaining.contains($0.id) }.map { photo -> JourneyPhoto in
            var reset = photo
            reset.assignedJourneyID = nil
            return reset
        }
        let established = JourneyClustering.cluster(unmatched, source: .systemPhotos).filter { $0.assignedJourneyID != nil }
        remaining.subtract(established.map(\.id))
        collected += Dictionary(grouping: established, by: \.assignedJourneyID).values
        for session in shortSessionCandidates(in: distinct.filter { remaining.contains($0.id) })
            where preliminary || isExhibition(session) || isShortEvent(session) {
            add(session)
        }
        return collected.sorted { a, b in
            let latestA = a.last?.capturedTimestamp ?? 0
            let latestB = b.last?.capturedTimestamp ?? 0
            if latestA != latestB { return latestA > latestB }
            return (a.first?.assignedJourneyID ?? "") < (b.first?.assignedJourneyID ?? "")
        }
    }

    static func kind(of photos: [JourneyPhoto]) -> Self {
        if Set(photos.compactMap(\.capturedDay)).count > 1 { return .travel }
        if isExhibition(photos) { return .exhibition }
        let located = photos.filter(\.hasValidCoordinate)
        if let first = located.first {
            let spread = located.map { kilometer(first, $0) }.max() ?? 0
            let nearby = located.filter { kilometer(first, $0) <= 0.9 }.count
            let farther = located.filter { kilometer(first, $0) >= 1.35 }.count
            if nearby >= 2 && farther >= 3 && spread <= 28 { return .walk }
        }
        return .outing
    }

    static func cover(in photos: [JourneyPhoto], kind: Self, favorites: Set<String> = []) -> JourneyPhoto? {
        photos.max { a, b in
            let first = coverScore(a, kind: kind, favorites: favorites)
            let second = coverScore(b, kind: kind, favorites: favorites)
            return first == second ? byTime(b, a) : first < second
        }
    }

    private static func coverScore(_ photo: JourneyPhoto, kind: Self, favorites: Set<String>) -> Double {
        let verdict = photo.visualEvidence
        let quality = Double(verdict?.quality ?? 0)
        let composition = max(0, 0.25 - abs(log(max(0.1, photo.aspectRatio) / 1.36)) * 0.18)
        let resolution = min(1, Double(max(photo.width ?? 1440, photo.height ?? 1440)) / 1800) * 0.14
        let favored = photo.isSystemFavorite == true || favorites.contains(photo.id) ? 0.22 : 0
        let scene = verdict?.scene
        let representative = (kind == .exhibition && scene == .art) || (kind == .walk && scene == .street)
            || (kind == .travel && (scene == .landscape || scene == .street))
        return quality * 0.62 + composition + resolution + favored + (representative ? 0.24 : 0)
    }

    private static func byTime(_ a: JourneyPhoto, _ b: JourneyPhoto) -> Bool {
        (a.capturedTimestamp ?? 0, a.id) < (b.capturedTimestamp ?? 0, b.id)
    }

    private static func withoutNearDuplicates(_ photos: [JourneyPhoto], favorites: Set<String>) -> [JourneyPhoto] {
        var kept: [JourneyPhoto] = []
        for photo in photos {
            guard let finger = photo.visualEvidence?.fingerprint, let brightness = photo.visualEvidence?.brightness,
                  let duplicate = kept.indices.reversed().prefix(20).first(where: { index in
                let previous = kept[index]
                guard let time = photo.capturedTimestamp, let earlier = previous.capturedTimestamp,
                      abs(time - earlier) <= 18, abs(photo.aspectRatio - previous.aspectRatio) < 0.11,
                      let priorFinger = previous.visualEvidence?.fingerprint,
                      let priorBrightness = previous.visualEvidence?.brightness,
                      (finger ^ priorFinger).nonzeroBitCount <= 3,
                      abs(Int(brightness) - Int(priorBrightness)) <= 8 else { return false }
                if photo.hasValidCoordinate && previous.hasValidCoordinate { return kilometer(photo, previous) <= 0.18 }
                return photo.sourceKey != nil && photo.sourceKey == previous.sourceKey
            }) else {
                kept.append(photo)
                continue
            }
            let preserved = kept[duplicate]
            let retainNew = photo.isSystemFavorite == true || favorites.contains(photo.id)
            let retainPrevious = preserved.isSystemFavorite == true || favorites.contains(preserved.id)
            if retainNew && retainPrevious {
                kept.append(photo)
            } else if retainNew || (!retainPrevious && coverScore(photo, kind: .outing, favorites: [])
                                    > coverScore(preserved, kind: .outing, favorites: [])) {
                kept[duplicate] = photo
            }
        }
        return kept.sorted(by: byTime)
    }

    private static func isExhibition(_ photos: [JourneyPhoto]) -> Bool {
        let art = photos.filter { $0.visualEvidence?.scene == .art }
        guard art.count >= 3, art.count * 5 >= photos.count * 2 else { return false }
        let located = photos.filter(\.hasValidCoordinate)
        return located.first.map { center in located.allSatisfy { kilometer(center, $0) <= 1.4 } } ?? true
    }

    /// The 25-minute session gate already checks place or camera continuity.
    /// Require repeated evidence beyond a single burst for a small outing.
    private static func isShortEvent(_ photos: [JourneyPhoto]) -> Bool {
        guard photos.count >= 6 else { return false }
        var votes: [JourneySubject: Int] = [:]
        var moments: [JourneySubject: Set<Double>] = [:]
        for photo in photos {
            guard let topic = photo.visualEvidence?.subject, let interval = photo.captureInterval else { continue }
            let event: JourneySubject
            switch topic {
            case .stage, .camp, .waterfall, .coast, .mountains, .lake, .snow: event = topic
            case .campfire: event = .camp
            default: continue
            }
            votes[event, default: 0] += 1
            moments[event, default: []].insert(interval)
        }
        return votes.contains { topic, count in
            count * 2 >= photos.count && (moments[topic]?.count ?? 0) >= 2
        }
    }

    private static func shortSessionCandidates(in photos: [JourneyPhoto]) -> [[JourneyPhoto]] {
        var result: [[JourneyPhoto]] = []
        for day in Dictionary(grouping: photos, by: { $0.capturedDay ?? "" }).values {
            var session: [JourneyPhoto] = []
            var center: JourneyPhoto?
            func record() {
                guard session.count >= 6, let start = session.first?.capturedTimestamp,
                      let end = session.last?.capturedTimestamp, end - start >= 25 * 60 else { return }
                let located = session.filter(\.hasValidCoordinate)
                let cameras = Set(session.compactMap(\.sourceKey))
                if let center = located.first {
                    guard located.count >= 3, located.allSatisfy({ kilometer(center, $0) <= 1.4 }) else { return }
                } else {
                    guard cameras.count == 1, session.allSatisfy({ $0.sourceKey != nil }) else { return }
                }
                result.append(session)
            }
            for photo in day {
                let newSite = photo.hasValidCoordinate && center.map { kilometer($0, photo) > 1.4 } == true
                if let start = session.first?.capturedTimestamp, let previous = session.last?.capturedTimestamp,
                   let current = photo.capturedTimestamp, newSite || current - previous > hour || current - start > 3 * hour {
                    record()
                    session.removeAll(keepingCapacity: true)
                    center = nil
                }
                if center == nil && photo.hasValidCoordinate { center = photo }
                session.append(photo)
            }
            record()
        }
        return result
    }

    private struct TravelDay {
        let date: String
        let photos: [JourneyPhoto]
        let first: JourneyPhoto
        let last: JourneyPhoto
        let locatedCount: Int

        var span: TimeInterval { (last.capturedTimestamp ?? 0) - (first.capturedTimestamp ?? 0) }
    }

    private static func travelGroups(in photos: [JourneyPhoto], around familiar: JourneyPhoto?,
                                     nearby: Bool = false) -> [[JourneyPhoto]] {
        func isAway(_ photo: JourneyPhoto, minimum: Double) -> Bool {
            guard photo.hasValidCoordinate else { return false }
            guard let familiar else { return true }
            let distance = kilometer(familiar, photo)
            return nearby ? (12..<78).contains(distance) : distance >= minimum
        }

        let atHome = familiar.map { familiar in
            photos.filter { $0.hasValidCoordinate && kilometer(familiar, $0) <= (nearby ? 10 : 50) }
                .compactMap(\.capturedTimestamp)
        } ?? []
        let days = Dictionary(grouping: photos, by: { $0.capturedDay ?? "" }).compactMap { date, photos -> TravelDay? in
            guard DayFormat.date(date) != nil else { return nil }
            let anchors = photos.filter { isAway($0, minimum: 78) }
            guard anchors.count >= 3, let first = anchors.first, let last = anchors.last,
                  let start = first.capturedTimestamp, let end = last.capturedTimestamp, end - start >= 12 * 60 else { return nil }
            let knownSources = Set(anchors.compactMap(\.sourceKey))
            var anchor = 0
            let inside = photos.filter { photo in
                guard let time = photo.capturedTimestamp, time >= start, time <= end else { return false }
                if photo.hasValidCoordinate { return isAway(photo, minimum: 60) }
                guard photo.sourceKey.map(knownSources.contains) == true else { return false }
                while anchor < anchors.count, (anchors[anchor].capturedTimestamp ?? 0) < time - hour {
                    anchor += 1
                }
                return anchor < anchors.count && (anchors[anchor].capturedTimestamp ?? 0) <= time + hour
            }
            return TravelDay(date: date, photos: inside, first: first, last: last, locatedCount: anchors.count)
        }.sorted { byTime($0.first, $1.first) }

        var groups: [[JourneyPhoto]] = []
        var run: [TravelDay] = []
        var homeIndex = 0
        func finish() {
            let members = run.flatMap(\.photos)
            if run.count >= 2, members.count >= 8 { groups.append(members) }
            run.removeAll(keepingCapacity: true)
        }
        for day in days {
            if let previous = run.last, let end = previous.last.capturedTimestamp, let start = day.first.capturedTimestamp {
                while homeIndex < atHome.count, atHome[homeIndex] <= end { homeIndex += 1 }
                let returned = homeIndex + 1 < atHome.count && atHome[homeIndex + 1] < start
                if returned || !continues(previous, day, familiar: familiar != nil, nearby: nearby) { finish() }
            }
            run.append(day)
        }
        finish()
        return groups
    }

    private static func continues(_ a: TravelDay, _ b: TravelDay, familiar: Bool, nearby: Bool) -> Bool {
        guard a.date != b.date, let end = a.last.capturedTimestamp, let start = b.first.capturedTimestamp else { return false }
        let gap = (start - end) / hour
        let distance = kilometer(a.last, b.first)
        guard gap >= 0, distance <= max(100, gap * 950) else { return false }
        let overnight = gap <= 29 && (a.last.capturedClock ?? "") >= "17:00"
            && (b.first.capturedClock ?? "99:99") <= "11:30"
        if nearby {
            return overnight && distance <= 5 && (a.photos + b.photos).contains {
                $0.hasValidCoordinate && kilometer(a.last, $0) > 2 && kilometer(b.first, $0) > 2
            }
        }
        if familiar { return gap <= (distance <= 85 ? 58 : 34) }
        if distance <= 22 && overnight { return true }
        return distance >= 85 && gap <= 29 && a.locatedCount >= 4 && b.locatedCount >= 4
            && min(a.span, b.span) >= 45 * 60
    }
}
