import Foundation

/// Describes a scene, never the identity or relationship of anyone in it.
nonisolated enum JourneySubject: String, Codable, Sendable {
    case stage, coffee, tea, drinks, meal, museum, sculpture, artwork, camp, campfire
    case coast, mountains, snow, lake, waterfall, flowers, forest, street, people, sun, other

    static func detect(_ labels: [String: Float]) -> Self {
        func has(_ ids: String..., above threshold: Float = 0.55) -> Bool {
            ids.contains { labels[$0, default: 0] >= threshold }
        }
        if has("concert", "performance", "theater") { return .stage }
        if has("coffee") { return .coffee }
        if has("tea_drink") { return .tea }
        if has("martini", "wine", "red_wine", "white_wine", "drink", above: 0.62) { return .drinks }
        if has("food", "restaurant", "seafood", above: 0.65) { return .meal }
        if has("statue", "sculpture", above: 0.57) { return .sculpture }
        if has("painting", above: 0.60) { return .artwork }
        if has("museum", above: 0.50) { return .museum }
        if has("camping", "tent") { return has("fire", "flame") ? .campfire : .camp }
        if has("waterfall") { return .waterfall }
        if has("sunset_sunrise", above: 0.65) { return .sun }
        if has("beach", "ocean") { return .coast }
        if has("snow", "snowboarding", "snowman") { return .snow }
        if has("lake") { return .lake }
        if has("mountain") { return .mountains }
        if has("flower", "blossom") { return .flowers }
        if has("forest", above: 0.68) { return .forest }
        if has("street", "cityscape", "alley") { return .street }
        if has("people", above: 0.80) { return .people }
        return .other
    }
}

