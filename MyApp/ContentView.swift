import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum LibrarySection: String, CaseIterable, Identifiable {
    case journeys = "主页"
    case calendar = "日历"
    case favorites = "收藏"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .journeys: "house"
        case .calendar: "calendar"
        case .favorites: "heart"
        }
    }

    var shortcutKey: KeyEquivalent {
        switch self {
        case .journeys: "1"
        case .calendar: "2"
        case .favorites: "3"
        }
    }
}

enum AppRoute: Hashable {
    case journey(journeyID: String, dayID: String? = nil)
    case journeySpace(journeyID: String, photoID: String?, dayID: String? = nil, anchor: SIMD2<Float>? = nil)
    case photoCatalog
    case album
    case reunion(JourneyReunion)
    case pendingArchive
    case anniversary(monthDay: String? = nil)
    case photoMap(journeyID: String? = nil, dayID: String? = nil, spotName: String? = nil)
    #if os(macOS)
    case photoViewer
    #endif

    var isSpatialGallery: Bool {
        if case .journeySpace = self { return true }
        return false
    }
}

struct ContentView: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(MemoryCenter.self) private var memory
    @Environment(SystemPhotoLibrary.self) private var systemPhotos
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    #if os(macOS)
    // Root tabs share one window toolbar. A switch involving a pushed route
    // still gets a fresh stack bound to the destination tab's saved path.
    @State private var stackGeneration = 0
    @AppStorage(JourneyAppearance.key) private var appearance: JourneyAppearance = .light
    #endif
    @State private var section: LibrarySection
    @State private var paths: [LibrarySection: [AppRoute]]
    @State private var isChoosingFiles = false
    @State private var presentedSheet: LibrarySheet?
    @State private var replaying = false
    @State private var afterSheetDismissal: (() -> Void)?
    @State private var isDropTargeted = false
    @State private var notice: Notice?
    @State private var catalogFilter = PhotoCatalogFilter()
    @State private var selectedAlbum: JourneyAlbum = .food

    init(initialSection: LibrarySection = .journeys, initialRoutes: [AppRoute] = []) {
        _section = State(initialValue: initialSection)
        _paths = State(initialValue: [initialSection: initialRoutes])
    }

    private enum LibrarySheet: Hashable, Identifiable {
        case archiveImport
        case tour(JourneyTourPage?)
        case search
        case settings

        var id: Self { self }
    }

    private struct Notice {
        let title: String
        let message: String
        var showArchive = false
    }

    private var isViewingPhoto: Bool { library.activeViewer != nil }

    private var libraryCommandsAvailable: Bool {
        !isViewingPhoto && presentedSheet == nil && !replaying && !isChoosingFiles && notice == nil
    }

    var body: some View {
        libraryWindow
            #if os(macOS)
            .preferredColorScheme(isLibraryRoot && !library.journeys.isEmpty ? appearance.scheme : .dark)
            #endif
            .task { await loadArchive() }
            .task(id: scenePhase) { await refreshOnActivation() }
            .onChange(of: library.photoIndexRevision) { refreshMemoriesAndRoute() }
            .onChange(of: library.favorites) { refreshMemories() }
            .onChange(of: library.customTitles) { refreshMemories() }
            .task(id: library.photoIndexRevision, priority: .utility) { await library.refineJourneyTitles() }
            .onChange(of: library.suggestedTitles) { refreshMemories() }
            .onChange(of: library.customCovers) { refreshMemories() }
            .onChange(of: memory.pendingOpen, initial: true) { consumeMemoryNotification() }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshMemories() }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in refreshMemories() }
            .focusedSceneValue(\.librarySection, libraryCommandsAvailable ? sectionSelection : nil)
            .focusedSceneValue(\.libraryPath, libraryCommandsAvailable ? path(for: section) : nil)
            .focusedSceneValue(\.libraryImport, libraryCommandsAvailable && !library.isImporting ? importPresentation : nil)
    }

    private var libraryWindow: some View {
        libraryPresentation
        .fileImporter(
            isPresented: $isChoosingFiles,
            allowedContentTypes: [.image, .rawImage, .webP, .heic, .jpeg, .png],
            allowsMultipleSelection: true
        ) { result in
            Task { await handleFileImporter(result) }
        }
        .sheet(item: $presentedSheet, onDismiss: performSheetAction) { sheet in
            #if os(macOS)
            sheetContent(for: sheet).preferredColorScheme(sheet == .settings || (sheet == .search && isLibraryRoot && !library.journeys.isEmpty) ? appearance.scheme : .dark)
            #else
            sheetContent(for: sheet)
            #endif
        }
        .alert(
            notice?.title ?? "",
            isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } }),
            presenting: notice
        ) { item in
            if item.showArchive {
                Button("查看待归类") { openSection(.journeys, path: [.pendingArchive]) }
            }
            Button("好", role: .cancel) {}
        } message: { item in
            Text(item.message)
        }
    }

    private func loadArchive() async {
        do {
            try await library.load()
            refreshMemoriesAndRoute()
        } catch {
            notice = Notice(title: "无法打开本机归档", message: error.localizedDescription)
        }
    }

    private func refreshOnActivation() async {
        guard scenePhase == .active else { return }
        await systemPhotos.refresh(using: library)
        guard !Task.isCancelled else { return }
        library.didResolveSystemPhotoIndex = true
        refreshMemoriesAndRoute()
    }

    private func refreshMemories() {
        memory.scheduleRefresh(using: library)
    }

    private func refreshMemoriesAndRoute() {
        refreshMemories()
        consumeMemoryNotification()
    }

    private var libraryPresentation: some View {
        ZStack {
            #if os(macOS)
            (isLibraryRoot && !library.journeys.isEmpty ? EditionInk.paper : Darkroom.void).ignoresSafeArea()
            #else
            Darkroom.void.ignoresSafeArea()
            #endif

            libraryNavigation

            if isDropTargeted && !isViewingPhoto {
                dropOverlay
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        #if os(macOS)
        .onChange(of: isViewingPhoto, initial: true) { updatePhotoRoute(isPresented: isViewingPhoto) }
        #endif
        .overlay(alignment: .bottom) {
            if !isViewingPhoto {
                toast
                    #if os(visionOS)
                    .padding(.bottom, 18)
                    #else
                    .padding(.bottom, 70)
                    #endif
            }
        }
        #if !os(macOS)
        .fullScreenCover(isPresented: Binding(
            get: { isViewingPhoto },
            set: { if !$0 { library.closeViewer() } }
        )) {
            immersiveViewer
        }
        #endif
        .dropDestination(for: URL.self) { urls, _ in
            guard !isViewingPhoto, !library.isImporting else { return false }
            let imageURLs = urls.filter(\.isFileURL)
            guard !imageURLs.isEmpty else { return false }
            Task { await importURLs(imageURLs) }
            return true
        } isTargeted: { targeted in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                isDropTargeted = targeted
            }
        }
    }

    @ViewBuilder
    private func sheetContent(for sheet: LibrarySheet) -> some View {
        switch sheet {
        case .archiveImport:
            ImportArchiveSheet(
                onPickFiles: {
                    dismissSheet { isChoosingFiles = true }
                },
                onOpenPending: {
                    dismissSheet { openSection(.journeys, path: [.pendingArchive]) }
                },
                onImportPhotosItems: { items in
                    dismissSheet { Task { await handlePhotosPicker(items) } }
                }
            )
        case .tour(let start):
            JourneyTour(offerExamples: library.canShowExamples && !library.showingExamples, start: start) {
                dismissSheet {
                    if library.canShowExamples { library.setShowingExamples(true) }
                    openSection(.journeys)
                }
            }
        case .settings:
            JourneySettingsView()
        case .search:
            CommandSearchSheet(
                onOpenJourney: { journeyID, dayID in
                    dismissSheet {
                        openSection(.journeys, path: [.journey(journeyID: journeyID, dayID: dayID)])
                    }
                },
                onOpenPhoto: { selection in
                    dismissSheet { library.openViewer(selection) }
                },
                onOpenCatalog: { query in
                    dismissSheet {
                        catalogFilter = PhotoCatalogFilter(query: query)
                        openSection(.journeys, path: [.photoCatalog])
                    }
                }
            )
        }
    }

    @ViewBuilder
    private var immersiveViewer: some View {
        if let selection = library.activeViewer {
            PhotoViewer(selection: selection) { library.closeViewer() }
                .id(selection.id)
                .overlay(alignment: .bottom) {
                    toast.padding(.bottom, 82)
                }
        }
    }

    private var toast: some View {
        DarkroomToastOverlay(message: library.toastMessage)
            .allowsHitTesting(false)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: library.toastMessage)
    }

    @ViewBuilder
    private var libraryNavigation: some View {
        #if os(macOS)
        navigationStack(for: section)
            .id(stackGeneration)
            .safeAreaBar(edge: .bottom, spacing: 0) {
                if !isViewingPhoto && !isExploringSpace && !isLibraryRoot {
                    desktopTabBar
                        .frame(maxWidth: .infinity)
                        .background(alignment: .bottom) {
                            if !isReadingJourney {
                                LinearGradient(
                                    colors: [Darkroom.void, Darkroom.void.opacity(0.82), .clear],
                                    startPoint: .bottom, endPoint: .top
                                )
                                .padding(.top, -16)
                                .allowsHitTesting(false)
                            }
                        }
                }
            }
        #else
        TabView(selection: $section) {
            ForEach(LibrarySection.allCases) { item in
                Tab(value: item) {
                    navigationStack(for: item)
                } label: {
                    Image(systemName: item.symbol)
                        .accessibilityLabel(item.rawValue)
                }
            }
        }
        .tabViewStyle(.tabBarOnly)
        #endif
    }

    #if os(macOS)
    private var isLibraryRoot: Bool { paths[section, default: []].isEmpty }

    private var isCollectionHome: Bool {
        section == .journeys && isLibraryRoot && !library.journeys.isEmpty && !isViewingPhoto
    }

    private var isFirstArrival: Bool {
        section == .journeys && paths[section, default: []].isEmpty
            && systemPhotos.authorization == .notDetermined && library.journeys.isEmpty
            && library.pending.isEmpty && library.canShowExamples
    }

    private var isExploringSpace: Bool {
        paths[section]?.last?.isSpatialGallery == true
    }

    private var isReadingJourney: Bool {
        if case .journey? = paths[section]?.last { return true }
        return false
    }

    private let tabTargetSize = CGSize(width: 55, height: 44)
    private let tabGap: CGFloat = 6

    private var desktopTabBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: tabGap) {
                ForEach(LibrarySection.allCases) { item in
                    desktopTabButton(item)
                }
            }
            .background(alignment: .leading) {
                JourneySlidingLens(
                    outline: Capsule(),
                    index: LibrarySection.allCases.firstIndex(of: section) ?? 0,
                    size: tabTargetSize,
                    spacing: tabGap
                )
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .background(Darkroom.void.opacity(isReadingJourney ? 0.56 : 0), in: Capsule())
            .modifier(JourneyGlassCapsule(interactive: true, luminousBorder: true))
            .fixedSize()

            Picker("资料库标签", selection: sectionSelection) {
                ForEach(LibrarySection.allCases) { item in
                    Label(item.rawValue, systemImage: item.symbol)
                        .tag(item)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("资料库标签")
        .accessibilityIdentifier("library-tab-bar")
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 12)
    }

    private func desktopTabButton(_ item: LibrarySection) -> some View {
        let selected = section == item
        let title = item.rawValue
        return Button {
            sectionSelection.wrappedValue = item
        } label: {
            Image(systemName: item.symbol)
                .font(.system(size: 20, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Darkroom.ink : Darkroom.inkSecondary)
                .frame(width: tabTargetSize.width, height: tabTargetSize.height)
                .contentShape(Capsule())
        }
        .buttonStyle(DarkroomPressStyle(scale: 0.94))
        .help("\(title) (⌘\(String(item.shortcutKey.character)))")
        .accessibilityIdentifier("library-tab-\(item.shortcutKey.character)")
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func updatePhotoRoute(isPresented: Bool) {
        if isPresented {
            push(.photoViewer, in: section)
        } else if paths[section]?.last == .photoViewer {
            paths[section]?.removeLast()
        }
    }
    #endif

    @ViewBuilder
    private func libraryRoot(for item: LibrarySection) -> some View {
        #if os(macOS)
        ZStack {
            // Preserve the shelf's scroll position, filters and visible covers.
            // Never run the welcome flow in a background tab.
            if item == .journeys || !library.journeys.isEmpty {
                rootContent(for: .journeys)
                    .opacity(item == .journeys ? 1 : 0)
                    .allowsHitTesting(item == .journeys)
                    .disabled(item != .journeys)
                    .accessibilityHidden(item != .journeys)
            }
            if item != .journeys { rootContent(for: item) }
        }
        #else
        rootContent(for: item)
        #endif
    }

    private func navigationStack(for item: LibrarySection) -> some View {
        NavigationStack(path: path(for: item)) {
            libraryRoot(for: item)
                #if os(macOS)
                .navigationTitle(isFirstArrival ? "Journey" : (isCollectionHome ? (library.showingExamples ? "示例旅程" : "旅途典藏") : item.rawValue))
                .toolbarBackground(isFirstArrival || (isLibraryRoot && !library.journeys.isEmpty) ? .hidden : .automatic, for: .windowToolbar)
                .toolbar {
                    if isLibraryRoot && !isFirstArrival {
                        ToolbarItem(placement: .principal) {
                            EditionNavigation(selection: sectionSelection)
                        }
                        .sharedBackgroundVisibility(.hidden)
                    }
                }
                #else
                .navigationTitle(item.rawValue)
                #endif
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar { libraryToolbar(showsImport: true) }
                .navigationDestination(for: AppRoute.self) { route in
                    destinationView(for: route, in: item)
                        #if os(iOS)
                        .navigationBarTitleDisplayMode(.inline)
                        #endif
                        .toolbar {
                            if !route.isSpatialGallery { libraryToolbar(showsImport: false) }
                        }
                }
        }
    }

    @ToolbarContentBuilder
    private func libraryToolbar(showsImport: Bool) -> some ToolbarContent {
        if !isViewingPhoto {
            ToolbarItem(placement: .primaryAction) {
                Button("全局搜索", systemImage: "magnifyingglass") { presentedSheet = .search }
                    #if os(macOS)
                    .labelStyle(.iconOnly).buttonStyle(EditionButton(kind: .tool))
                    #endif
                    .help("搜索全部旅程与照片 (⌘K)")
                    .keyboardShortcut("k", modifiers: .command)
                    .accessibilityIdentifier("library-search")
            }
            #if os(macOS)
            .sharedBackgroundVisibility(.hidden)
            #endif

            #if os(macOS)
            if showsImport {
                ToolbarItem(placement: .primaryAction) {
                    Button("设置", systemImage: "gearshape") { presentedSheet = .settings }
                        .labelStyle(.iconOnly).buttonStyle(EditionButton(kind: .tool))
                        .keyboardShortcut(",", modifiers: .command)
                        .help("设置与外观 (⌘,)")
                        .accessibilityIdentifier("library-settings")
                }
                .sharedBackgroundVisibility(.hidden)
            }
            #endif
            if showsImport || library.isImporting {
                ToolbarItem(placement: .primaryAction) {
                    if let fraction = library.importProgress {
                        ProgressView(value: fraction)
                            .progressViewStyle(.circular)
                            .controlSize(.small)
                            .accessibilityLabel("正在导入照片")
                            .accessibilityValue(Text(fraction, format: .percent))
                    } else {
                        Menu {
                            #if os(macOS)
                            if isCollectionHome {
                                Button("时光回顾", systemImage: "clock.arrow.circlepath") { replaying = true }
                                    .accessibilityIdentifier("home-recall")
                            } else if library.journeys.isEmpty {
                                Button("导入照片", systemImage: "square.and.arrow.down", action: openImport)
                            }
                            #else
                            Button("欢迎使用 Journey", systemImage: "rectangle.stack") { presentedSheet = .tour(nil) }
                            Button("功能介绍", systemImage: "play.circle") { presentedSheet = .tour(.journeys) }
                            Button("设置", systemImage: "gearshape") { presentedSheet = .settings }
                            if section == .journeys {
                                Button("往年今日", systemImage: "clock.arrow.circlepath") {
                                    push(.anniversary(), in: section)
                                }
                            }
                            Button("导入照片", systemImage: "square.and.arrow.down", action: openImport)
                            #endif
                            Button("照片浏览", systemImage: "photo.on.rectangle") {
                                catalogFilter = PhotoCatalogFilter()
                                push(.photoCatalog, in: section)
                            }
                            if !library.pending.isEmpty {
                                Button("待归类", systemImage: "tray") {
                                    push(.pendingArchive, in: section)
                                }
                            }
                            #if os(macOS)
                            Divider()
                            Button("欢迎与导览", systemImage: "play.circle") { presentedSheet = .tour(nil) }
                            #endif
                        } label: {
                            #if os(macOS)
                            Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold))
                                .frame(width: EditionMetrics.tool, height: EditionMetrics.tool).contentShape(Circle())
                            #else
                            Label("更多操作", systemImage: "ellipsis.circle")
                            #endif
                        }
                        #if os(macOS)
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                        .accessibilityLabel("更多操作")
                        #endif
                        .help("更多操作")
                        .accessibilityIdentifier("library-settings-menu")
                    }
                }
                #if os(macOS)
                .sharedBackgroundVisibility(.hidden)
                #endif
            }
            #if os(macOS)
            if showsImport && !library.journeys.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: openImport) {
                        HStack(spacing: 6) {
                            Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                            Text("导入")
                        }
                    }
                    .buttonStyle(EditionButton(kind: .ink, small: true))
                    .disabled(library.isImporting)
                    .help("导入照片 (⌘I)").accessibilityLabel("导入照片")
                    .accessibilityIdentifier("collection-import")
                }
                .sharedBackgroundVisibility(.hidden)
            }
            #endif
        }
    }

    private func consumeMemoryNotification() {
        guard let item = memory.pendingOpen else { return }
        guard library.journey(for: item.journeyID) != nil else {
            if library.isPersonalMemorySourceReady { memory.pendingOpen = nil }
            return
        }
        memory.pendingOpen = nil

        let open = {
            openSection(.journeys, path: [.journey(journeyID: item.journeyID, dayID: item.dayID)])
        }
        if isViewingPhoto {
            #if os(macOS)
            if paths[section]?.last == .photoViewer { paths[section]?.removeLast() }
            #endif
            library.closeViewer()
        }
        if presentedSheet != nil {
            dismissSheet(then: open)
        } else {
            open()
        }
    }

    private var sectionSelection: Binding<LibrarySection> {
        Binding(get: { section }, set: { item in
            if item == .journeys, section == item, paths[item]?.last == .album {
                paths[item]?.removeLast()
            } else {
                selectSection(item)
            }
        })
    }

    private func selectSection(_ item: LibrarySection) {
        guard item != section else { return }
        #if os(macOS)
        if !isLibraryRoot || !paths[item, default: []].isEmpty {
            stackGeneration += 1
        }
        #endif
        section = item
    }

    private func path(for item: LibrarySection) -> Binding<[AppRoute]> {
        Binding(
            get: { paths[item, default: []] },
            set: { newPath in
                #if os(macOS)
                guard item == section else { return }
                let wasViewingPhoto = paths[item]?.last == .photoViewer
                #endif
                paths[item] = newPath
                #if os(macOS)
                if wasViewingPhoto && newPath.last != .photoViewer {
                    library.closeViewer()
                }
                #endif
            }
        )
    }

    private func push(_ route: AppRoute, in item: LibrarySection) {
        paths[item, default: []].append(route)
    }

    private func openSection(_ item: LibrarySection, path: [AppRoute] = []) {
        paths[item] = path
        selectSection(item)
    }

    private var importPresentation: Binding<Bool> {
        Binding(
            get: { presentedSheet == .archiveImport },
            set: { if $0 { openImport() } }
        )
    }

    private func openImport() {
        guard !library.isImporting else { return }
        presentedSheet = .archiveImport
    }

    private func dismissSheet(then action: @escaping () -> Void) {
        afterSheetDismissal = action
        presentedSheet = nil
    }

    private func performSheetAction() {
        let action = afterSheetDismissal
        afterSheetDismissal = nil
        action?()
    }

    @ViewBuilder
    private func rootContent(for item: LibrarySection) -> some View {
        switch item {
        case .journeys:
            JourneyShelf(
                onOpenJourney: { push(.journey(journeyID: $0, dayID: $1), in: item) },
                onOpenSpace: { push(.journeySpace(journeyID: $0, photoID: $1), in: item) },
                onOpenReunion: { push(.reunion($0), in: item) },
                onOpenAnniversary: { push(.anniversary(monthDay: $0), in: item) },
                onOpenMap: { push(.photoMap(), in: item) },
                onOpenAlbum: { album in
                    selectedAlbum = album
                    push(.album, in: item)
                },
                onOpenSettings: { presentedSheet = .settings },
                onTour: { presentedSheet = .tour($0) },
                onImport: openImport,
                onOpenPending: { push(.pendingArchive, in: item) }, replaying: $replaying
            )
        case .calendar:
            JourneyCalendarView(
                onHome: { openSection(.journeys) },
                onOpenJourney: { push(.journey(journeyID: $0, dayID: $1), in: item) }
            )
        case .favorites:
            FavoritesExhibitionView(
                onHome: { openSection(.journeys) },
                onOpenJourney: { push(.journey(journeyID: $0), in: item) }
            )
        }
    }

    @ViewBuilder
    private func destinationView(for route: AppRoute, in item: LibrarySection) -> some View {
        switch route {
        case .reunion(let pair):
            JourneyReunionView(pair: pair) { trip, day in
                push(.journey(journeyID: trip, dayID: day), in: item)
            }
            .navigationTitle("重逢")
        case .album:
            JourneyAlbumsView(album: $selectedAlbum, onImport: openImport) { id, day in
                push(.journey(journeyID: id, dayID: day), in: item)
            }
            .navigationTitle("专辑")
        case .photoCatalog:
            PhotoCatalogView(
                filter: $catalogFilter,
                onImport: openImport,
                onOpenJourney: { push(.journey(journeyID: $0, dayID: $1), in: item) }
            )
            .navigationTitle("照片浏览")
        case .pendingArchive:
            PendingArchiveView(
                photos: library.pending,
                importPhotos: openImport,
                onOpenJourney: { id in
                    if library.pending.isEmpty, paths[item]?.last == .pendingArchive {
                        paths[item]?.removeLast()
                    }
                    push(.journey(journeyID: id), in: item)
                }
            )
            .navigationTitle("待归类")
        case let .journey(journeyID, dayID):
            if let journey = library.journey(for: journeyID) {
                JourneyDetail(
                    journey: journey,
                    initialDay: dayID,
                    isSpacePushed: paths[item]?.contains(where: \.isSpatialGallery) == true,
                    onOpenMap: { day, spot in
                        push(.photoMap(journeyID: journey.id, dayID: day, spotName: spot), in: item)
                    },
                    onOpenSpace: { photoID, day, anchor in
                        push(.journeySpace(journeyID: journey.id, photoID: photoID, dayID: day, anchor: anchor), in: item)
                    },
                    onOpenImport: openImport
                )
                .navigationTitle(library.title(for: journey))
            } else {
                ContentUnavailableView("未找到这趟旅程", systemImage: "photo")
                    .navigationTitle("旅程")
            }
        case let .journeySpace(journeyID, photoID, dayID, anchor):
            if let journey = library.journey(for: journeyID) {
                #if os(macOS)
                JourneySpaceGallery(journey: journey, photos: library.photoContexts(for: journey, dayID: dayID),
                                    startingAt: photoID, anchor: anchor)
                    .navigationTitle(library.title(for: journey))
                #else
                JourneySpaceGallery(journey: journey, photos: library.photoContexts(for: journey, dayID: dayID), startingAt: photoID)
                    .navigationTitle(library.title(for: journey))
                    #if os(iOS)
                    .toolbarVisibility(.hidden, for: .tabBar)
                    #endif
                #endif
            } else {
                ContentUnavailableView("未找到这趟旅程", systemImage: "photo")
                    .navigationTitle("空间浏览")
            }
        case let .anniversary(monthDay):
            AnniversaryView(initialMonthDay: monthDay) { journey, day in
                push(.journey(journeyID: journey, dayID: day), in: item)
            }
            .navigationTitle("往年今日")
        case let .photoMap(journeyID, dayID, spotName):
            Group {
                if journeyID == nil && library.overviewCoordinates.isEmpty {
                    ContentUnavailableView {
                        JourneyGlassIcon(kind: .map).frame(width: 78, height: 78)
                        Text("还没有带位置的旅程")
                    } description: {
                        Text("用带有拍摄位置的照片创建旅程，就能在这里看到足迹。")
                    } actions: {
                        Button("导入照片", systemImage: "plus", action: openImport)
                            .buttonStyle(JourneyWelcomeActionStyle())
                            .disabled(library.isImporting)
                    }
                } else {
                    JourneyMapView(
                        scopeJourneyID: journeyID, scopeDayID: dayID, initialSpotName: spotName,
                        onOpenJourney: { push(.journey(journeyID: $0, dayID: $1), in: item) }
                    )
                }
            }
            .navigationTitle("照片地图")
        #if os(macOS)
        case .photoViewer:
            immersiveViewer
        #endif
        }
    }

    private var dropOverlay: some View {
        ContentUnavailableView(
            "松开以导入照片",
            systemImage: "tray.and.arrow.down"
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func handleFileImporter(_ result: Result<[URL], any Error>) async {
        do {
            let urls = try result.get()
            await importURLs(urls)
        } catch let error as CocoaError where error.code == .userCancelled {
            return
        } catch {
            notice = Notice(title: "无法读取所选照片", message: error.localizedDescription)
        }
    }

    private func importURLs(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        do {
            let report = try await library.importPhotos(urls.map(ArchiveInput.file))
            presentReportIfNeeded(report)
        } catch {
            notice = Notice(title: "无法导入照片", message: error.localizedDescription)
        }
    }

    private func handlePhotosPicker(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        let inputs = items.enumerated().map { idx, item in
            var name = "照片 \(idx + 1)"
            if let type = item.supportedContentTypes.first, type.conforms(to: .rawImage),
               let suffix = type.preferredFilenameExtension {
                name += "." + suffix
            }
            return ArchiveInput.picked(name: name) {
                try await item.loadTransferable(type: Data.self)
            }
        }
        do {
            let report = try await library.importPhotos(inputs)
            presentReportIfNeeded(report)
        } catch {
            notice = Notice(title: "无法从系统照片图库读取", message: error.localizedDescription)
        }
    }

    private func presentReportIfNeeded(_ report: ArchiveReport) {
        if !report.failed.isEmpty {
            let names = report.failed.prefix(3).joined(separator: "、")
            notice = Notice(
                title: "有 \(report.failed.count) 个文件未能导入",
                message: "无法读取或下载：\(names)",
                showArchive: report.pendingCount > 0
            )
        } else if report.pendingCount > 0, report.clusteredJourneys == 0, section == .journeys,
                  paths[section, default: []].isEmpty, !isViewingPhoto, presentedSheet == nil {
            push(.pendingArchive, in: .journeys)
        }
    }
}

struct ImportArchiveSheet: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPhotoItems: [PhotosPickerItem] = []

    let onPickFiles: () -> Void
    let onOpenPending: () -> Void
    let onImportPhotosItems: ([PhotosPickerItem]) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("导入照片")
                    .font(.system(size: 28, weight: .medium))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                JourneyCloseButton(label: "关闭导入")
            }
            HStack(spacing: 14) {
                Button(action: onPickFiles) {
                    JourneyImportSource(files: true)
                }
                .accessibilityLabel("选择本机文件")
                .accessibilityIdentifier("import-files")
                PhotosPicker(
                    selection: $selectedPhotoItems, maxSelectionCount: 50, matching: .images,
                    preferredItemEncoding: .current, photoLibrary: .shared()
                ) {
                    JourneyImportSource(files: false)
                }
                .accessibilityLabel("从系统照片选取")
                .accessibilityHint("一次最多选取 50 张")
                .accessibilityIdentifier("import-photos")
                .help("从系统照片选取，最多 50 张")
            }
            .buttonStyle(DarkroomPressStyle())
            Text("选中的原件会复制到本机。未成行的照片会放在「待归类」里。")
                .font(Darkroom.font(13))
                .foregroundStyle(.white.opacity(0.8))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            if !library.pending.isEmpty {
                Button("待归类 \(library.pending.count) 张", systemImage: "tray", action: onOpenPending)
                    .buttonStyle(JourneyWelcomeActionStyle(secondary: true))
            }
        }
        .padding(26)
        .foregroundStyle(.white)
        .background { JourneyContours().opacity(0.7).background(Darkroom.theater).ignoresSafeArea() }
        .onChange(of: selectedPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            selectedPhotoItems = []
            onImportPhotosItems(items)
        }
        #if os(macOS)
        .frame(minWidth: 368, idealWidth: 498, maxWidth: 530)
        .fixedSize(horizontal: false, vertical: true)
        #endif
    }
}

