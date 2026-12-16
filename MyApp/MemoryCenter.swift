import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers
import UserNotifications

// MARK: - Model

/// A memory for a local calendar day. The journey day identifies the page to open.
nonisolated struct MemoryItem: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        case reminder
        case anniversary
        case onThisDay
        case sameWeek
        case monthAgo
        case favorite
        case revisit
    }

    let date: String
    let kind: Kind
    let journeyID: String
    let dayID: String?
    let photoID: String?
    let title: String
    let body: String

    var id: String { "\(date)#\(kind.rawValue)#\(journeyID)#\(dayID ?? "")#\(photoID ?? "")" }

    var cooldownKeys: [String] {
        var keys = ["j:\(journeyID)"]
        if let photoID { keys.append("p:\(photoID)") }
        return keys
    }
}

nonisolated enum MemoryFrequency: String, Codable, CaseIterable, Identifiable, Sendable {
    case daily
    case weekly

    var id: Self { self }

    var title: String {
        switch self {
        case .daily: "每天"
        case .weekly: "每周"
        }
    }
}

/// Immutable inputs captured from the library before planning off the main actor.
nonisolated struct MemorySource: Sendable {
    let journeys: [Journey]
    let titles: [String: String]
    let covers: [String: String]
    let favorites: Set<String>
    let reminders: Set<String>
}

// MARK: - Calendar and planning

nonisolated enum DayKey {
    static var localCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    static func string(from date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func date(_ key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        // Use noon for date arithmetic in time zones that change clocks at midnight.
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)),
              string(from: date, calendar: calendar) == key else { return nil }
        return date
    }

    static func days(from a: String, to b: String, calendar: Calendar) -> Int? {
        guard let da = date(a, calendar: calendar), let db = date(b, calendar: calendar) else { return nil }
        return calendar.dateComponents([.day], from: da, to: db).day
    }

    static func monday(of date: Date, calendar: Calendar) -> Date {
        let offset = (calendar.component(.weekday, from: date) + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -offset, to: date) ?? date
        return calendar.startOfDay(for: monday)
    }

    static func fireDate(_ key: String, hour: Int, minute: Int, calendar: Calendar) -> Date? {
        guard let day = date(key, calendar: calendar),
              let fire = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
              calendar.isDate(fire, inSameDayAs: day) else { return nil }
        return fire
    }
}

