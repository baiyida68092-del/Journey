import Photos
import SwiftUI
#if os(macOS)
import AppKit
#endif

struct JourneyShelf: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(MemoryCenter.self) private var memory
    @Environment(SystemPhotoLibrary.self) private var photos
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.openURL) private var openURL
    @State private var selectedYear: String = "all"
    @State private var reunion: JourneyReunion?
    @AppStorage("journey.home.reunionEnabled") private var reunionEnabled = true

    let onOpenJourney: (String, String?) -> Void
    var onOpenSpace: ((String, String?) -> Void)? = nil
    let onOpenReunion: (JourneyReunion) -> Void
    let onOpenAnniversary: (String?) -> Void
    let onOpenMap: () -> Void
    let onOpenAlbum: (JourneyAlbum) -> Void
    let onOpenSettings: () -> Void
    let onTour: (JourneyTourPage) -> Void
    @AppStorage("journey.tour.albums.seen") private var tourSeen = false
    let onImport: () -> Void
    let onOpenPending: () -> Void
    @Binding var replaying: Bool

    private var years: [String] {
        library.journeyYears
    }

    private var yearSegmentOptions: [DarkroomSegmentOption<String>] {
        [DarkroomSegmentOption(value: "all", title: "全部")] + years.map {
            DarkroomSegmentOption(value: $0, title: $0.isEmpty ? JourneyDay.keepsakes : $0)
        }
    }

    var body: some View {
        Group {
            if library.isLoading && library.journeys.isEmpty {
                ProgressView("正在读取本机旅程")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if library.journeys.isEmpty {
                firstJourney
            } else {
                #if os(macOS)
                JourneyCollectionView(
                    replaying: $replaying, reunion: visibleReunion, selectedYear: $selectedYear,
                    onOpenJourney: onOpenJourney, onOpenSpace: onOpenSpace, onOpenReunion: onOpenReunion,
                    onOpenAnniversary: onOpenAnniversary, onOpenMap: onOpenMap, onOpenAlbum: onOpenAlbum,
                    onOpenSettings: onOpenSettings, onTour: onTour,
                    onOpenPending: onOpenPending
                )
                #else
                GeometryReader { proxy in
                    let isWide = proxy.size.width >= 960
                    let gutter = Darkroom.LibraryPage.gutter(for: proxy.size.width)
                    let span = min(Darkroom.LibraryPage.maximumWidth, max(0, proxy.size.width - 2 * gutter))
                    let layout = JourneyHomeLayout(available: span)
                    let item = memory.featuredMemory.flatMap { library.journey(for: $0.journeyID) != nil ? $0 : nil }
                    let filtered = filteredJourneys
                    let spotlight = JourneySpotlightItem.curate(from: filtered, featuredMemoryJourneyID: memory.featuredMemory?.journeyID)
                    let singlePhoto = filtered.count == 1 && filtered.first?.photoCount == 1
                    let hasReviewRail = visibleReunion != nil
                        || library.readingMarks[library.lastOpenedJourneyID] != nil
                    ZStack {
                        Darkroom.theater.ignoresSafeArea()

                        ScrollView {
                            VStack(alignment: .leading, spacing: isWide ? 24 : 20) {
                                headerRow(compact: proxy.size.width < 710)

                                highlights(layout: layout, item: item, spotlight: spotlight)
                                if !isWide || singlePhoto {
                                    reunionCard
                                    resumeReadingCard
                                }

                                if !singlePhoto {
                                    timelineContent(
                                        journeys: filtered, compact: proxy.size.width < 640,
                                        reviewColumns: isWide && hasReviewRail ? (proxy.size.width >= 1066 ? 4 : 3) : 0
                                    )
                                }
                            }
                            .frame(maxWidth: Darkroom.LibraryPage.maximumWidth, alignment: .leading)
                            .padding(.horizontal, gutter)
                            .padding(.top, Darkroom.LibraryPage.topInset)
                            .padding(.bottom, 36)
                            .frame(maxWidth: .infinity)
                        }
                        .scrollIndicators(.never, axes: .vertical)
                    }
                }
                #endif
            }
        }
        .task(id: [library.photoIndexRevision, library.filterRevision, reunionEnabled ? 1 : 0]) {
            guard reunionEnabled, !library.showingExamples, library.personalJourneys.count > 1 else {
                reunion = nil
                return
            }
            try? await Task.sleep(for: .milliseconds(750))
            guard !Task.isCancelled else { return }
            let match = await JourneyReunion.find(in: library.personalJourneys, favorites: library.favorites,
                                                  reviews: library.photoReviews)
            if !Task.isCancelled { reunion = match }
        }
        .onChange(of: years) {
            if selectedYear != "all", !years.contains(selectedYear) { selectedYear = "all" }
        }
    }

    private func highlights(layout: JourneyHomeLayout, item: MemoryItem?,
                            spotlight: [JourneySpotlightItem]) -> some View {
        let cards = JourneyHomeCards(
            layout: layout, memory: item, onAlbum: onOpenAlbum, onMap: onOpenMap,
            onMemory: { memory.markOpened($0); onOpenJourney($0.journeyID, $0.dayID) },
            onAnniversary: { onOpenAnniversary(nil) }, onSettings: onOpenSettings
        )
        let replay = JourneyReplayShelf(items: spotlight, compact: layout.compactCover, height: layout.coverHeight,
                                        onOpen: onOpenJourney, onOpenSpace: onOpenSpace)
        let beside = layout.arrangement == .beside
        let stack = beside ? AnyLayout(HStackLayout(spacing: layout.gap))
                           : AnyLayout(VStackLayout(spacing: layout.gap))
        return stack {
            replay
            cards
        }
    }

    private var firstJourney: some View {
        let state: JourneyArrival = photos.requestingAccess ? .requesting : JourneyArrival.resolve(
            access: photos.authorization, pending: library.pending.count, indexing: photos.isIndexing,
            scanned: photos.scannedCount, unreadable: photos.progress.unavailable > 0 || photos.archiveLoadFailed
        )
        return JourneyWelcome(
            state: state, progress: photos.progress, canPreview: library.canShowExamples, isImporting: library.isImporting,
            connect: { Task { await photos.connect(using: library) } },
            choose: onImport, review: onOpenPending,
            settings: { JourneyPhotoAccess.openSettings(openURL) },
            retry: { Task { await photos.refresh(using: library) } },
            preview: { library.setShowingExamples(true) }, tour: onTour,
            openAlbum: library.pending.isEmpty && library.albumAssets.isEmpty ? nil : onOpenAlbum
        )
        .background(Darkroom.theater.ignoresSafeArea())
    }

    private func headerRow(compact: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                headerTitle
                Spacer(minLength: 12)
                headerControls(compact: compact).fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 12) {
                headerTitle
                headerControls(compact: compact).fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private var headerTitle: some View {
        HStack(spacing: 12) {
            Text(library.showingExamples ? "示例旅程" : "照片日记")
                .font(Darkroom.pageTitleFont())
                .tracking(-0.55)
                .fixedSize()
                .foregroundStyle(Darkroom.ink)
                .accessibilityAddTraits(.isHeader)
            if !tourSeen {
                Button("功能介绍", systemImage: "play.circle") { onTour(.journeys) }
                    .buttonStyle(DarkroomPressStyle())
                    .foregroundStyle(Darkroom.inkSecondary)
                    .accessibilityIdentifier("home-tour")
            }
        }
    }

    private var pendingButton: some View {
        Button(action: onOpenPending) {
            Label("待归类 \(library.pending.count)", systemImage: "tray.full")
                .monospacedDigit()
        }
        .buttonStyle(JourneyWelcomeActionStyle())
        .accessibilityLabel("待归类 \(library.pending.count) 张")
        .help("待归类")
    }

    @ViewBuilder
    private func headerControls(compact: Bool) -> some View {
        HStack(spacing: 10) {
            if library.showingExamples {
                Button("退出示例", systemImage: "chevron.backward") { library.setShowingExamples(false) }
                    .buttonStyle(JourneyWelcomeActionStyle(secondary: true))
            } else if !library.pending.isEmpty {
                pendingButton
            } else if photos.isIndexing, let fraction = photos.progress.fraction {
                ProgressView(value: fraction)
                    .progressViewStyle(.circular)
                    .controlSize(.small)
                    .accessibilityLabel("正在识别旅程")
                    .help("已检查 \(photos.progress.completed) 组，共 \(photos.progress.total) 组")
            } else if photos.progress.unavailable > 0 || photos.archiveLoadFailed {
                Button("部分照片未能读取", systemImage: "exclamationmark.icloud", action: onOpenSettings)
                    .help("在设置中重试")
            }
            if years.count > 1 {
                if years.count <= 3 && !compact {
                    yearControls
                } else {
                    Picker("拍摄年份", selection: $selectedYear) {
                        ForEach(yearSegmentOptions) { option in Text(option.title).tag(option.value) }
                    }
                    .pickerStyle(.menu)
                    .controlSize(.large)
                    .labelsHidden()
                }
            }
            if library.pending.isEmpty && !photos.isIndexing {
                Button(action: onImport) {
                    if compact {
                        Image(systemName: "plus").fontWeight(.semibold)
                    } else {
                        Label("导入照片", systemImage: "plus")
                    }
                }
                .buttonStyle(JourneyWelcomeActionStyle())
                .disabled(library.isImporting)
                .accessibilityLabel("导入照片")
                .help("导入照片 (⌘I)")
            }
        }
    }

    @Namespace private var yearFocus

    private var yearControls: some View {
        HStack(spacing: 2) {
            ForEach(yearSegmentOptions) { option in
                let active = selectedYear == option.value
                Button {
                    withAnimation(reduceMotion ? nil : .journalGlide) { selectedYear = option.value }
                } label: {
                    Text(option.title)
                        .font(Darkroom.font(13, .medium, monospacedDigits: true))
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background {
                            if active {
                                Capsule().fill(Darkroom.controlHover)
                                    .matchedGeometryEffect(id: "year", in: yearFocus)
                            }
                        }
                        .foregroundStyle(active ? .white : Darkroom.inkSecondary)
                        .contentShape(Capsule())
                }
                .buttonStyle(DarkroomPressStyle())
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Darkroom.void, in: Capsule())
        .overlay(Capsule(style: .circular).strokeBorder(.white.opacity(0.14), lineWidth: 1).allowsHitTesting(false))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("拍摄年份")
    }

    private var filteredJourneys: [Journey] {
        library.journeys.filter { selectedYear == "all" || selectedYear == $0.year }
    }

    private func timelineContent(
        journeys: [Journey], compact: Bool, reviewColumns: Int
    ) -> some View {
        let byYear = Dictionary(grouping: journeys, by: \.year)
        let groupedYears = byYear.keys.sorted(by: >)
        let spacing: CGFloat = compact ? 12 : 18
        let minimumWidth: CGFloat = compact ? 156 : 235
        let batchSize = 12

        return LazyVStack(alignment: .leading, spacing: spacing) {
            ForEach(groupedYears, id: \.self) { yr in
                if let list = byYear[yr] {
                    if selectedYear == "all" {
                        Text(yr.isEmpty ? JourneyDay.keepsakes : "\(yr)年")
                        .font(Darkroom.font(Darkroom.Typo.body, .semibold, monospacedDigits: true))
                        .foregroundStyle(Darkroom.inkSecondary)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, yr == groupedYears.first ? 4 : 20)
                    }

                    ForEach(Array(stride(from: 0, to: list.count, by: batchSize)), id: \.self) { start in
                        JourneyMasonryLayout(spacing: spacing, minimumCardWidth: minimumWidth, maximumColumns: 4) {
                            let range = start..<min(start + batchSize, list.count)
                            let hasReview = yr == groupedYears.first && start == 0 && reviewColumns > 0
                            let insertAt = min(reviewColumns - 1, range.count)
                            ForEach(range, id: \.self) { index in
                                if hasReview && index == insertAt {
                                    reviewRail
                                }
                                journeyCard(list[index], position: index, compact: compact)
                                    .id(list[index].id)
                            }
                            if hasReview && insertAt == range.count {
                                reviewRail
                            }
                        }
                    }
                }
            }
        }
    }

    private func journeyCard(_ journey: Journey, position: Int, compact: Bool) -> some View {
        let cover = library.coverPhoto(for: journey)
        let title = library.title(for: journey)
        let note = journey.days.lazy.compactMap { day in
            library.customNotes["\(journey.id):\(day.date)"]
        }.first(where: { !$0.isEmpty })
        let fixedDate = journey.dateCaption

        return JourneyTile(
            journeyID: journey.id,
            title: title,
            date: title == fixedDate ? "" : fixedDate,
            place: fixedDate.isEmpty ? nil : journey.cardLocation(cover: cover, title: title),
            note: note,
            coverPhoto: cover,
            hasSpatialCover: journey.hasSpatialCover,
            archiveFolder: library.archiveFolder,
            recipe: cover.map { library.recipe(for: $0.id) } ?? .default,
            allowHDR: library.hdrEnabled,
            position: position,
            compact: compact
        ) {
            let dayIndex = library.lastReadDayIndex(for: journey)
            let dayID = dayIndex > 0 && journey.days.indices.contains(dayIndex) ? journey.days[dayIndex].id : nil
            onOpenJourney(journey.id, dayID)
        }
    }

    // MARK: - Review Rail

    private let reviewShape = RoundedRectangle(cornerRadius: Darkroom.Radius.large, style: .continuous)

    private var visibleReunion: JourneyReunion? {
        guard reunionEnabled, let reunion,
              selectedYear == "all" || (!selectedYear.isEmpty && reunion.later.dayID.hasPrefix(selectedYear))
        else { return nil }
        return reunion
    }

    @ViewBuilder private var reunionCard: some View {
        if let reunion = visibleReunion {
            JourneyReunionCard(pair: reunion) { onOpenReunion(reunion) }
                .contextMenu {
                    Button("在主页隐藏重逢", systemImage: "eye.slash") { reunionEnabled = false }
                }
                .accessibilityAction(named: "在主页隐藏重逢") { reunionEnabled = false }
        }
    }

    private var reviewRail: some View {
        VStack(alignment: .leading, spacing: 14) {
            reunionCard
            resumeReadingCard
        }
    }

    @ViewBuilder private var resumeReadingCard: some View {
        if library.readingMarks[library.lastOpenedJourneyID] != nil,
           let journey = library.journeys.first(where: { $0.id == library.lastOpenedJourneyID }) {
            let dayIndex = library.lastReadDayIndex(for: journey)
            let day = journey.days.indices.contains(dayIndex) ? journey.days[dayIndex] : nil
            let cover = library.coverPhoto(for: journey)
            let title = library.title(for: journey)
            let place = day.flatMap { Journey.displayPlace($0.place) }.flatMap { title.contains($0) ? nil : $0 }

            Button {
                onOpenJourney(journey.id, day?.id)
            } label: {
                HStack(spacing: 12) {
                    JourneyImage(
                        source: cover?.imageSource(archiveFolder: library.archiveFolder),
                        limit: 240,
                        recipe: cover.map { library.recipe(for: $0.id) } ?? .default
                    )
                    .frame(width: 64, height: 67)
                    .clipShape(.rect(cornerRadius: Darkroom.Radius.concentric(outer: Darkroom.Radius.medium, inset: 8)))

                    VStack(alignment: .leading, spacing: 4) {
                        Text("继续翻阅")
                            .font(.system(size: Darkroom.Typo.caption, weight: .semibold))
                            .foregroundStyle(Darkroom.amber)
                        Text(title)
                            .font(Darkroom.cardTitleFont())
                            .foregroundStyle(Darkroom.ink)
                            .lineLimit(1)
                        if journey.days.count > 1 {
                            Text("第 \(dayIndex + 1) 天，共 \(journey.days.count) 天")
                                .font(.system(size: Darkroom.Typo.caption).monospacedDigit())
                                .foregroundStyle(Darkroom.inkSecondary)
                                .lineLimit(1)
                            ProgressView(value: Double(dayIndex + 1), total: Double(journey.days.count))
                                .progressViewStyle(.linear)
                                .controlSize(.small)
                                .tint(Darkroom.amber)
                                .accessibilityHidden(true)
                        } else if let date = day?.captureDate {
                            Text(place ?? EditorialDate.monthDay(date))
                                .font(.system(size: Darkroom.Typo.caption).monospacedDigit())
                                .foregroundStyle(Darkroom.inkSecondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "chevron.right")
                        .font(.system(size: Darkroom.Typo.caption, weight: .semibold))
                        .foregroundStyle(Darkroom.inkSecondary)
                        .accessibilityHidden(true)
                }
                .padding(10)
                .modifier(JourneyLiquidCard(cornerRadius: Darkroom.Radius.large, luminous: true))
                .contentShape(reviewShape)
            }
            .buttonStyle(DarkroomPressStyle(scale: reduceMotion ? 1 : 0.985))
            .accessibilityIdentifier("home-resume-card")
        }
    }

}

private struct JourneyTile: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let journeyID: String
    let title: String
    let date: String
    let place: String?
    let note: String?
    let coverPhoto: JourneyPhoto?
    let hasSpatialCover: Bool
    let archiveFolder: URL?
    let recipe: PhotoRecipe
    let allowHDR: Bool
    let position: Int
    let compact: Bool
    let onTap: () -> Void

    @State private var isHovered = false

    private var coverAspect: Double {
        let native = coverPhoto?.aspectRatio ?? 1.5
        if native < 1.05 { return max(0.79, native) }
        if native > 1.85 { return 1.60 }
        let rhythm = [1.40, 1.12, 1.52, 1.28]
        return rhythm[position % rhythm.count]
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Darkroom.Radius.large, style: .continuous)
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear
                .aspectRatio(coverAspect, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if hasSpatialCover {
                        SpatialCoverBadge()
                            .padding(9)
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(title)
                        .font(Darkroom.font(
                            compact ? Darkroom.Typo.body : Darkroom.Typo.title, .semibold
                        ))
                        .foregroundStyle(Darkroom.ink)
                        .lineLimit(2)
                        .lineSpacing(2)
                    if !date.isEmpty || place != nil {
                        metadata
                    }
                    if let note {
                        Text(note)
                            .font(Darkroom.font(Darkroom.Typo.caption))
                            .foregroundStyle(Radix.whiteA(9))
                            .lineLimit(1)
                            .padding(.top, 3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, compact ? 12 : 15)
                .padding(.top, 2)
                .padding(.bottom, compact ? 12 : 15)
            }
            .background {
                JourneyCoverArtwork(
                    source: coverPhoto?.imageSource(archiveFolder: archiveFolder),
                    recipe: recipe,
                    aspect: coverAspect,
                    allowHDR: allowHDR,
                    limit: compact ? 540 : 840
                )
                .scaleEffect(isHovered && !reduceMotion ? 1.038 : 1, anchor: .bottom)
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    isHovered ? AnyShapeStyle(Darkroom.Luminous.specularRim) : AnyShapeStyle(Darkroom.hairline),
                    lineWidth: isHovered ? 0.85 : Darkroom.hairlineWidth
                )
                .allowsHitTesting(false)
            }
            .contentShape(shape)
        }
        .buttonStyle(DarkroomPressStyle(scale: 0.987))
        .onHover { inside in
            withAnimation(reduceMotion ? nil : .journalGlide) { isHovered = inside }
        }
        .accessibilityIdentifier("journey-card-\(journeyID)")
    }

    private var metadata: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                dateLabel.fixedSize()
                if let place { placeLabel(place).fixedSize() }
            }
            VStack(alignment: .leading, spacing: 4) {
                dateLabel
                if let place { placeLabel(place) }
            }
        }
        .font(Darkroom.font(Darkroom.Typo.caption))
        .foregroundStyle(Radix.whiteA(9))
    }

    @ViewBuilder
    private var dateLabel: some View {
        if !date.isEmpty {
            Text(date)
                .font(Darkroom.font(Darkroom.Typo.caption, .medium, monospacedDigits: true))
                .foregroundStyle(Radix.whiteA(10))
        }
    }

    private func placeLabel(_ place: String) -> some View {
        Label(place, systemImage: "mappin")
            .lineLimit(1)
    }
}