nonisolated enum JourneyNaming {
    private static func timeOfDay(_ clock: String?) -> String? {
        guard let clock, let hour = Int(clock.prefix(2)), (0...23).contains(hour) else { return nil }
        switch hour {
        case 0..<5: return "凌晨"
        case 5..<9: return "清晨"
        case 9..<12: return "上午"
        case 12..<14: return "午间"
        case 14..<17: return "午后"
        case 17..<19: return "傍晚"
        case 19..<23: return "夜晚"
        default: return "深夜"
        }
    }

    /// A burst can contribute one vote per subject, and one clock reading.
    private static func cues(in photos: [JourneyPhoto], cover: String) -> (subject: JourneySubject?, clock: String?) {
        var counts: [JourneySubject: Int] = [:]
        var lastVote: [JourneySubject: Double] = [:]
        var coverSubject: JourneySubject?
        var clocks: [String] = []
        var lastInterval: Double?
        var intervals = 0
        for photo in photos {
            let interval = photo.captureInterval
            if interval == nil || interval != lastInterval {
                intervals += 1
                lastInterval = interval
                if let clock = photo.capturedClock { clocks.append(clock) }
            }
            guard let value = photo.visualEvidence?.subject, value != .other else { continue }
            if photo.id == cover { coverSubject = value }
            if let interval {
                guard lastVote[value] != interval else { continue }
                lastVote[value] = interval
            }
            counts[value, default: 0] += 1
        }
        let clock = clocks.isEmpty ? nil : clocks[clocks.count / 2]
        let winner = counts.keys.sorted { a, b in
            let left = counts[a, default: 0], right = counts[b, default: 0]
            if left != right { return left > right }
            if (a == coverSubject) != (b == coverSubject) { return a == coverSubject }
            return a.rawValue < b.rawValue
        }.first
        if let winner, let count = counts[winner], count >= 2, count * 5 >= intervals { return (winner, clock) }
        return (coverSubject, clock)
    }

    /// Undated photos are named for what is visible. No invented day, season,
    /// companion, or destination. A second wording is available to the editor.
    static func keepsakeNames(topic: JourneySubject?, place: String?, count: Int, seed: String) -> [String] {
        let scene: [String]
        switch topic {
        case .stage: scene = ["舞台亮起时", "灯光下的那一刻"]
        case .coffee: scene = ["一杯咖啡的时间", "咖啡香里坐一会儿"]
        case .tea: scene = ["一盏茶的工夫", "慢慢喝完这杯茶"]
        case .drinks: scene = ["杯子里的光", "留一口给回忆"]
        case .meal: scene = ["餐桌上的小欢喜", "这一口，想再尝尝"]
        case .museum: scene = ["在展厅里慢慢走", "一次看展的小旅行"]
        case .sculpture: scene = ["光落在雕塑上", "在雕塑前停一停"]
        case .artwork: scene = ["在画前多站了一会儿", "画框里的远方"]
        case .camp: scene = ["帐篷外的世界", "一次露营的小旅行"]
        case .campfire: scene = ["围着篝火", "火光里的片刻"]
        case .coast: scene = ["去海边吹吹风", "把海装进口袋"]
        case .mountains: scene = ["去山里走走", "一趟看山的旅程"]
        case .snow: scene = ["遇见一场雪", "落在镜头里的雪"]
        case .lake: scene = ["在湖边停一会儿", "湖水收下了天光"]
        case .waterfall: scene = ["走到瀑布跟前", "照片里的水声"]
        case .flowers: scene = ["正好遇见花开", "为一朵花停下"]
        case .forest: scene = ["往林子深处去", "树影间的小旅行"]
        case .street: scene = ["拐过这个街角", "一次随意的漫步"]
        case .people: scene = ["镜头前的那一刻", "留在照片里的人"]
        case .sun: scene = ["想留住这片天光", "天空换了颜色"]
        case .other, nil: scene = []
        }
        let quiet = count == 1 ? ["想留住的这一刻", "时间在这里停了一下", "这一帧，刚刚好"]
            : ["一趟藏在照片里的旅程", "几帧小欢喜", "那些想再看一遍的片刻", "一段随手记下的时光"]
        let index = seed.utf8.reduce(0) { ($0 * 31 + Int($1)) % quiet.count }
        var titles = scene
        if let place { titles.append("在\(place)停一停") }
        titles += quiet[index...] + quiet[..<index]
        return titles
    }

    @concurrent static func draftNames(for photos: [JourneyPhoto], folder: URL?) async -> [String] {
        guard !photos.isEmpty, photos.allSatisfy({ $0.capturedDay == nil }) else { return [] }
        var hints: [JourneySubject] = []
        var sampled = Set<Int>()
        for index in [0, photos.count / 2, photos.count - 1] where sampled.insert(index).inserted {
            guard !Task.isCancelled else { return [] }
            let photo = photos[index]
            guard photo.isScreenshot != true, let source = photo.imageSource(archiveFolder: folder),
                  let subject = await JourneyPhotoScreening.coverSubject(source), subject != .other else { continue }
            hints.append(subject)
        }
        // When pictures tell different stories, offer each in selection order.
        let winner = hints.first { topic in hints.filter { $0 == topic }.count >= 2 } ?? hints.first
        let locality = JourneyPlaces.representative(in: photos)
        var titles = keepsakeNames(topic: winner, place: locality, count: photos.count, seed: photos[0].id)
        for topic in hints.reversed() where topic != winner {
            let extra = keepsakeNames(topic: topic, place: nil, count: photos.count, seed: photos[0].id)[0]
            if !titles.contains(extra) { titles.insert(extra, at: 1) }
        }
        return titles
    }

    static func title(days: [JourneyDay], kind: JourneyExperience?, cover: String,
                      coverHint: JourneySubject? = nil) -> String {
        let dated = days.filter { $0.date != JourneyDay.undatedID }
        let days = dated.isEmpty ? days : dated
        guard let day = days.first else { return "旅途拾遗" }
        let places = days.compactMap { Journey.displayPlace($0.place) }
        let place = places.first
        if days.count > 1 {
            if let first = places.first, let last = places.last, first != last {
                return "从\(first)到\(last)"
            }
            if let first = places.first, let stop = places.first(where: { $0 != first }) {
                return "\(first)与\(stop)之间"
            }
            let count = ["零", "一", "两", "三", "四", "五", "六", "七", "八", "九", "十"]
            var length = days.count
            if let start = DayFormat.date(day.date), let end = days.last.flatMap({ DayFormat.date($0.date) }) {
                length = max(length, Int(end.timeIntervalSince(start) / 86_400) + 1)
            }
            let duration = (length < count.count ? count[length] : String(length)) + "天"
            if let place { return "在\(place)的\(duration)" }
            return "路上的\(duration)"
        }

        let photos = day.photos
        let cues = cues(in: photos, cover: cover)
        let clock = cues.clock ?? day.times?.first
        let time = timeOfDay(clock)
        let night = time == "夜晚" || time == "深夜" || time == "凌晨"
        let topic = cues.subject ?? coverHint
        if dated.isEmpty {
            return keepsakeNames(topic: topic, place: place, count: photos.count, seed: cover)[0]
        }
        func located(_ title: String) -> String {
            place.map { "\($0) · \(title)" } ?? title
        }
        func phrase(_ subject: String) -> String {
            guard let setting = place ?? time else { return subject }
            if setting.unicodeScalars.first?.isASCII == true { return located(subject) }
            return "\(setting)的\(subject)"
        }
        func scene(_ name: String) -> String {
            if let time { return located("\(name)的\(time)") }
            return phrase(name)
        }
        if kind == .exhibition && topic != .sculpture && topic != .artwork {
            return place.map { "在\($0)看展" } ?? time.map { "\($0)看展" } ?? "展厅漫游"
        }
        switch topic {
        case .stage: return located(night ? "舞台之夜" : "舞台灯下")
        case .coffee: return phrase("咖啡时光")
        case .tea: return located(time == "午后" ? "下午茶" : "一盏茶")
        case .drinks: return located("杯中光影")
        case .meal: return phrase("餐桌")
        case .museum: return phrase("展厅")
        case .sculpture: return located("雕塑与光")
        case .artwork: return located("画框之间")
        case .camp: return located(night ? "露营之夜" : "露营时光")
        case .campfire: return located("营地篝火")
        case .coast: return scene("海边")
        case .mountains: return phrase("山色")
        case .snow: return phrase("雪景")
        case .lake: return scene("湖畔")
        case .waterfall: return located("瀑布之下")
        case .flowers: return phrase("花影")
        case .forest: return scene("林间")
        case .sun:
            if let hour = clock.flatMap({ Int($0.prefix(2)) }) { return located(hour < 12 ? "晨光初现" : "日落时分") }
            return phrase("天光")
        case .street:
            if night { return located("街头夜色") }
            if let place { return "\(place)街头" }
            return phrase("街角")
        case .people: return located(night ? "夜色人像" : time.map { "\($0)人像" } ?? "人像随记")
        default: break
        }

        if kind == .walk { return (place ?? time).map { "\($0)漫步" } ?? "街头漫步" }
        let landscapes = photos.lazy.filter { $0.visualEvidence?.scene == .landscape }.count
        if landscapes >= 2 && landscapes * 2 >= photos.count { return phrase("风景") }
        if let place {
            guard let time else { return "在\(place)" }
            return "\(place)的\(time)"
        }
        let weekday = EditorialDate.weekdayShort(day.date)
        if !weekday.isEmpty { return time.map { "\(weekday)的\($0)" } ?? "\(weekday)随记" }
        return time.map { "\($0)随记" } ?? "旅途拾遗"
    }

    /// Dates already appear underneath the title. Only disambiguate collisions within
    /// one day, using capture time first and stable ID order only for exact ties.
    static func distinctTitles(for journeys: [Journey], overrides: [String: String]) -> [String: String] {
        let grouped = Dictionary(grouping: journeys.filter { !$0.latestDay.isEmpty }, by: \.firstDay)
        var titles = overrides
        for group in grouped.values where group.count > 1 {
            let matching = Dictionary(grouping: group, by: { overrides[$0.id] ?? $0.name })
            for (name, trips) in matching where trips.count > 1 {
                var used = Set<String>()
                let sorted = trips.sorted { ($0.days.first?.times?.first ?? "", $0.id)
                    < ($1.days.first?.times?.first ?? "", $1.id) }
                for (index, trip) in sorted.enumerated() {
                    let time = trip.days.first?.times?.first
                    let suffix = time.flatMap { used.insert($0).inserted ? $0 : nil } ?? String(index + 1)
                    titles[trip.id] = "\(name) · \(suffix)"
                }
            }
        }
        return titles
    }
}