nonisolated enum MemoryEngine {
    struct Candidate {
        let item: MemoryItem
        let score: Double
    }

    static let journeyCooldownDays = 21
    static let photoCooldownDays = 90

    private struct DayEntry {
        let journeyID: String
        let date: String
        let body: String
        let photoID: String
        let photoCount: Int
    }

    private struct FavoriteEntry {
        let journeyID: String
        let date: String
        let body: String
        let photoID: String
    }

    private struct Anniversary {
        let journeyID: String
        let start: String
        let dayID: String
        let body: String
        let photoID: String?
        let wantsReminder: Bool
    }

    private struct Archive {
        var daysByDate: [String: [DayEntry]] = [:]
        var daysByMonthDay: [String: [DayEntry]] = [:]
        var anniversaries: [String: [Anniversary]] = [:]
        var favorites: [FavoriteEntry] = []

        init(_ source: MemorySource) {
            for journey in source.journeys {
                let title = source.titles[journey.id] ?? journey.name
                let preferredCover = source.covers[journey.id] ?? journey.cover
                for day in journey.days {
                    guard day.date.count == 10 else { continue }
                    let favoritePhotos = day.photos.filter { source.favorites.contains($0.id) }
                    let favoriteBody = EditorialDate.join([title, EditorialDate.fullChinese(day.date)])
                    favorites.append(contentsOf: favoritePhotos.map {
                        FavoriteEntry(journeyID: journey.id, date: day.date, body: favoriteBody, photoID: $0.id)
                    })

                    let usablePhotos = day.photos.filter { $0.isScreenshot != true }
                    guard let photo = usablePhotos.first(where: { source.favorites.contains($0.id) })
                            ?? usablePhotos.first(where: { $0.id == preferredCover })
                            ?? usablePhotos.first else { continue }
                    let place = Journey.displayPlace(day.place).flatMap { title.contains($0) ? nil : $0 }
                    let entry = DayEntry(journeyID: journey.id, date: day.date,
                                         body: EditorialDate.join([title, place]),
                                         photoID: photo.id, photoCount: usablePhotos.count)
                    daysByDate[day.date, default: []].append(entry)
                    daysByMonthDay[String(day.date.suffix(5)), default: []].append(entry)
                }

                let start = journey.firstDay
                let wantsReminder = source.reminders.contains(journey.id)
                guard start.count == 10, wantsReminder || journey.days.count > 1,
                      let day = journey.days.first(where: { $0.date == start }) ?? journey.days.first else { continue }
                let photoID = daysByDate[day.date]?.last(where: { $0.journeyID == journey.id })?.photoID
                guard wantsReminder || photoID != nil else { continue }
                anniversaries[String(start.suffix(5)), default: []].append(
                    Anniversary(journeyID: journey.id, start: start, dayID: day.id,
                                body: title, photoID: photoID, wantsReminder: wantsReminder)
                )
            }
        }
    }

    static func candidates(on date: Date, source: MemorySource, calendar: Calendar) -> [Candidate] {
        candidates(on: date, archive: Archive(source), calendar: calendar)
    }

    private static func candidates(on date: Date, archive: Archive, calendar: Calendar) -> [Candidate] {
        let key = DayKey.string(from: date, calendar: calendar)
        let targetYear = calendar.component(.year, from: date)
        var candidates: [Candidate] = []

        for anniversary in archive.anniversaries[String(key.suffix(5)), default: []] {
            guard let originalYear = Int(anniversary.start.prefix(4)), originalYear < targetYear else { continue }
            candidates.append(Candidate(
                item: MemoryItem(date: key, kind: anniversary.wantsReminder ? .reminder : .anniversary,
                                 journeyID: anniversary.journeyID, dayID: anniversary.dayID, photoID: anniversary.photoID,
                                 title: "出发 \(targetYear - originalYear) 周年", body: anniversary.body),
                score: anniversary.wantsReminder ? 300 : 120
            ))
        }

        // Resolve the actual nearby dates first so the anniversary year is correct around New Year.
        for offset in -3...3 {
            guard let nearby = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
            let anniversaryYear = calendar.component(.year, from: nearby)
            let monthDay = String(DayKey.string(from: nearby, calendar: calendar).suffix(5))
            for entry in archive.daysByMonthDay[monthDay, default: []] {
                guard let originalYear = Int(entry.date.prefix(4)), originalYear < anniversaryYear else { continue }
                let years = anniversaryYear - originalYear
                let kind: MemoryItem.Kind = offset == 0 ? .onThisDay : .sameWeek
                let yearLabel = years == 1 ? "去年" : "\(years) 年前"
                let title = offset == 0 ? "\(yearLabel)的今天" : "\(yearLabel)的这一周"
                let score = offset == 0
                    ? 100 + Double(min(years, 10)) + Double(min(entry.photoCount, 20)) / 10
                    : 60 - Double(abs(offset)) * 6
                candidates.append(Candidate(item: item(for: entry, on: key, kind: kind, title: title), score: score))
            }
        }

        if let previousMonth = calendar.date(byAdding: .month, value: -1, to: date) {
            let monthKey = DayKey.string(from: previousMonth, calendar: calendar)
            for entry in archive.daysByDate[monthKey, default: []] {
                candidates.append(Candidate(item: item(for: entry, on: key, kind: .monthAgo, title: "一个月前"), score: 40))
            }
        }

        for favorite in archive.favorites where favorite.date < key {
            let jitter = Double(stableHash("\(key)|\(favorite.photoID)") % 100) / 10
            candidates.append(Candidate(
                item: MemoryItem(date: key, kind: .favorite, journeyID: favorite.journeyID, dayID: favorite.date,
                                 photoID: favorite.photoID, title: "收藏回顾", body: favorite.body),
                score: 30 + jitter
            ))
        }

        return candidates.sorted(by: preferred)
    }

    static func plan(
        from start: Date,
        days: Int,
        frequency: MemoryFrequency,
        source: MemorySource,
        history: [String: String],
        calendar: Calendar,
        deliveredDays: Set<String> = [],
        excludeToday: Bool = false
    ) -> [MemoryItem] {
        let archive = Archive(source)
        var lastUsed = history
        var planned: [MemoryItem] = []

        func commit(_ item: MemoryItem) {
            planned.append(item)
            record(item, in: &lastUsed)
        }

        let offsets = (0..<max(0, days)).dropFirst(excludeToday ? 1 : 0)
        let dates = offsets.compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
            .filter { !deliveredDays.contains(DayKey.string(from: $0, calendar: calendar)) }

        switch frequency {
        case .daily:
            for date in dates {
                if let pick = candidates(on: date, archive: archive, calendar: calendar).first(where: {
                    !isCoolingDown($0.item, history: lastUsed, calendar: calendar)
                }) {
                    commit(pick.item)
                }
            }

        case .weekly:
            let weeks = Dictionary(grouping: dates) { DayKey.monday(of: $0, calendar: calendar) }
            let deliveredWeeks = Set(deliveredDays.compactMap { DayKey.date($0, calendar: calendar) }.map {
                DayKey.monday(of: $0, calendar: calendar)
            })
            for monday in weeks.keys.sorted() {
                let byDay = weeks[monday, default: []].map { candidates(on: $0, archive: archive, calendar: calendar) }
                let reminders = byDay.compactMap { $0.first(where: { $0.item.kind == .reminder }) }
                if !reminders.isEmpty {
                    for reminder in reminders { commit(reminder.item) }
                } else if !deliveredWeeks.contains(monday),
                          let best = byDay.joined().filter({
                              !isCoolingDown($0.item, history: lastUsed, calendar: calendar)
                          }).min(by: preferred) {
                    commit(best.item)
                }
            }
        }

        return planned
    }

    /// The homepage can revisit older photos and preview examples without scheduling either as a push.
    static func featured(
        on date: Date,
        personal: MemorySource,
        previews: MemorySource,
        previous: MemoryItem?,
        history: [String: String],
        calendar: Calendar
    ) -> MemoryItem? {
        let key = DayKey.string(from: date, calendar: calendar)
        let source = personal.journeys.isEmpty ? previews : personal
        if let previous, previous.date == key,
           let journey = source.journeys.first(where: { $0.id == previous.journeyID }),
           let day = journey.days.first(where: { $0.id == previous.dayID }),
           day.photos.contains(where: {
               $0.id == previous.photoID && ($0.isScreenshot != true || previous.kind == .favorite)
           }) {
            return previous
        }

        let archive = Archive(source)
        if let best = candidates(on: date, archive: archive, calendar: calendar).first(where: {
            $0.item.photoID != nil && !isCoolingDown($0.item, history: history, calendar: calendar)
        }) {
            return best.item
        }

        guard let cutoff = calendar.date(byAdding: .day, value: -30, to: date) else { return nil }
        let cutoffKey = DayKey.string(from: cutoff, calendar: calendar)
        return archive.daysByDate.keys.sorted(by: >).lazy.filter { $0 <= cutoffKey }
            .compactMap { day -> Candidate? in
                archive.daysByDate[day, default: []].compactMap { entry -> Candidate? in
                    let candidate = item(for: entry, on: key, kind: .revisit, title: "重温旅程")
                    guard !isCoolingDown(candidate, history: history, calendar: calendar) else { return nil }
                    return Candidate(item: candidate, score: 0)
                }.min(by: preferred)
            }.first?.item
    }

    static func record(_ item: MemoryItem, in history: inout [String: String]) {
        for key in item.cooldownKeys where history[key, default: ""] < item.date {
            history[key] = item.date
        }
    }

    private static func isCoolingDown(_ item: MemoryItem, history: [String: String], calendar: Calendar) -> Bool {
        guard item.kind != .reminder else { return false }
        return item.cooldownKeys.contains { key in
            guard let last = history[key], let elapsed = DayKey.days(from: last, to: item.date, calendar: calendar),
                  elapsed >= 0 else { return false }
            return elapsed < (key.hasPrefix("p:") ? photoCooldownDays : journeyCooldownDays)
        }
    }

    private static func item(for entry: DayEntry, on date: String, kind: MemoryItem.Kind, title: String) -> MemoryItem {
        MemoryItem(date: date, kind: kind, journeyID: entry.journeyID, dayID: entry.date,
                   photoID: entry.photoID, title: title, body: entry.body)
    }

    private static func preferred(_ lhs: Candidate, _ rhs: Candidate) -> Bool {
        if lhs.score != rhs.score { return lhs.score > rhs.score }
        let left = stableHash(lhs.item.id)
        let right = stableHash(rhs.item.id)
        return left != right ? left < right : lhs.item.id < rhs.item.id
    }

    /// FNV-1a keeps tie breaks consistent across launches.
    private static func stableHash(_ string: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return hash
    }
}