// MARK: - On This Day ("往年今日")

struct AnniversaryView: View {
    @Environment(JourneyLibrary.self) private var library
    @State private var selectedMonthDay: String

    let onOpenJourney: (String, String?) -> Void

    init(initialMonthDay: String?, onOpenJourney: @escaping (String, String?) -> Void) {
        self.onOpenJourney = onOpenJourney
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd"
        _selectedMonthDay = State(initialValue: initialMonthDay ?? formatter.string(from: .now))
    }

    var body: some View {
        let today = library.todayMonthDay()
        let exact = library.recallEntries(for: selectedMonthDay)
        let nearest = library.nearestRecallMonthDay(to: selectedMonthDay)
        let visibleMonthDay = exact.isEmpty ? (nearest ?? selectedMonthDay) : selectedMonthDay
        let entries = visibleMonthDay == selectedMonthDay ? exact : library.recallEntries(for: visibleMonthDay)
        let options = Array(Set([today] + library.availableRecallMonthDays())).sorted()

        ZStack {
            Darkroom.void.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(alignment: .center, spacing: 14) {
                        Text(EditorialDate.calendarMD(visibleMonthDay))
                            .font(Darkroom.pageTitleFont())
                            .foregroundStyle(Darkroom.ink)
                            .accessibilityAddTraits(.isHeader)

                        Spacer()

                        Menu {
                            ForEach(options, id: \.self) { md in
                                Button {
                                    selectedMonthDay = md
                                } label: {
                                    HStack {
                                        Text(md == today ? "今天" : EditorialDate.calendarMD(md))
                                        if md == selectedMonthDay {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "calendar")
                                    .font(.system(size: Darkroom.Typo.caption, weight: .semibold))
                                    .foregroundStyle(Darkroom.amber)
                                Text(EditorialDate.calendarMD(selectedMonthDay))
                                    .font(.system(size: Darkroom.Typo.caption, weight: .medium))
                                    .foregroundStyle(Darkroom.ink)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: Darkroom.Typo.caption, weight: .semibold))
                                    .foregroundStyle(Darkroom.inkSecondary)
                            }
                            .padding(.horizontal, 13)
                            .frame(height: 32)
                            .background(Darkroom.control, in: Capsule())
                            .overlay(Capsule().strokeBorder(Darkroom.hairline, lineWidth: Darkroom.hairlineWidth))
                        }
                        .buttonStyle(.plain)
                    }

                    if entries.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "calendar.badge.clock")
                                .font(.system(size: Darkroom.Typo.display, weight: .light))
                                .foregroundStyle(Darkroom.inkMuted)
                            Text("\(EditorialDate.calendarMD(selectedMonthDay)) 还没有往年照片")
                                .font(.system(size: Darkroom.Typo.title, weight: .semibold))
                                .foregroundStyle(Darkroom.ink)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 56)
                    } else {
                        ForEach(entries) { entry in
                            memorySection(entry)
                        }
                    }
                }
                .frame(maxWidth: 1340, alignment: .leading)
                .padding(.horizontal, 36)
                .padding(.top, 22)
                .padding(.bottom, 64)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func memorySection(_ entry: RecallEntry) -> some View {
        let jName = library.title(for: entry.journey)
        let location = entry.journey.displayRegion.isEmpty ? entry.day.place : entry.journey.displayRegion
        let locLabel = Journey.displayPlace(location).flatMap { jName.contains($0) ? nil : $0 }
        let contexts = entry.day.photos.map {
            PhotoContext(photo: $0, journeyID: entry.journey.id, journeyName: jName, day: entry.day.date, place: entry.day.place)
        }

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(EditorialDate.join([EditorialDate.fullChinese(entry.day.date), locLabel]))
                        .font(.system(size: Darkroom.Typo.caption, weight: .medium).monospacedDigit())
                        .foregroundStyle(Darkroom.inkSecondary)
                    Text(jName)
                        .font(Darkroom.sectionTitleFont())
                        .foregroundStyle(Darkroom.ink)
                }
                Spacer()
                DarkroomCapsuleButton(title: "打开所属旅程", trailingSymbol: "chevron.right", prominence: .standard) {
                    onOpenJourney(entry.journey.id, entry.day.id)
                }
            }

            if entry.day.photos.count >= 5 {
                let lead = Array(entry.day.photos.prefix(2))
                let rest = Array(entry.day.photos.dropFirst(2))
                HStack(spacing: 12) {
                    ForEach(Array(lead.enumerated()), id: \.element.id) { idx, photo in
                        recallPhotoButton(photo, contexts: contexts, index: idx, aspect: 1.48, limit: 960)
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 10)], spacing: 10) {
                    ForEach(Array(rest.enumerated()), id: \.element.id) { offset, photo in
                        recallPhotoButton(photo, contexts: contexts, index: offset + 2, aspect: 1.38, limit: 520)
                    }
                }
            } else {
                let cols = min(max(1, entry.day.photos.count), 3)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: cols), spacing: 12) {
                    ForEach(Array(entry.day.photos.enumerated()), id: \.element.id) { idx, photo in
                        recallPhotoButton(photo, contexts: contexts, index: idx, aspect: 1.42, limit: 840)
                    }
                }
            }
        }
        .padding(20)
        .background(Darkroom.surface.opacity(0.90), in: RoundedRectangle(cornerRadius: Darkroom.Radius.large, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Darkroom.Radius.large, style: .continuous).strokeBorder(Darkroom.hairline, lineWidth: Darkroom.hairlineWidth))
    }

    private func recallPhotoButton(
        _ photo: JourneyPhoto,
        contexts: [PhotoContext],
        index: Int,
        aspect: Double,
        limit: Int
    ) -> some View {
        Button {
            withAnimation(.spring(duration: 0.30, bounce: 0.08)) {
                library.openViewer(PhotoSelection(sequence: contexts, index: index))
            }
        } label: {
            JourneyImage(
                source: photo.imageSource(archiveFolder: library.archiveFolder),
                limit: limit,
                recipe: library.recipe(for: photo.id)
            )
            .aspectRatio(aspect, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Darkroom.Radius.medium, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Darkroom.Radius.medium, style: .continuous).strokeBorder(Darkroom.hairline, lineWidth: Darkroom.hairlineWidth))
        }
        .buttonStyle(DarkroomPressStyle(scale: 0.985))
        .accessibilityLabel("打开\(photo.name)")
    }
}

