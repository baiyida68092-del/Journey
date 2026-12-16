#if os(macOS)
import Photos
import SwiftUI

struct JourneyCollectionView: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(MemoryCenter.self) private var memory
    @Environment(SystemPhotoLibrary.self) private var photos
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("journey.collection.list") private var list = false
    @AppStorage("journey.collection.stacks") private var stacks = false
    private enum Format { case cover, stack, list }
    private var format: Binding<Format> {
        Binding(get: { list ? .list : (stacks ? .stack : .cover) }, set: { choice in
            list = choice == .list
            if !list { stacks = choice == .stack }
        })
    }
    @AppStorage("journey.collection.ascending") private var ascending = false
    @AppStorage("journey.home.reunionEnabled") private var reunionEnabled = true
    @State private var bookmarksOnly = false
    @State private var editing: Journey?
    @State private var naming: Journey?
    @State private var showingDisplay = false
    @Binding var replaying: Bool
    @State private var afterReplay: (() -> Void)?
    @State private var previousID: String?
    @State private var appeared = false
    @Namespace private var underline

    let reunion: JourneyReunion?
    @Binding var selectedYear: String
    let onOpenJourney: (String, String?) -> Void
    let onOpenSpace: ((String, String?) -> Void)?
    let onOpenReunion: (JourneyReunion) -> Void
    let onOpenAnniversary: (String?) -> Void
    let onOpenMap: () -> Void
    let onOpenAlbum: (JourneyAlbum) -> Void
    let onOpenSettings: () -> Void
    let onTour: (JourneyTourPage) -> Void
    let onOpenPending: () -> Void

    private var selection: [Journey] {
        guard library.journeys.count > 1 else { return library.journeys }
        let filtered = library.journeys.filter { trip in
            (selectedYear == "all" || trip.year == selectedYear) &&
            (!bookmarksOnly || library.bookmarkedJourneys.contains(trip.id))
        }
        return ascending ? filtered.reversed() : filtered
    }

    private var spotlight: [JourneySpotlightItem] {
        JourneySpotlightItem.curate(from: library.journeys, featuredMemoryJourneyID: memory.featuredMemory?.journeyID)
    }

    private var resume: Journey? {
        guard library.readingMarks[library.lastOpenedJourneyID] != nil else { return nil }
        return library.journey(for: library.lastOpenedJourneyID)
    }

    var body: some View {
        GeometryReader { proxy in
            let posters = !stacks || library.journeys.count == 1
            let layout = EditionLayout(window: proxy.size.width, posters: posters)
            let books = selection
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    masthead(layout)
                        .padding(.bottom, layout.stacked ? 28 : 42)

                    if library.journeys.count > 1 {
                        controls(narrow: layout.width < 530)
                            .padding(.bottom, 21)
                    }
                    if books.isEmpty {
                        empty
                    } else {
                        let single = library.journeys.count == 1 && layout.width >= 680
                        let rows = list && library.journeys.count > 1
                        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: layout.gap),
                                            count: rows || single ? 1 : layout.columns)
                        LazyVGrid(columns: columns, alignment: .leading, spacing: rows ? 0 : (posters ? 24 : 36)) {
                            ForEach(books) { trip in
                                JourneyBookView(trip: trip, height: posters ? layout.plateHeight : layout.bookWidth * 0.87,
                                                list: rows, posters: posters && !rows,
                                                soloWidth: single ? layout.width : nil,
                                                open: onOpenJourney, space: onOpenSpace,
                                                write: { editing = trip }, rename: { naming = trip })
                            }
                        }
                        .animation(reduced ? nil : .smooth(duration: 0.32), value: list)
                        .animation(reduced ? nil : .smooth(duration: 0.3), value: ascending)
                    }
                }
                .frame(width: layout.width, alignment: .leading)
                .padding(.top, layout.stacked ? 20 : 36)
                .padding(.bottom, 48)
                .frame(maxWidth: .infinity)
                .onAppear {
                    withAnimation(reduced ? nil : .easeOut(duration: 0.38)) { appeared = true }
                }
            }
        }
        .background(EditionInk.paper.ignoresSafeArea())
        .foregroundStyle(EditionInk.text)
        .tint(EditionInk.text)
        .sheet(item: $naming) { trip in
            JourneyTitleEditor(trip: trip)
        }
        .sheet(item: $editing) { trip in
            InscriptionEditor(id: trip.id, title: library.title(for: trip), existing: library.inscriptions[trip.id] ?? "")
        }
        .sheet(isPresented: $replaying, onDismiss: {
            let complete = afterReplay
            afterReplay = nil
            complete?()
        }) { replaySheet.preferredColorScheme(.dark) }
    }

    private func masthead(_ layout: EditionLayout) -> some View {
        let stack = layout.stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
                                   : AnyLayout(HStackLayout(alignment: .center, spacing: 0))
        return stack {
            brand(layout)
                .frame(width: layout.stacked ? layout.width : layout.brandWidth, alignment: .leading)
            JourneySubjectCards(layout: layout, map: onOpenMap, album: onOpenAlbum)
        }
    }

    private func brand(_ layout: EditionLayout) -> some View {
        let size = layout.stacked ? min(54, layout.width * 0.126) : min(55, layout.brandWidth * 0.155)
        let stack = layout.stacked ? AnyLayout(HStackLayout(alignment: .center, spacing: 10))
                                   : AnyLayout(VStackLayout(alignment: .leading, spacing: 11))
        return stack {
            HStack(alignment: .top, spacing: 5) {
                Text(verbatim: "Journey")
                    .font(.system(size: size, weight: .bold, design: .serif))
                    .tracking(-size * 0.041)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .accessibilityAddTraits(.isHeader)
                SunImprint()
                    .fill(EditionInk.vermilion)
                    .frame(width: size * 0.41, height: size * 0.41)
                    .padding(.top, size * 0.11)
                    .rotationEffect(.degrees(appeared || reduced ? 0 : -52))
                    .accessibilityHidden(true)
            }
            if layout.stacked { Spacer(minLength: 0) }
            HStack(spacing: 18) {
                Button("体验入画", systemImage: "cursorarrow.rays") { onTour(.space) }
                    .accessibilityIdentifier("home-try-space")
                    .help("悬停 2.5 秒，走进点云")
                nextAction
            }
            .buttonStyle(DarkroomPressStyle())
            .labelStyle(.titleAndIcon)
            .font(EditionMetrics.label)
            .foregroundStyle(EditionInk.soft)
            .lineLimit(1)
            .padding(.trailing, layout.stacked ? 0 : 18)
        }
    }

    /// Only one contextual action competes with the introduction to spatial photos.
    @ViewBuilder private var nextAction: some View {
        if library.showingExamples {
            Button("退出示例") { library.setShowingExamples(false) }
                .accessibilityIdentifier("collection-exit-demo")
        } else if photos.isIndexing {
            Text(photos.progress.total > 0 ? "整理中 \(photos.progress.completed)/\(photos.progress.total)" : "正在整理")
                .monospacedDigit()
        } else if !library.pending.isEmpty {
            Button("待归类 \(library.pending.count)", systemImage: "tray.full", action: onOpenPending)
        } else if photos.progress.unavailable > 0 || photos.archiveLoadFailed {
            Button("部分照片未能读取", systemImage: "exclamationmark.icloud", action: onOpenSettings)
        } else if photos.authorization == .limited {
            Button("管理照片权限", systemImage: "photo.badge.checkmark", action: onOpenSettings)
        } else if let trip = resume, library.journeys.count > 1 {
            Button("继续翻阅", systemImage: "book") {
                let index = library.lastReadDayIndex(for: trip)
                onOpenJourney(trip.id, trip.days.indices.contains(index) ? trip.days[index].id : nil)
            }
            .help("继续翻阅《\(library.title(for: trip))》")
            .accessibilityValue(library.title(for: trip))
            .accessibilityIdentifier("home-resume-card")
        }
    }

    private func controls(narrow: Bool) -> some View {
        HStack(spacing: narrow ? 12 : 24) {
            filterTab(false, title: narrow ? "全部" : "全部旅途")
            filterTab(true, title: "书签")
            Spacer(minLength: 0)
            if selectedYear != "all" {
                Button {
                    selectedYear = "all"
                } label: {
                    HStack(spacing: 6) {
                        Text(selectedYear.isEmpty ? JourneyDay.keepsakes : selectedYear)
                        Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                    }
                }
                .buttonStyle(EditionButton(small: true))
                .help("清除年份筛选").accessibilityLabel("清除年份筛选")
            }
            Button("显示方式", systemImage: "slider.horizontal.3") { showingDisplay.toggle() }
                .labelStyle(.iconOnly)
                .buttonStyle(EditionButton(kind: .tool))
                .help("显示方式、年份与排序")
                .accessibilityIdentifier("collection-display")
                .popover(isPresented: $showingDisplay, arrowEdge: .bottom) {
                    displayOptions
                }
        }
        .frame(height: 40)
        .background(alignment: .bottom) { EditionRule() }
    }

    private var displayOptions: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("显示方式").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("\(library.journeys.count) 册 · \(library.journeys.reduce(0) { $0 + $1.photoCount }) 张")
                    .font(.caption.monospacedDigit()).foregroundStyle(EditionInk.soft)
            }
            HStack {
                Text("布局")
                Spacer()
                EditionChoices(title: "布局", options: [.init(value: Format.cover, title: "封面"),
                                                    .init(value: .stack, title: "叠片"),
                                                    .init(value: .list, title: "列表")], selection: format, compact: true)
            }
            HStack {
                Text("顺序")
                Spacer()
                EditionChoices(title: "顺序", options: [.init(value: false, title: "最近在前"),
                                                    .init(value: true, title: "最早在前")], selection: $ascending, compact: true)
            }
            if library.journeyYears.count > 1 {
                EditionRule()
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 6)], spacing: 5) {
                        ForEach(["all"] + library.journeyYears, id: \.self) { year in
                            let label = year == "all" ? "全部年份" : (year.isEmpty ? JourneyDay.keepsakes : year)
                            Button {
                                selectedYear = year
                                showingDisplay = false
                            } label: {
                                Text(label).frame(maxWidth: .infinity).minimumScaleFactor(0.82)
                            }
                            .buttonStyle(EditionButton(kind: year == selectedYear ? .ink : .quiet, small: true))
                            .accessibilityAddTraits(year == selectedYear ? .isSelected : [])
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(137, 35 * ceil(CGFloat(library.journeyYears.count + 1) / 3)))
                .accessibilityIdentifier("book-year")
            }
        }
        .font(EditionMetrics.label)
        .foregroundStyle(EditionInk.text)
        .frame(width: 242)
        .padding(18)
    }

    private func filterTab(_ saved: Bool, title: String) -> some View {
        let selected = bookmarksOnly == saved
        return Button {
            withAnimation(reduced ? nil : .smooth(duration: 0.24)) { bookmarksOnly = saved }
        } label: {
            Text(title)
                .font(.system(size: 16, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? EditionInk.text : EditionInk.soft)
                .frame(height: 39)
                .overlay(alignment: .bottom) {
                    if selected {
                        Rectangle().fill(EditionInk.text).frame(height: 2)
                            .matchedGeometryEffect(id: "section", in: underline)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(saved ? "collection-bookmarks" : "collection-all")
    }

    private var empty: some View {
        VStack(spacing: 16) {
            Image(systemName: "bookmark").font(.system(size: 27, weight: .light))
            Text(selectedYear == "all" ? "点一下旅途旁的书签，就能在这里重读。" : "这一年还没有加书签的旅途。")
                .foregroundStyle(EditionInk.soft)
            Button("查看全部旅途") { bookmarksOnly = false; selectedYear = "all" }
                .buttonStyle(EditionButton(kind: .ink))
        }
        .frame(maxWidth: .infinity).padding(.top, 55)
    }

    private func finishReplay(_ action: @escaping () -> Void) {
        afterReplay = action
        replaying = false
    }

    private var replaySheet: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("时光回顾").font(.title2.bold())
                Spacer()
                Button("关闭", systemImage: "xmark") { replaying = false }
                    .labelStyle(.iconOnly).buttonStyle(EditionButton(kind: .tool)).keyboardShortcut(.cancelAction)
            }
            JourneyReplayShelf(items: spotlight, compact: false, height: 322, onOpen: { id, day in
                if let item = memory.featuredMemory, item.journeyID == id { memory.markOpened(item) }
                finishReplay { onOpenJourney(id, day) }
            }, onOpenSpace: { id, photo in finishReplay { onOpenSpace?(id, photo) } })
            if let reunion {
                JourneyReunionCard(pair: reunion) { finishReplay { onOpenReunion(reunion) } }
                    .contextMenu {
                        Button("隐藏重逢", systemImage: "eye.slash") { reunionEnabled = false }
                    }
            }
            HStack(spacing: 16) {
                Button("随机一张", systemImage: "shuffle") { finishReplay(surprise) }
                if library.journeyYears.contains(where: { !$0.isEmpty }) {
                    Button("往年今日", systemImage: "clock.arrow.circlepath") {
                        finishReplay { onOpenAnniversary(nil) }
                    }
                }
                Spacer()
                Button("回忆提醒", systemImage: "bell") { finishReplay(onOpenSettings) }
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(minWidth: 480, idealWidth: 760, maxWidth: 820)
        .background(Darkroom.theater)
        .onChange(of: library.activeViewer != nil) { _, active in if active { replaying = false } }
    }

    private func surprise() {
        guard let pick = JourneySurprise.pick(in: library.catalog, reviews: library.photoReviews, previousID: previousID),
              let id = pick.journeyID, let trip = library.journey(for: id) else {
            library.showToast("没有可回顾的照片，已跳过标为「略过」的照片")
            return
        }
        let sequence = library.photoContexts(for: trip).filter { library.photoReviews[$0.id]?.decision != .skipped }
        guard let index = sequence.firstIndex(where: { $0.id == pick.id }) else { return }
        previousID = pick.id
        library.openViewer(PhotoSelection(sequence: sequence, index: index))
    }
}

struct SunImprint: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for i in 0..<12 {
            let spoke = CGRect(x: -rect.width * 0.053, y: -rect.height / 2, width: rect.width * 0.106, height: rect.height * 0.37)
            path.addRect(spoke, transform: CGAffineTransform(translationX: rect.midX, y: rect.midY)
                .rotated(by: .pi / 6 * CGFloat(i)))
        }
        return path
    }
}

