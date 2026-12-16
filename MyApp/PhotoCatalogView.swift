import SwiftUI
#if os(macOS)
import AppKit
#endif

struct PhotoCatalogView: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var searchFocused: Bool
    #if os(macOS)
    @FocusState private var gridFocused: Bool
    @State private var selectionAnchor: String?
    #endif
    @AppStorage("journey.catalog.denseGrid") private var denseGrid = false
    @AppStorage("journey.catalog.oldestFirst") private var oldestFirst = false
    @State private var selecting = false
    @State private var selected: Set<String> = []

    @Binding var filter: PhotoCatalogFilter
    let onImport: () -> Void
    let onOpenJourney: (String, String?) -> Void

    private struct GridRequest: Equatable {
        let catalogID: UUID
        let filter: PhotoCatalogFilter
        let oldestFirst: Bool
        let revision: Int
    }
    @State private var grid: PhotoCatalog.Grid?
    @State private var completed: GridRequest?

    private var request: GridRequest {
        GridRequest(catalogID: library.catalog.id, filter: filter, oldestFirst: oldestFirst,
                    revision: filter.scope == .all && filter.minimumRating == 0 ? 0 : library.filterRevision)
    }

    private func refresh(_ key: GridRequest) async {
        guard completed != key else { return }
        let catalog = library.catalog
        if !key.filter.query.isEmpty, completed?.filter.query != key.filter.query {
            try? await Task.sleep(for: .milliseconds(90))
        }
        guard !Task.isCancelled, catalog.id == key.catalogID,
              let next = await catalog.grid(for: key.filter, oldestFirst: key.oldestFirst,
                                            reviews: library.photoReviews, favorites: library.favorites),
              !Task.isCancelled, request == key else { return }
        if !selected.isEmpty { selected.formIntersection(next.ids) }
        grid = next
        completed = key
    }

    var body: some View {
        let key = request
        GeometryReader { proxy in
            let compact = proxy.size.width < 650
            let gutter: CGFloat = compact ? 16 : 36
            VStack(spacing: 0) {
                header(count: grid?.sequence.count ?? 0, compact: compact)
                    .padding(.horizontal, gutter)
                    .frame(maxWidth: 1440)
                Rectangle().fill(Darkroom.hairline).frame(height: Darkroom.hairlineWidth)

                if completed?.catalogID != key.catalogID || grid == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let grid, !grid.sequence.isEmpty {
                    let minimumWidth: CGFloat = compact ? (denseGrid ? 90 : 128) : (denseGrid ? 132 : 202)
                    let gap: CGFloat = denseGrid ? 4 : (compact ? 7 : 10)
                    let column = GridItem(.adaptive(minimum: minimumWidth), spacing: gap)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12, pinnedViews: [.sectionHeaders]) {
                            ForEach(grid.groups) { group in
                                Section {
                                    LazyVGrid(columns: [column], alignment: .leading, spacing: gap) {
                                        ForEach(group.entries.enumerated(), id: \.element.id) { index, entry in
                                            catalogCard(entry, sequence: grid.sequence, position: group.offset + index)
                                        }
                                    }
                                } header: {
                                    dateHeader(group)
                                }
                            }
                        }
                        .padding(.horizontal, gutter)
                        .padding(.bottom, 32)
                        .frame(maxWidth: 1440)
                        .frame(maxWidth: .infinity)
                    }
                    #if os(macOS)
                    .focusable(true, interactions: .automatic)
                    .focusEffectDisabled()
                    .focused($gridFocused)
                    .onCommand(#selector(NSResponder.selectAll(_:))) {
                        selectAll()
                    }
                    .onExitCommand { if selecting { endSelection() } }
                    .onAppear { if !searchFocused { gridFocused = true } }
                    #elseif os(iOS)
                    .scrollDismissesKeyboard(.interactively)
                    #endif
                    .disabled(completed != key)
                    .accessibilityIdentifier("catalog-grid")
                } else if completed == key {
                    emptyState
                } else {
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Darkroom.void)
        .task(id: key) { await refresh(key) }
        .searchable(text: $filter.query, prompt: "照片、地点、相机或日期")
        .searchFocused($searchFocused)
        .onSubmit(of: .search) { searchFocused = false }
        .onChange(of: filter) { _, _ in clearSelection() }
        .toolbar {
            if library.activeViewer == nil {
                ToolbarItem(placement: .primaryAction) {
                    Menu("照片选项", systemImage: "ellipsis.circle") {
                        filterMenu
                        displayMenu
                    }
                    #if os(macOS)
                    .menuStyle(.button).buttonStyle(EditionButton(kind: .tool)).menuIndicator(.hidden).labelStyle(.iconOnly)
                    #endif
                    .accessibilityIdentifier("catalog-options")
                }
                #if os(macOS)
                .sharedBackgroundVisibility(.hidden)
                #endif
            }
        }
    }

    private func header(count: Int, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if selecting {
                    batchBar
                } else {
                    Text("\(count) 张照片")
                        .font(.body.monospacedDigit())
                        .contentTransition(.numericText())
                        .foregroundStyle(Darkroom.inkSecondary)
                        .accessibilityIdentifier("catalog-count")
                    if filter.facetCount > 0 {
                        Button {
                            filter = PhotoCatalogFilter(query: filter.query, scope: filter.scope)
                        } label: {
                            Label("\(filter.facetCount)", systemImage: "xmark.circle.fill")
                        }
                        #if os(macOS)
                        .buttonStyle(EditionButton(small: true))
                        #else
                        .buttonStyle(.bordered)
                        .tint(Darkroom.amber)
                        #endif
                        .accessibilityLabel("清除 \(filter.facetCount) 个筛选条件")
                        .help("清除筛选")
                    }
                    Spacer(minLength: 0)
                    if !compact {
                        scopePicker.fixedSize()
                        Spacer(minLength: 0)
                    }
                }
                Button(selecting ? "完成" : "选择") {
                    if selecting { endSelection() } else { beginSelection() }
                }
                #if os(macOS)
                .buttonStyle(EditionButton(kind: selecting ? .ink : .wash, small: true))
                #else
                .buttonStyle(.bordered)
                #endif
                .disabled(count == 0 && !selecting)
                .accessibilityIdentifier("catalog-select")
            }
            if compact && !selecting { scopePicker }
        }
        .padding(.vertical, 12)
    }

    private var scopePicker: some View {
        #if os(macOS)
        Menu {
            Picker("照片范围", selection: $filter.scope) {
                ForEach(PhotoCatalogFilter.Scope.allCases) { scope in
                    Text(scope.rawValue).tag(scope)
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Text(filter.scope == .all ? "全部照片" : filter.scope.rawValue).font(EditionMetrics.label)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
            }
            .padding(.horizontal, 6).frame(height: 30).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .accessibilityLabel("照片范围").accessibilityValue(filter.scope.rawValue)
        .onChange(of: filter.scope) { searchFocused = false }
        #else
        Picker("照片范围", selection: $filter.scope) {
            ForEach(PhotoCatalogFilter.Scope.allCases) { scope in
                Text(scope.rawValue).tag(scope)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .onChange(of: filter.scope) { searchFocused = false }
        #endif
    }

    private var filterMenu: some View {
        Menu(
            filter.facetCount == 0 ? "筛选照片" : "筛选照片（\(filter.facetCount)）",
            systemImage: "line.3.horizontal.decrease"
        ) {
            Picker("来源", selection: $filter.source) {
                ForEach(PhotoCatalogFilter.Source.allCases) { source in
                    Text(source.rawValue).tag(source)
                }
            }
            Picker("拍摄年份", selection: $filter.year) {
                Text("不限年份").tag(String?.none)
                ForEach(library.catalog.years, id: \.self) { year in
                    Text(year).tag(Optional(year))
                }
            }
            Picker("文件格式", selection: $filter.format) {
                Text("所有格式").tag(String?.none)
                ForEach(library.catalog.formats, id: \.self) { format in
                    Text(format).tag(Optional(format))
                }
            }
            Picker("最低星级", selection: $filter.minimumRating) {
                Text("不限星级").tag(0)
                ForEach(1...5, id: \.self) { rating in
                    Text("\(rating) 星及以上").tag(rating)
                }
            }
            Toggle("有拍摄位置", isOn: $filter.hasLocationOnly)
            if filter.facetCount > 0 {
                Divider()
                Button("清除筛选") {
                    filter = PhotoCatalogFilter(query: filter.query, scope: filter.scope)
                }
            }
        }
        .accessibilityIdentifier("catalog-filters")
    }

    private var displayMenu: some View {
        Menu("排序和缩略图大小", systemImage: "square.grid.2x2") {
            Picker("拍摄时间", selection: $oldestFirst) {
                Text("最近拍摄优先").tag(false)
                Text("最早拍摄优先").tag(true)
            }
            Picker("缩略图", selection: $denseGrid) {
                Text("大缩略图").tag(false)
                Text("紧凑缩略图").tag(true)
            }
        }
        .accessibilityIdentifier("catalog-display")
    }

    private var batchBar: some View {
        HStack(spacing: 8) {
            Text("已选 \(selected.count) 张")
                .font(.system(size: Darkroom.Typo.caption, weight: .medium).monospacedDigit())
                .foregroundStyle(Darkroom.inkSecondary)
                .accessibilityIdentifier("catalog-selection-count")
            Spacer()
            DarkroomCapsuleButton(title: "入选", symbol: "checkmark", prominence: .amberTint, isCompact: true) {
                applyBatchDecision(.picked)
            }
            .disabled(selected.isEmpty)
            Menu("更多批量操作", systemImage: "ellipsis") {
                Button("全选", systemImage: "checkmark.circle", action: selectAll)
                    .disabled(selected.count == grid?.sequence.count)
                if !selected.isEmpty {
                    Button("取消全选", systemImage: "circle") { clearSelection() }
                    Divider()
                    batchReviewMenu
                }
            }
            .labelStyle(.iconOnly)
        }
        .disabled(completed != request)
    }

    @ViewBuilder
    private var batchReviewMenu: some View {
        Button("标记略过", systemImage: "xmark.circle") { applyBatchDecision(.skipped) }
        Button("清除挑片标记", systemImage: "flag.slash") { applyBatchDecision(.unreviewed) }
        Divider()
        ForEach(1...5, id: \.self) { rating in
            Button("评为 \(rating) 星", systemImage: "star") {
                library.setRating(rating, for: selected)
                clearSelection()
            }
        }
        Button("清除星级", systemImage: "star.slash") {
            library.setRating(0, for: selected)
            clearSelection()
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if library.isLoading {
            ProgressView("正在打开照片库")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let isEmpty = library.catalog.entries.isEmpty
            ContentUnavailableView {
                Label(
                    isEmpty ? "照片库还是空的" : "没有符合条件的照片",
                    systemImage: isEmpty ? "photo.on.rectangle" : "magnifyingglass"
                )
            } actions: {
                if isEmpty {
                    Button("导入照片", systemImage: "plus", action: onImport)
                        #if os(macOS)
                        .buttonStyle(EditionButton(kind: .ink))
                        #else
                        .buttonStyle(.borderedProminent)
                        #endif
                } else {
                    Button("查看全部照片") { filter = PhotoCatalogFilter() }
                        #if os(macOS)
                        .buttonStyle(EditionButton())
                        #else
                        .buttonStyle(.bordered)
                        #endif
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func dateHeader(_ group: PhotoCatalogDay) -> some View {
        HStack(spacing: 10) {
            Text(group.day.map(EditorialDate.fullChinese) ?? JourneyDay.keepsakes)
                .font(.system(size: Darkroom.Typo.title, weight: .semibold))
                .foregroundStyle(Darkroom.ink)
                .accessibilityAddTraits(.isHeader)
            if let title = group.commonJourneyTitle {
                Text(title)
                    .font(.callout)
                    .foregroundStyle(Darkroom.inkSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if selecting {
                let allSelected = group.entries.allSatisfy { selected.contains($0.id) }
                Button(allSelected ? "取消选择" : "全选") {
                    #if os(macOS)
                    selectionAnchor = nil
                    gridFocused = true
                    #endif
                    let ids = group.entries.lazy.map(\.id)
                    if allSelected { selected.subtract(ids) } else { selected.formUnion(ids) }
                }
                .buttonStyle(.borderless)
                .tint(Darkroom.amberBright)
                .fixedSize()
                .accessibilityIdentifier("catalog-select-day-\(group.id)")
            }
        }
        .frame(minHeight: 44)
        .background(Darkroom.void)
    }

    private func catalogCard(
        _ entry: PhotoCatalogEntry,
        sequence: [PhotoContext],
        position: Int
    ) -> some View {
        let isSelected = selected.contains(entry.id)
        return Button {
            searchFocused = false
            #if os(macOS)
            let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
            if selecting || flags.contains(.command) || flags.contains(.shift) {
                if !selecting { beginSelection() }
                gridFocused = true
                if flags.contains(.shift), let anchor = selectionAnchor,
                   let start = sequence.firstIndex(where: { $0.id == anchor }) {
                    selected.formUnion(sequence[min(start, position)...max(start, position)].lazy.map(\.id))
                    return
                }
                selectionAnchor = entry.id
                toggleSelection(entry.id)
                return
            }
            #else
            if selecting {
                toggleSelection(entry.id)
                return
            }
            #endif
            library.openViewer(PhotoSelection(sequence: sequence, index: position))
        } label: {
            CatalogPhotoCard(
                context: entry.context,
                subtitle: entry.context.journeyName,
                selection: selecting ? isSelected : nil,
                dense: denseGrid
            )
        }
        .buttonStyle(DarkroomPressStyle(scale: 0.98))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("catalog-photo-\(entry.id)")
        .help(entry.context.photo.name)
        .contextMenu {
            PhotoReviewActions(photoID: entry.id)
            if let journeyID = entry.context.journeyID {
                Divider()
                Button("打开所属旅程", systemImage: "photo.on.rectangle.angled") {
                    onOpenJourney(journeyID, entry.context.day)
                }
            }
        }
    }

    private func beginSelection() {
        searchFocused = false
        #if os(macOS)
        gridFocused = true
        #endif
        withAnimation(reduceMotion ? nil : .journalSnap) { selecting = true }
    }

    private func endSelection() {
        withAnimation(reduceMotion ? nil : .journalSnap) {
            clearSelection()
            selecting = false
        }
    }

    private func toggleSelection(_ id: String) {
        if selected.remove(id) == nil { selected.insert(id) }
    }

    private func clearSelection() {
        selected.removeAll()
        #if os(macOS)
        selectionAnchor = nil
        #endif
    }

    private func selectAll() {
        guard completed == request, let grid, !grid.ids.isEmpty, library.activeViewer == nil else { return }
        beginSelection()
        selected = grid.ids
    }

    private func applyBatchDecision(_ decision: PhotoDecision) {
        library.setDecision(decision, for: selected)
        clearSelection()
    }
}

struct CatalogPhotoCard: View {
    @Environment(JourneyLibrary.self) private var library
    let context: PhotoContext
    let subtitle: String
    var selection: Bool?
    var dense = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let review = library.review(for: context.id)
        let favorite = library.favorites.contains(context.id)
        let shape = RoundedRectangle(cornerRadius: dense ? 5 : Darkroom.Radius.medium, style: .continuous)
        JourneyImage(
            source: context.photo.imageSource(archiveFolder: library.archiveFolder),
            limit: dense ? 360 : 560, recipe: library.recipe(for: context.id), fadeOnLoad: true
        )
        .aspectRatio(dense ? 1 : 1.32, contentMode: .fit)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(selection == true ? Darkroom.amber : Darkroom.hairline,
                               lineWidth: selection == true ? 2 : Darkroom.hairlineWidth)
        }
        .overlay(alignment: .topTrailing) {
            if let selection {
                Image(systemName: selection ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .semibold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(selection ? Darkroom.amberInk : .white, Darkroom.amberSolid)
                    .background(Radix.blackA(7), in: Circle())
                    .padding(7)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .overlay(alignment: .bottomLeading) {
            if favorite || review.decision != .unreviewed || review.rating > 0 {
                HStack(spacing: 4) {
                    if favorite { Image(systemName: "heart.fill").foregroundStyle(Darkroom.heartRed) }
                    if review.decision != .unreviewed {
                        Image(systemName: review.decision.symbol)
                            .foregroundStyle(review.decision == .picked ? Darkroom.archiveGreen : .white)
                    }
                    if review.rating > 0 {
                        Image(systemName: "star.fill").foregroundStyle(Darkroom.amberBright)
                        Text("\(review.rating)").foregroundStyle(.white)
                    }
                }
                .font(.system(size: dense ? 10 : 12, weight: .semibold).monospacedDigit())
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(Radix.blackA(9), in: Capsule())
                .padding(dense ? 4 : 7)
            }
        }
        .scaleEffect(selection == true && !reduceMotion ? 0.96 : 1)
        .animation(reduceMotion ? nil : .journalSnap, value: selection)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(context.photo.name)
        .accessibilityValue([subtitle, favorite ? "已收藏" : "", review.decision.title, review.rating > 0 ? "\(review.rating) 星" : ""]
            .filter { !$0.isEmpty }.joined(separator: "，"))
    }
}

struct PhotoReviewActions: View {
    @Environment(JourneyLibrary.self) private var library
    let photoID: String

    var body: some View {
        let review = library.review(for: photoID)
        Button(review.decision == .picked ? "已入选" : "标记入选", systemImage: "checkmark.circle") {
            library.setDecision(.picked, for: [photoID])
        }
        Button(review.decision == .skipped ? "已略过" : "标记略过", systemImage: "xmark.circle") {
            library.setDecision(.skipped, for: [photoID])
        }
        Button("清除挑片标记", systemImage: "flag.slash") {
            library.setDecision(.unreviewed, for: [photoID])
        }
        .disabled(review.decision == .unreviewed)

        Picker("星级", systemImage: "star", selection: Binding(
            get: { library.review(for: photoID).rating },
            set: { library.setRating($0, for: [photoID]) }
        )) {
            Text("未评分").tag(0)
            ForEach(1...5, id: \.self) { rating in
                Text("\(rating) 星").tag(rating)
            }
        }
        .pickerStyle(.menu)
    }
}