// MARK: - Command Search Sheet (⌘K, PRD V0.6 empty-query recovery & instant focus)

struct CommandSearchSheet: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    #if os(macOS)
    @FocusState private var queryFocused: Bool
    #else
    @State private var searchPresented = false
    #endif
    @State private var query = ""

    let onOpenJourney: (String, String?) -> Void
    let onOpenPhoto: (PhotoSelection) -> Void
    let onOpenCatalog: (String) -> Void

    private struct SearchRequest: Equatable {
        let id: UUID
        let query: String
    }

    @State private var result: JourneySearchIndex.Results?
    @State private var completed: SearchRequest?
    @State private var submitted: SearchRequest?

    private var suggestedQueries: [String] { library.catalog.searchIndex.suggestions }
    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var request: SearchRequest { SearchRequest(id: library.catalog.id, query: trimmed) }

    var body: some View {
        #if os(macOS)
        searchContent
            .task(id: request) { await find(request) }
            .onAppear { queryFocused = true }
            .frame(width: 572, height: 494)
            .background(EditionInk.paper.ignoresSafeArea())
            .onExitCommand { dismiss() }
        #else
        NavigationStack {
            searchContent
                .task(id: request) { await find(request) }
                .navigationTitle("搜索")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭", role: .cancel) { dismiss() }
                            .keyboardShortcut(.cancelAction)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("在照片库中查看", systemImage: "square.grid.2x2") {
                            onOpenCatalog(trimmed)
                        }
                    }
                }
        }
        #endif
    }

    private var searchContent: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .medium))
                    .foregroundStyle(EditionInk.soft).accessibilityHidden(true)
                TextField("旅程、地点、手记或照片", text: $query)
                    .font(.system(size: 18)).textFieldStyle(.plain)
                    .tint(EditionInk.vermilion).focused($queryFocused)
                    .onSubmit(openFirstResult)
                    .accessibilityLabel("全局搜索")
                if !query.isEmpty {
                    Button("清空", systemImage: "xmark.circle.fill") { query = ""; queryFocused = true }
                        .labelStyle(.iconOnly).buttonStyle(EditionButton(kind: .tool)).help("清空搜索")
                }
                Button("浏览图库", systemImage: "square.grid.2x2") { onOpenCatalog(trimmed) }
                    .buttonStyle(EditionButton(small: true)).help("在照片库中查看")
                Button("关闭", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly).buttonStyle(EditionButton(kind: .tool))
                    .keyboardShortcut(.cancelAction).help("关闭 (Esc)")
            }
            .padding(.leading, 22).padding(.trailing, 13)
            .padding(.vertical, 17)
            EditionRule().padding(.bottom, 11)
            if trimmed.isEmpty && !suggestedQueries.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(suggestedQueries.prefix(4), id: \.self) { suggestion in
                            Button(suggestion) { query = suggestion }
                                .buttonStyle(EditionButton(small: true))
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 10)
                }
            }
            searchResults
        }
        #else
        searchResults
            .searchable(text: $query, isPresented: $searchPresented, prompt: "旅程、地点、手记或照片")
            .searchSuggestions {
                if trimmed.isEmpty {
                    ForEach(suggestedQueries, id: \.self) { suggestion in
                        Text(suggestion).searchCompletion(suggestion)
                    }
                }
            }
            .onSubmit(of: .search, openFirstResult)
            .task {
                await Task.yield()
                searchPresented = true
            }
        #endif
    }

    @ViewBuilder
    private func resultList<Rows: View>(@ViewBuilder rows: () -> Rows) -> some View {
        #if os(macOS)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) { rows() }
                .padding(.horizontal, 22).padding(.bottom, 20)
        }
        #else
        List { rows() }.listStyle(.plain)
        #endif
    }

    @ViewBuilder
    private var searchResults: some View {
        if let result, completed == request {
            if result.isEmpty {
                Group {
                    #if os(macOS)
                    VStack(spacing: 12) {
                        Image(systemName: "magnifyingglass").font(.system(size: 26, weight: .light))
                        Text(trimmed.isEmpty ? "还没有可搜索的旅途" : "没找到相关的照片或旅途")
                            .font(.system(size: 16, weight: .medium))
                        if !trimmed.isEmpty {
                            Button("清空搜索") { query = ""; queryFocused = true }
                                .buttonStyle(EditionButton(small: true))
                        }
                    }
                    #else
                    if trimmed.isEmpty {
                        ContentUnavailableView("没有可搜索的旅程", systemImage: "magnifyingglass")
                    } else {
                        ContentUnavailableView.search(text: trimmed)
                    }
                    #endif
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                resultList {
                    if !result.journeys.isEmpty {
                        Section {
                            ForEach(result.journeys) { journey in
                                resultRow(
                                    photo: library.coverPhoto(for: journey),
                                    title: library.title(for: journey),
                                    subtitle: journey.dotDateCaption
                                ) { onOpenJourney(journey.id, nil) }
                            }
                        } header: {
                            if !trimmed.isEmpty { Text("旅程") }
                        }
                    }

                    if !result.days.isEmpty {
                        Section("拍摄日与地点") {
                            ForEach(result.days) { item in
                                let day = item.day
                                let place = Journey.displayPlace(day.place)
                                resultRow(
                                    photo: day.photos.first,
                                    title: place ?? (day.title.isEmpty ? EditorialDate.monthDay(day.date) : day.title),
                                    subtitle: EditorialDate.join([library.title(for: item.journey), EditorialDate.monthDay(day.date)])
                                ) { onOpenJourney(item.journey.id, day.id) }
                            }
                        }
                    }

                    if !result.photos.isEmpty {
                        Section("照片") {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 5)], spacing: 5) {
                                ForEach(result.photos.enumerated(), id: \.element.id) { index, context in
                                    Button { onOpenPhoto(PhotoSelection(sequence: result.photos, index: index)) } label: {
                                        JourneyImage(
                                            source: context.photo.imageSource(archiveFolder: library.archiveFolder),
                                            limit: 256, recipe: library.recipe(for: context.id), fadeOnLoad: true
                                        )
                                        .aspectRatio(1, contentMode: .fit)
                                        .clipShape(.rect(cornerRadius: Darkroom.Radius.small))
                                    }
                                    .buttonStyle(DarkroomPressStyle())
                                    .accessibilityLabel(context.photo.name)
                                    .help(context.photo.name)
                                }
                            }
                        }
                    }
                }
            }
        } else {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { ProgressView().controlSize(.small) }
        }
    }

    private func find(_ key: SearchRequest) async {
        let catalog = library.catalog
        guard catalog.id == key.id else { return }
        if submitted != key { submitted = nil }
        if !key.query.isEmpty, submitted == nil {
            try? await Task.sleep(for: .milliseconds(80))
        }
        guard !Task.isCancelled,
              let matches = await catalog.searchIndex.search(key.query, in: catalog),
              !Task.isCancelled, request == key else { return }
        result = matches
        completed = key
        if submitted == key {
            submitted = nil
            openFirstResult()
        }
    }

    private func openFirstResult() {
        guard completed == request, let result else {
            submitted = request
            return
        }
        if let journey = result.journeys.first {
            onOpenJourney(journey.id, nil)
        } else if let item = result.days.first {
            onOpenJourney(item.journey.id, item.day.id)
        } else if !result.photos.isEmpty {
            onOpenPhoto(PhotoSelection(sequence: result.photos, index: 0))
        }
    }

    private func resultRow(photo: JourneyPhoto?, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                JourneyImage(source: photo?.imageSource(archiveFolder: library.archiveFolder), limit: 160,
                             recipe: photo.map { library.recipe(for: $0.id) } ?? .default)
                    .frame(width: 52, height: 38)
                    .clipShape(.rect(cornerRadius: Darkroom.Radius.small))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 14, weight: .medium))
                    if !subtitle.isEmpty {
                        Text(subtitle).font(Darkroom.font(Darkroom.Typo.caption)).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(Darkroom.font(Darkroom.Typo.caption))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