private struct JourneyImportSource: View {
    let files: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false
    @State private var appeared = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Darkroom.Radius.large, style: .continuous)
        let sky = files ? JourneyPostcard.ridge.sky : JourneyPostcard.road.sky
        let accent = files ? Color(red: 0.0, green: 0.25, blue: 0.74) : Color(red: 0.85, green: 0.2, blue: 0.055)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(files ? "本机文件" : "系统照片")
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right").font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(Darkroom.theater)
            .font(.system(size: 18, weight: .semibold))
            .padding(.horizontal, 17)
            .padding(.top, 16)

            Image(systemName: files ? "folder.fill" : "photo.on.rectangle.angled.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, accent)
                .font(.system(size: 78))
                .shadow(color: accent.opacity(0.46), radius: 14, y: 8)
                .frame(maxWidth: .infinity)
                .rotationEffect(.degrees((files ? -1 : 1) * (hovered && !reduceMotion ? 3 : 12)))
                .scaleEffect(hovered && !reduceMotion ? 1.08 : 1)
                .offset(y: reduceMotion ? 5 : (appeared ? (hovered ? -1 : 5) : 70))
                .animation(reduceMotion ? nil : .spring(duration: 0.53, bounce: 0.16)
                    .delay(files ? 0 : 0.085), value: appeared)
                .animation(reduceMotion ? nil : .journalGlide, value: hovered)
        }
        .frame(maxWidth: .infinity, minHeight: 152, maxHeight: 152, alignment: .topLeading)
        .background(LinearGradient(colors: sky, startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(hovered ? 1 : 0.6), lineWidth: 1))
        .contentShape(shape)
        .onAppear { appeared = true }
        .onHover { hovered = $0 }
    }
}