private struct InscriptionEditor: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @FocusState private var focused: Bool
    let id: String
    let title: String

    init(id: String, title: String, existing: String) {
        self.id = id
        self.title = title
        _text = State(initialValue: existing)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 21) {
            HStack(spacing: 16) {
                if let trip = library.journey(for: id), let photo = library.coverPhoto(for: trip) {
                    JourneyImage(source: photo.imageSource(archiveFolder: library.archiveFolder), limit: 180,
                                 recipe: library.recipe(for: photo.id))
                        .frame(width: 45, height: 54).padding(3)
                        .background(.white).shadow(color: .black.opacity(0.17), radius: 4, y: 2)
                        .rotationEffect(.degrees(-5)).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("题记").font(.system(size: 12, weight: .medium)).foregroundStyle(EditionInk.soft)
                    Text(title).font(.system(size: 19, weight: .semibold)).lineLimit(2).accessibilityAddTraits(.isHeader)
                }
            }
            VStack(spacing: 10) {
                TextField("写一句想留在这趟旅途里的话", text: $text, axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(2...3).font(.system(size: 16))
                    .tint(EditionInk.vermilion).focused($focused)
                    .accessibilityLabel("旅途题记")
                    .onChange(of: text) { _, value in text = String(value.prefix(JourneyLibrary.inscriptionLimit)) }
                Rectangle().fill(focused ? EditionInk.soft : EditionInk.line).frame(height: EditionMetrics.rule)
            }
            HStack(spacing: 4) {
                Text("\(text.count) / \(JourneyLibrary.inscriptionLimit)").font(.caption.monospacedDigit())
                    .foregroundStyle(EditionInk.soft)
                Spacer()
                Button("取消") { dismiss() }.buttonStyle(EditionButton(kind: .quiet)).keyboardShortcut(.cancelAction)
                Button("保存") { library.inscribe(text, for: id); dismiss() }
                    .buttonStyle(EditionButton(kind: .ink)).keyboardShortcut(.defaultAction)
            }
        }
        .foregroundStyle(EditionInk.text)
        .padding(EditionMetrics.inset).frame(width: 425)
        .background(EditionInk.paper.ignoresSafeArea())
        .onAppear { focused = true }
    }
}
#endif