// MARK: - Notification state

/// The original fire time is kept with an accepted request so preference changes cannot backdate deliveries.
nonisolated private struct MemoryDelivery: Codable, Equatable, Sendable {
    let item: MemoryItem
    let fire: Date

    static func read(_ request: UNNotificationRequest) -> Self? {
        guard let data = request.content.userInfo["memoryDelivery"] as? Data else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func matches(_ request: UNNotificationRequest) -> Bool {
        guard Self.read(request) == self, let trigger = request.trigger as? UNCalendarNotificationTrigger else {
            return false
        }
        return trigger.nextTriggerDate() == fire
    }
}

nonisolated private struct MemoryDraft: Sendable {
    let featured: MemoryItem?
    let deliveries: [MemoryDelivery]
    let localPhotos: [String: URL]
}

// MARK: - Center

@MainActor @Observable
final class MemoryCenter {
    private(set) var isEnabled: Bool
    private(set) var deliveryTime: DateComponents
    private(set) var frequency: MemoryFrequency
    private(set) var reminders: Set<String>
    private(set) var plan: [MemoryItem]
    private(set) var authorization: UNAuthorizationStatus = .notDetermined

    /// Kept across launches until the app can open the library page.
    var pendingOpen: MemoryItem? {
        didSet { save(pendingOpen, to: Keys.pendingOpen) }
    }

    private var selection: MemoryItem?
    private var dismissed: Set<String>
    private var deliveries: [String: MemoryDelivery]
    private var featureHistory: [String: String]

    private let defaults: UserDefaults
    private let notifications = UNUserNotificationCenter.current()
    private let delegate = MemoryNotificationDelegate()
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var runningRefresh: Task<Void, Never>?
    @ObservationIgnored private var requestingAuthorization = false

    private enum Keys {
        static let enabled = "journey.memory.enabled"
        static let hour = "journey.memory.hour"
        static let minute = "journey.memory.minute"
        static let frequency = "journey.memory.frequency"
        static let reminders = "journey.memory.reminders"
        static let plan = "journey.memory.plan"
        static let deliveries = "journey.memory.deliveries"
        static let dismissed = "journey.memory.dismissed"
        static let legacyHistory = "journey.memory.history"
        static let selection = "journey.memory.featured"
        static let featureHistory = "journey.memory.featureHistory"
        static let pendingOpen = "journey.memory.pendingOpen"
    }

    nonisolated static let requestPrefix = "journey.memory."

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Keys.enabled)
        let hour = defaults.object(forKey: Keys.hour) as? Int ?? 20
        let minute = defaults.object(forKey: Keys.minute) as? Int ?? 0
        deliveryTime = DateComponents(hour: (0..<24).contains(hour) ? hour : 20,
                                      minute: (0..<60).contains(minute) ? minute : 0)
        frequency = defaults.string(forKey: Keys.frequency).flatMap(MemoryFrequency.init) ?? .daily
        reminders = Set(defaults.stringArray(forKey: Keys.reminders) ?? [])
        plan = Self.read([MemoryItem].self, from: Keys.plan, defaults: defaults) ?? []
        deliveries = Self.read([String: MemoryDelivery].self, from: Keys.deliveries, defaults: defaults) ?? [:]
        selection = Self.read(MemoryItem.self, from: Keys.selection, defaults: defaults)
        dismissed = Set(defaults.stringArray(forKey: Keys.dismissed) ?? [])
        featureHistory = defaults.dictionary(forKey: Keys.featureHistory) as? [String: String] ?? [:]
        pendingOpen = Self.read(MemoryItem.self, from: Keys.pendingOpen, defaults: defaults)

        delegate.onOpen = { [weak self] item, delivery, identifier in
            guard let self else { return }
            if let delivery, delivery.fire <= .now {
                self.deliveries[item.date] = delivery
                self.save(self.deliveries, to: Keys.deliveries)
            }
            self.pendingOpen = item
            self.dismiss(item)
            self.notifications.removeDeliveredNotifications(withIdentifiers: [identifier])
        }
        notifications.delegate = delegate
    }

    // MARK: In-app memories

    var featuredMemory: MemoryItem? {
        let today = DayKey.string(from: .now, calendar: DayKey.localCalendar)
        guard let selection, selection.date == today, !dismissed.contains(selection.id) else { return nil }
        return selection
    }

    var todayMemory: MemoryItem? {
        let today = DayKey.string(from: .now, calendar: DayKey.localCalendar)
        guard isEnabled, let delivery = deliveries[today], delivery.fire <= .now,
              !dismissed.contains(delivery.item.id) else { return nil }
        return delivery.item
    }

    var upcoming: [MemoryItem] {
        guard canScheduleNotifications else { return [] }
        let now = Date.now
        return plan.filter { item in
            guard let delivery = deliveries[item.date] else { return false }
            return delivery.item == item && delivery.fire > now
        }
    }

    var deliveryDate: Date {
        let calendar = DayKey.localCalendar
        let key = DayKey.string(from: .now, calendar: calendar)
        return DayKey.fireDate(key, hour: deliveryTime.hour ?? 20, minute: deliveryTime.minute ?? 0, calendar: calendar) ?? .now
    }

    func fireDate(for item: MemoryItem) -> Date? {
        if let delivery = deliveries[item.date], delivery.item == item { return delivery.fire }
        return DayKey.fireDate(item.date, hour: deliveryTime.hour ?? 20, minute: deliveryTime.minute ?? 0,
                               calendar: DayKey.localCalendar)
    }

    func dismiss(_ item: MemoryItem) {
        if dismissed.insert(item.id).inserted {
            defaults.set(dismissed.sorted(), forKey: Keys.dismissed)
        }
    }

    func markOpened(_ item: MemoryItem) {
        dismiss(item)
        if deliveries[item.date]?.item.id == item.id {
            notifications.removeDeliveredNotifications(withIdentifiers: [Self.requestID(for: item)])
        }
    }

    // MARK: Settings

    func setEnabled(_ enabled: Bool, library: JourneyLibrary) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        defaults.set(enabled, forKey: Keys.enabled)

        if enabled {
            Task { await requestAuthorization(using: library) }
        } else {
            let now = Date.now
            let future = deliveries.values.filter { $0.fire > now }
            removePending(future.map { Self.requestID(for: $0.item) })
            replacePlan([])
        }

        scheduleRefresh(using: library)
    }

    func setDeliveryDate(_ date: Date, library: JourneyLibrary) {
        let time = DayKey.localCalendar.dateComponents([.hour, .minute], from: date)
        guard deliveryTime != time else { return }
        deliveryTime = time
        defaults.set(time.hour, forKey: Keys.hour)
        defaults.set(time.minute, forKey: Keys.minute)
        scheduleRefresh(using: library)
    }

    func setFrequency(_ value: MemoryFrequency, library: JourneyLibrary) {
        guard frequency != value else { return }
        frequency = value
        defaults.set(value.rawValue, forKey: Keys.frequency)
        scheduleRefresh(using: library)
    }

    func hasReminder(_ journeyID: String) -> Bool { reminders.contains(journeyID) }

    func toggleReminder(for journeyID: String, library: JourneyLibrary) {
        guard library.personalJourneys.contains(where: { $0.id == journeyID }) else { return }
        if reminders.remove(journeyID) == nil {
            reminders.insert(journeyID)
            library.showToast("已开启周年提醒")
        } else {
            library.showToast("已关闭周年提醒")
        }
        defaults.set(reminders.sorted(), forKey: Keys.reminders)
        scheduleRefresh(using: library)
    }

    private func requestAuthorization(using library: JourneyLibrary) async {
        guard !requestingAuthorization else { return }
        requestingAuthorization = true
        defer { requestingAuthorization = false }

        let status = await notifications.notificationSettings().authorizationStatus
        if isEnabled, status == .notDetermined || status == .provisional {
            _ = try? await notifications.requestAuthorization(options: [.alert, .sound])
        }
        scheduleRefresh(using: library)
    }

    private var canScheduleNotifications: Bool {
        guard isEnabled else { return false }
        switch authorization {
        case .authorized, .provisional: return true
        #if os(iOS)
        case .ephemeral: return true
        #endif
        default: return false
        }
    }

    // MARK: Refresh and reconciliation

    /// Coalesce library updates while allowing only one task to write to UserNotifications.
    func scheduleRefresh(using library: JourneyLibrary) {
        revision += 1
        let revision = revision
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            await self?.enqueueRefresh(using: library, revision: revision)
        }
    }

    func refresh(using library: JourneyLibrary) async {
        debounceTask?.cancel()
        revision += 1
        await enqueueRefresh(using: library, revision: revision)
    }

    private func enqueueRefresh(using library: JourneyLibrary, revision: Int) async {
        let previous = runningRefresh
        let task = Task {
            await previous?.value
            guard revision == self.revision else { return }
            await buildAndSync(using: library, revision: revision)
        }
        runningRefresh = task
        await task.value
        if revision == self.revision { runningRefresh = nil }
    }

    private func buildAndSync(using library: JourneyLibrary, revision: Int) async {
        async let settings = notifications.notificationSettings()
        async let pending = notifications.pendingNotificationRequests()
        async let delivered = notifications.deliveredNotifications()
        let (status, requests, sent) = await (settings.authorizationStatus, pending, delivered)
        guard revision == self.revision else { return }

        authorization = status
        let ownRequests = requests.filter { $0.identifier.hasPrefix(Self.requestPrefix) }
        let allowed = canScheduleNotifications
        let now = Date.now
        let calendar = DayKey.localCalendar
        let today = calendar.startOfDay(for: now)
        let todayKey = DayKey.string(from: today, calendar: calendar)
        let cutoff = calendar.date(byAdding: .day, value: -MemoryEngine.photoCooldownDays, to: today) ?? today
        let cutoffKey = DayKey.string(from: cutoff, calendar: calendar)

        recoverDeliveries(pending: ownRequests, delivered: sent, now: now, cutoffKey: cutoffKey)
        if !allowed {
            removePending(ownRequests.map(\.identifier))
            replacePlan([])
        }
        guard library.isPersonalMemorySourceReady else { return }

        let past = deliveries.values.filter { $0.fire <= now && $0.item.date <= todayKey }
        let deliveredDays = Set(past.map { $0.item.date })
        var history = defaults.dictionary(forKey: Keys.legacyHistory) as? [String: String] ?? [:]
        history = history.filter { $0.value >= cutoffKey && $0.value <= todayKey }
        for delivery in past { MemoryEngine.record(delivery.item, in: &history) }
        let homeHistory = history.merging(featureHistory, uniquingKeysWith: max)

        let titles = library.suggestedTitles.merging(library.customTitles, uniquingKeysWith: { _, custom in custom })
        let personal = MemorySource(journeys: library.personalJourneys, titles: titles,
                                    covers: library.customCovers, favorites: library.favorites, reminders: reminders)
        let previews = MemorySource(journeys: library.previewJourneys, titles: library.customTitles,
                                    covers: library.customCovers, favorites: library.favorites, reminders: [])
        let selected = selection
        let frequency = frequency
        let hour = deliveryTime.hour ?? 20
        let minute = deliveryTime.minute ?? 0
        let archiveFolder = library.archiveFolder
        let recipeByPhoto = library.edits
        let notificationHistory = history

        let draft = await Task.detached(priority: .utility) {
            let featured = MemoryEngine.featured(on: today, personal: personal, previews: previews,
                                                previous: selected, history: homeHistory, calendar: calendar)
            guard allowed, !personal.journeys.isEmpty else {
                return MemoryDraft(featured: featured, deliveries: [], localPhotos: [:])
            }

            let todayFire = DayKey.fireDate(todayKey, hour: hour, minute: minute, calendar: calendar)
            let picks = MemoryEngine.plan(
                from: today, days: frequency == .daily ? 28 : 56, frequency: frequency,
                source: personal, history: notificationHistory, calendar: calendar,
                deliveredDays: deliveredDays, excludeToday: todayFire.map { $0 <= now } ?? true
            )
            let deliveries = picks.compactMap { item -> MemoryDelivery? in
                guard let fire = DayKey.fireDate(item.date, hour: hour, minute: minute, calendar: calendar), fire > now else {
                    return nil
                }
                return MemoryDelivery(item: item, fire: fire)
            }
            let wantedPhotos = Set(deliveries.compactMap { $0.item.photoID })
            var localPhotos: [String: URL] = [:]
            if let archiveFolder, !wantedPhotos.isEmpty {
                for journey in personal.journeys {
                    for day in journey.days {
                        for photo in day.photos where wantedPhotos.contains(photo.id) {
                            guard let filename = photo.filename else { continue }
                            localPhotos[photo.id] = archiveFolder.appending(path: filename)
                        }
                    }
                }
            }
            return MemoryDraft(featured: featured, deliveries: deliveries, localPhotos: localPhotos)
        }.value
        guard revision == self.revision else { return }

        if draft.featured != selection {
            selection = draft.featured
            save(selection, to: Keys.selection)
            if let item = selection, !personal.journeys.isEmpty {
                MemoryEngine.record(item, in: &featureHistory)
                featureHistory = featureHistory.filter { $0.value >= cutoffKey && $0.value <= todayKey }
                defaults.set(featureHistory, forKey: Keys.featureHistory)
            }
        }
        let recentDismissals = dismissed.filter { String($0.prefix(10)) >= cutoffKey }
        if dismissed != recentDismissals {
            dismissed = recentDismissals
            defaults.set(dismissed.sorted(), forKey: Keys.dismissed)
        }

        guard allowed else { return }
        let deliveries = draft.deliveries.filter { $0.fire > .now }
        let todaysDelivery = past.first { $0.item.date == todayKey }
        replacePlan([todaysDelivery?.item].compactMap { $0 } + deliveries.map(\.item))
        await sync(deliveries, with: ownRequests, thumbnails: draft.localPhotos, recipes: recipeByPhoto,
                   calendar: calendar, revision: revision)
    }

    private func recoverDeliveries(pending: [UNNotificationRequest], delivered: [UNNotification], now: Date, cutoffKey: String) {
        var recovered = deliveries.filter { $0.key >= cutoffKey && $0.value.fire <= now }
        for request in pending {
            if let delivery = MemoryDelivery.read(request) {
                recovered[delivery.item.date] = delivery
            }
        }
        for notification in delivered where notification.request.identifier.hasPrefix(Self.requestPrefix) {
            if let delivery = MemoryDelivery.read(notification.request), delivery.item.date >= cutoffKey {
                recovered[delivery.item.date] = delivery
            }
        }
        if deliveries != recovered {
            deliveries = recovered
            save(deliveries, to: Keys.deliveries)
        }
    }

    private func sync(
        _ desired: [MemoryDelivery],
        with pending: [UNNotificationRequest],
        thumbnails: [String: URL],
        recipes: [String: PhotoRecipe],
        calendar: Calendar,
        revision: Int
    ) async {
        let wanted = Set(desired.map { Self.requestID(for: $0.item) })
        removePending(pending.compactMap { wanted.contains($0.identifier) ? nil : $0.identifier })
        let existing = Dictionary(pending.map { ($0.identifier, $0) }, uniquingKeysWith: { lhs, _ in lhs })

        for delivery in desired {
            guard revision == self.revision else { return }
            let item = delivery.item
            let identifier = Self.requestID(for: item)
            if let request = existing[identifier], delivery.matches(request) { continue }
            if let previous = deliveries[item.date], previous.fire <= .now { continue }

            var file: URL?
            if let photoID = item.photoID, let thumbnail = thumbnails[photoID] {
                file = await Self.thumbnailFile(source: thumbnail, recipe: recipes[photoID] ?? .default)
            }
            defer {
                if let file { try? FileManager.default.removeItem(at: file) }
            }

            guard revision == self.revision else { return }
            if let previous = deliveries[item.date], previous.fire <= .now { continue }
            guard delivery.fire > .now else {
                removePending([identifier])
                continue
            }

            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.threadIdentifier = "journey.memory"
            content.userInfo = ["memoryID": item.id, "memoryDelivery": (try? JSONEncoder().encode(delivery)) ?? Data()]
            content.relevanceScore = item.kind == .reminder ? 1 : 0.5
            if let file, let attachment = try? UNNotificationAttachment(identifier: "photo", url: file) {
                content.attachments = [attachment]
            }

            let components = calendar.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute], from: delivery.fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            do {
                try await notifications.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            } catch {
                guard revision == self.revision else { return }
                guard !content.attachments.isEmpty else {
                    removePending([identifier])
                    continue
                }
                content.attachments = []
                do {
                    try await notifications.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
                } catch {
                    removePending([identifier])
                    continue
                }
            }

            if !isEnabled {
                removePending([identifier])
                return
            }
            deliveries[item.date] = delivery
            save(deliveries, to: Keys.deliveries)
        }
    }

    private func removePending(_ identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        notifications.removePendingNotificationRequests(withIdentifiers: identifiers)
        let now = Date.now
        let removed = Set(identifiers)
        let remaining = deliveries.filter { $0.value.fire <= now || !removed.contains(Self.requestID(for: $0.value.item)) }
        if deliveries != remaining {
            deliveries = remaining
            save(deliveries, to: Keys.deliveries)
        }
    }

    private static func requestID(for item: MemoryItem) -> String {
        requestPrefix + item.date
    }

    private func replacePlan(_ items: [MemoryItem]) {
        guard items != plan else { return }
        plan = items
        save(items, to: Keys.plan)
    }

    private func save<T: Encodable>(_ value: T?, to key: String) {
        if let value, let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    private static func read<T: Decodable>(_ type: T.Type, from key: String, defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private nonisolated static func thumbnailFile(source: URL, recipe: PhotoRecipe) async -> URL? {
        guard source.isFileURL, FileManager.default.fileExists(atPath: source.path),
              (try? source.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) != true,
              let image = await PhotoProcessor.shared.render(url: source, recipe: recipe, limit: 480, allowHDR: false) else {
            return nil
        }
        return await Task.detached(priority: .utility) {
            let file = FileManager.default.temporaryDirectory.appending(path: "memory-\(UUID().uuidString).jpg")
            guard let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
                return nil
            }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                try? FileManager.default.removeItem(at: file)
                return nil
            }
            return file
        }.value
    }
}

// MARK: - Notification delegate

@MainActor
private final class MemoryNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    var onOpen: ((MemoryItem, MemoryDelivery?, String) -> Void)?

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let request = response.notification.request
        let identifier = request.identifier
        guard identifier.hasPrefix(MemoryCenter.requestPrefix) else { return }

        let delivery = MemoryDelivery.read(request)
        guard let item = delivery?.item ?? Self.legacyItem(from: request),
              identifier == MemoryCenter.requestPrefix + item.date else { return }
        await MainActor.run { onOpen?(item, delivery, identifier) }
    }

    private nonisolated static func legacyItem(from request: UNNotificationRequest) -> MemoryItem? {
        guard let id = request.content.userInfo["memoryID"] as? String else { return nil }
        let parts = id.split(separator: "#", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 5, let kind = MemoryItem.Kind(rawValue: parts[1]) else { return nil }
        return MemoryItem(date: parts[0], kind: kind, journeyID: parts[2],
                          dayID: parts[3].isEmpty ? nil : parts[3], photoID: parts[4].isEmpty ? nil : parts[4],
                          title: request.content.title, body: request.content.body)
    }
}