extension FocusedValues {
    @Entry var librarySection: Binding<LibrarySection>?
    @Entry var libraryPath: Binding<[AppRoute]>?
    @Entry var libraryImport: Binding<Bool>?
}

struct LibraryCommands: Commands {
    @FocusedValue(\.librarySection) private var selection
    @FocusedValue(\.libraryPath) private var path
    @FocusedValue(\.libraryImport) private var importPresentation

    var body: some Commands {
        CommandMenu("资料库") {
            ForEach(LibrarySection.allCases) { item in
                Button(item.rawValue) { selection?.wrappedValue = item }
                    .keyboardShortcut(item.shortcutKey, modifiers: .command)
                    .disabled(selection == nil)
            }

            Divider()

            Button("导入照片…") { importPresentation?.wrappedValue = true }
                .keyboardShortcut("i", modifiers: .command)
                .disabled(importPresentation == nil)

            Button("返回上一页") {
                if let path, !path.wrappedValue.isEmpty { path.wrappedValue.removeLast() }
            }
            .keyboardShortcut("[", modifiers: .command)
            .disabled(path?.wrappedValue.isEmpty != false)
        }
    }
}

#Preview {
    ContentView()
        .environment(JourneyLibrary())
        .environment(MemoryCenter())
        .environment(SystemPhotoLibrary())
}
