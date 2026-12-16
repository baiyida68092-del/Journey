#if os(macOS)
import Foundation

/// A small vocabulary shared by the automatic edit and the cover proofs.
/// Never surface arbitrary text from a private note. Only known fragments can
/// cross from a note to a headline. No Photos fetch or image decoding here.
nonisolated enum JourneyTitleIdeas {
    private struct Evidence {
        var votes = 0
        var favorite = false
        var cover = false
        var lastSlice: Double?
        var score: Int { votes * 4 + (favorite ? 3 : 0) + (cover ? 2 : 0) }
    }

    private static func subjects(_ trip: Journey, cover: String, hint: JourneySubject?,
                                 favorites: Set<String>, reviews: [String: PhotoReview]) -> [JourneySubject] {
        var counts = [JourneySubject: Evidence]()
        let total = trip.photoCount
        let step = max(1, (total + 63) / 64)
        var base = 0
        for day in trip.days {
            defer { base += day.photos.count }
            let start = (step - base % step) % step
            var indices = Array(stride(from: start, to: day.photos.count, by: step))
            if step > 1, let i = day.photos.firstIndex(where: { $0.id == cover }), i % step != start {
                indices.insert(i, at: indices.firstIndex(where: { $0 > i }) ?? indices.endIndex)
            }
            for i in indices {
                let photo = day.photos[i]
                guard photo.isScreenshot != true, reviews[photo.id]?.decision != .skipped else { continue }
                let isCover = photo.id == cover
                guard let topic = photo.visualEvidence?.subject ?? (isCover ? hint : nil), topic != .other else { continue }
                var evidence = counts[topic, default: Evidence()]
                evidence.cover = evidence.cover || isCover
                evidence.favorite = evidence.favorite || favorites.contains(photo.id) || reviews[photo.id]?.decision == .picked
                if photo.captureInterval == nil || photo.captureInterval != evidence.lastSlice {
                    evidence.votes += 1
                    evidence.lastSlice = photo.captureInterval
                }
                counts[topic] = evidence
            }
        }
        return counts.filter { _, e in
            e.cover || e.favorite || e.votes >= 2 || total <= 4
        }.sorted { a, b in
            a.value.score == b.value.score ? a.key.rawValue < b.key.rawValue : a.value.score > b.value.score
        }.map(\.key)
    }

    private static let fragments = [
        "多走了一站", "错过了末班车", "走了两个小时", "绕了一圈", "停了很久", "等到天黑",
        "坐到天黑", "赶上了日落", "走错了路", "又看见了那座塔", "沿山脊往前走",
        "街角的老房子", "午后的红叶", "最后一盏街灯", "沿着湖边", "沿着河岸",
        "窗边的位置", "雨停以后", "雨过天晴", "山的轮廓", "群山之间", "一重接一重"
    ]
    private static let details = [
        "梧桐", "街角", "老房子", "街灯", "红叶", "石板路", "鸟居", "河岸", "露台",
        "山脊", "草坡", "云影", "木船", "黑沙", "潮水", "白线", "水雾", "瀑布", "晚霞",
        "橘子", "草莓", "窗台", "月亮", "烟花", "小狗", "屋顶", "风筝", "落叶", "樱花",
        "湖边", "树下", "展厅", "木构装置", "海风", "霓虹", "车窗", "雪山", "咖啡", "雨声"
    ]

    private static func excerpts(_ notes: [String]) -> [String] {
        var result = [String]()
        for note in notes.prefix(12) {
            let sentences = note.prefix(512).split { "。！？!?；;\n".contains($0) }
            for sentence in sentences {
                let line = String(sentence)
                guard !["没", "不", "别", "未", "想去", "差一点", "本来", "险些", "希望", "打算", "下次", "如果", "差点", "要是"].contains(where: line.contains) else { continue }
                let hits = fragments.filter { line.contains($0) }
                if let first = hits.first { result.append(first) }
                let seen = details.filter { line.contains($0) }
                if seen.contains("街角"), seen.contains("梧桐") {
                    result.append("街角的梧桐")
                } else if seen.count > 1 {
                    result.append(seen[0] + "与" + seen[1])
                }
                if hits.contains("多走了一站") { result.append("下一站以前") }
                result.append(contentsOf: hits.dropFirst())
                if result.count >= 4 { return result }
            }
        }
        return result
    }

    private static func pair(_ a: JourneySubject, _ b: JourneySubject) -> String? {
        let both: Set<JourneySubject> = [a, b]
        if both.contains(.museum) || both.contains(.artwork) {
            if both.contains(.coffee) { return "画框与咖啡杯" }
            if both.contains(.meal) { return "看展与吃饭" }
            if both.contains(.street) { return "街头与展厅" }
        }
        switch both {
        case [.street, .coffee]: return "一条街一杯咖啡"
        case [.coffee, .meal]: return "咖啡也上桌了"
        case [.stage, .drinks]: return "舞台灯与杯中光"
        case [.lake, .mountains]: return "一半是湖一半是山"
        case [.lake, .campfire]: return "湖光与火光"
        case [.lake, .camp]: return "湖与帐篷"
        case [.snow, .forest]: return "树梢与雪"
        case [.snow, .mountains]: return "山与雪的边界"
        case [.coast, .sun]: return "海与天交换颜色"
        case [.flowers, .street]: return "花开到街上"
        case [.mountains, .coast]: return "山海之间"
        default: return nil
        }
    }

    private static func lines(_ topic: JourneySubject) -> [String] {
        switch topic {
        case .stage: ["灯光落在台上", "想再看一场", "舞台正中央", "灯亮的那一刻"]
        case .coffee: ["先喝杯咖啡", "咖啡杯里的光", "留一杯的时间", "咖啡慢慢凉"]
        case .tea: ["坐下来喝茶", "一盏茶的工夫", "杯沿的光", "慢慢喝完这杯茶"]
        case .drinks: ["这一杯先拍照", "倒进杯里的光", "杯沿以上", "杯中的小世界"]
        case .meal: ["这一口先留着", "餐桌上的颜色", "想再吃一回", "镜头先吃"]
        case .museum: ["在展厅里停一停", "展厅一角", "展厅里的光", "慢慢逛完展厅"]
        case .sculpture: ["绕着雕塑看", "雕塑的侧面", "形状与光", "在雕塑前"]
        case .artwork: ["在画前多看一眼", "画框以内", "画框以外的事", "站在画的这边"]
        case .camp: ["把帐篷支起来", "帐篷的轮廓", "帐篷之外", "拎着房子出门"]
        case .campfire: ["围着火坐一会", "火星升起来", "篝火的颜色", "看火苗跳舞"]
        case .coast: ["想再去看海", "岸线以外", "海占满了画面", "再往前就是海"]
        case .mountains: ["抬头看山", "山的轮廓", "山那边还有山", "把山装进画幅"]
        case .snow: ["想把雪留住", "白色的边界", "雪落进镜头", "一片雪的留白"]
        case .lake: ["在湖边停一停", "湖面的光", "湖水把天收下", "留一面湖"]
        case .waterfall: ["去听水声", "水落下的地方", "一道白练", "站在瀑布前"]
        case .flowers: ["为花停一下", "花开的样子", "花把镜头挤满", "把花期留下"]
        case .forest: ["往林子里去", "树影之间", "林子藏住了路", "镜头里的树"]
        case .street: ["再逛一条街", "街角取景", "转角以外", "路过这条街"]
        case .people: ["把人留在画里", "镜头前的人", "在镜头的另一边", "这一帧人像"]
        case .sun: ["想留住这片光", "天光变色时", "天边那道光", "天空换了底色"]
        case .other: []
        }
    }

    static func ranked(_ trip: Journey, notes: [String], cover: String, hint: JourneySubject?,
                       favorites: Set<String>, reviews: [String: PhotoReview]) -> [String] {
        let topics = subjects(trip, cover: cover, hint: hint, favorites: favorites, reviews: reviews)
        var result = excerpts(notes)
        let seed = CoverLayout.seed(trip.id) % 10
        let dated = !trip.latestDay.isEmpty
        let day = trip.days.first
        let place = day.flatMap { Journey.displayPlace($0.place) }
        let first = day?.times?.first.flatMap { Int($0.prefix(2)) }
        let last = day?.times?.last.flatMap { Int($0.prefix(2)) }
        let single = dated && trip.days.count == 1
        if let topic = topics.first {
            if let matched = topics.dropFirst().prefix(2).compactMap({ pair(topic, $0) }).first {
                result.append(matched)
            }
            if single, let first, let last, first >= 16, last <= 20, topic == .sun {
                result.append("日落这一页")
            }
            let phrases = lines(topic)
            let lead = seed < 6 ? 0 : (seed < 9 ? 1 : 2)
            result.append(phrases[lead])
            result += phrases
            if topics.count > 1 { result += lines(topics[1]) }
        } else if trip.experience == .exhibition {
            result += ["在展厅里停一停", "看展去吧", "展厅一角", "走进下一间展厅"]
        } else if trip.experience == .walk {
            result += ["再走一段路", "沿途随手拍", "步子慢下来", "散步的理由"]
        }
        if result.isEmpty, let frame = trip.photo(id: cover), frame.isScreenshot != true,
           reviews[cover]?.decision != .skipped {
            switch frame.visualEvidence?.scene {
            case .landscape: result += ["这片风景想留着", "把远处拉近", "画幅之外"]
            case .street: result += ["街头取景", "街道的侧面", "城市在镜头里"]
            case .art: result += ["在作品前停一会", "画面里的画面", "再看一眼"]
            case .detail: result += ["镜头靠近一点", "小事的特写", "细看这一帧"]
            case nil: break
            }
        }
        let hasStory = !result.isEmpty
        if single, let first, let last, (0...23).contains(first), (first...23).contains(last) {
            if first < 12 && last >= 19 { result += ["从早拍到晚", "早晚之间"] }
            else if first >= 12 && first <= 16 && last >= 19 { result += ["从午后到入夜", "一路拍到晚上"] }
            else if first >= 19 { result += ["入夜以后", "夜色取景", "夜里这一刻"] }
            else if last <= 8 && first >= 5 { result += ["一早就开拍", "清晨取景"] }
            else if first >= 14 && last < 17 { result += ["午后这一页", "把下午留下"] }
            if first == last, let place, place.count <= 4 {
                let numbers = ["零","一","两","三","四","五","六","七","八","九","十","十一","十二"]
                let clock = (first == 0 ? "午夜" : first < 5 ? "凌晨" : first < 12 ? "上午" : first == 12 ? "中午" : first < 18 ? "下午" : "晚上")
                    + numbers[first == 0 || first == 12 ? 12 : first % 12] + "点"
                result.insert(clock + "的" + place, at: hasStory ? result.count : 0)
            }
        }
        if dated, trip.days.count > 1, let place, let end = trip.days.last.flatMap({ Journey.displayPlace($0.place) }), place != end {
            result += ["从\(place)到\(end)", "\(place)与\(end)之间"]
        }
        if let place { result += ["在\(place)停一停", "镜头里的\(place)"] }
        var unique = Set<String>()
        return result.filter { (4...9).contains($0.count) && unique.insert($0).inserted }
    }

    static func quiet(_ trip: Journey) -> [String] {
        let pool = trip.photoCount == 1 ? ["记得这一幕", "这一帧刚刚好", "只留这一张", "把这一刻收好"]
            : ["翻到这一页", "随手留下的几帧", "想再看一遍", "镜头里的小事", "那些没写下的事", "这一卷留给自己"]
        let start = Int(CoverLayout.seed(trip.id) % UInt64(pool.count))
        return Array(pool[start...] + pool[..<start])
    }
}
#endif
