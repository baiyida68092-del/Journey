import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.jpeg, .heic, .data] }
    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Full-Window Immersive Darkroom Photo Viewer & Non-Destructive Color Grading Studio.
struct PhotoViewer: View {
    private enum SidePanel: Equatable {
        case none
        case info
        case edit
    }

    @Environment(JourneyLibrary.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var hasKeyboardFocus: Bool

    @State private var index: Int
    @State private var chromeHidden = false
    @State private var panel: SidePanel
    @State private var initialRecipe: PhotoRecipe = .default
    @State private var draft: PhotoRecipe = .default
    @State private var showsDiscardConfirmation = false
    @State private var isComparingOriginal = false
    @State private var isSplitComparing = false
    @State private var comparisonPosition: CGFloat = 0.5
    @State private var similaritySource: PhotoContext?
    @State private var pendingSimilarSelection: PhotoSelection?
    @State private var stepDirection = 0
    @State private var edgeBounceOffset: CGFloat = 0
    @GestureState(resetTransaction: Transaction(animation: .journalSnap))
    private var swipeOffset: CGFloat = 0

    // Zoom & pan
    @State private var zoomScale: CGFloat = 1.0
    @State private var baseZoomScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var panAnchor: CGSize = .zero

    // Spatial Depth mode
    @State private var isSpatialActive = false
    @State private var spatialParallax = CGSize.zero
    @State private var depthImage: Image?
    @State private var spatialPhotoCG: CGImage?
    @State private var hasPlayedSpatialIntro = false

    // Export
    @State private var exportDoc: ExportDocument?
    @State private var exportType: UTType = .jpeg
    @State private var exportFilename = "photo"
    @State private var showsExporter = false
    @State private var isExporting = false

    private let sequence: [PhotoContext]
    private let startsInSpatial: Bool
    let onClose: () -> Void

    init(selection: PhotoSelection, onClose: @escaping () -> Void) {
        sequence = selection.sequence
        startsInSpatial = selection.initialSpatial
        self.onClose = onClose
        _index = State(initialValue: selection.index)
        let mapped: SidePanel = switch selection.initialPanel {
        case .none: .none
        case .info: .info
        case .edit: .edit
        }
        _panel = State(initialValue: mapped)
    }

    private var current: PhotoContext {
        context(at: max(0, min(sequence.count - 1, index)))
    }

    private func context(at position: Int) -> PhotoContext {
        let original = sequence[position]
        guard original.photo.systemAssetID != nil else { return original }
        return library.catalog.context(for: original.id) ?? original
    }

    private var isFavorite: Bool {
        library.favorites.contains(current.id)
    }

    private var isEditing: Bool {
        panel == .edit
    }

    private var hasUnsavedChanges: Bool {
        draft != initialRecipe
    }

    private var activeRecipe: PhotoRecipe {
        if isEditing {
            return isComparingOriginal ? .default : draft
        }
        return library.recipe(for: current.id)
    }

    private var adjustmentParameters: [PhotoRecipe.Parameter] {
        PhotoRecipe.Parameter.allCases.filter { $0 != .lookStrength || draft.preset != .auto }
    }

    private var effectiveHDR: Bool {
        if isEditing && isComparingOriginal { return false }
        if isEditing { return library.hdrEnabled && draft.hdr > 0 }
        return library.hdrEnabled && activeRecipe.hdr > 0
    }

    private var subtitleText: String {
        var parts = [current.journeyName]
        if let day = current.day {
            parts.append(EditorialDate.monthDay(day))
        }
        if current.day != nil, let raw = current.place, let place = Journey.displayPlace(raw),
           !current.journeyName.contains(place) {
            parts.append(place)
        }
        return EditorialDate.join(parts)
    }

    private var showsChrome: Bool { !chromeHidden || panel != .none }

    var body: some View {
        #if os(macOS)
        viewerNavigationContent
        #else
        NavigationStack { viewerNavigationContent }
        #endif
    }

    private var viewerNavigationContent: some View {
        viewerStage
        .navigationTitle(showsChrome ? (isEditing ? "调色" : current.photo.name) : "")
        #if !os(visionOS)
        .navigationSubtitle(showsChrome ? subtitleText : "")
        #endif
        #if os(macOS)
        .navigationBarBackButtonHidden(isEditing)
        .toolbarVisibility(showsChrome ? .automatic : .hidden, for: .automatic)
        #elseif os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(showsChrome ? .visible : .hidden, for: .navigationBar)
        #endif
        .toolbar {
            if showsChrome {
                viewerToolbar
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            let saved = library.recipe(for: current.id)
            initialRecipe = saved
            draft = saved
            if startsInSpatial && current.photo.isSpatialCapable {
                toggleSpatialMode()
            }
        }
    }

    private var viewerStage: some View {
        GeometryReader { proxy in
            let isCompact = proxy.size.width < 820

            ZStack {
                Darkroom.void.ignoresSafeArea()

                VStack(spacing: 0) {
                    if isCompact {
                        VStack(spacing: 0) {
                            photoStage(isCompact: true)
                            if panel == .edit {
                                compactQuickEditDeck
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, 12)
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                            } else if panel == .info {
                                desktopSideCard(hugContent: false)
                                    .frame(maxHeight: min(340, proxy.size.height * 0.44))
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, 12)
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                        }
                    } else {
                        HStack(alignment: .center, spacing: 0) {
                            VStack(spacing: 0) {
                                photoStage(isCompact: false)
                                if isEditing {
                                    HStack(spacing: 8) {
                                        Text(current.photo.name)
                                            .font(.system(size: Darkroom.Typo.caption, weight: .medium))
                                            .foregroundStyle(Darkroom.inkSecondary)
                                        Text("\(index + 1) / \(sequence.count)")
                                            .font(.system(size: Darkroom.Typo.caption).monospacedDigit())
                                            .foregroundStyle(Darkroom.inkMuted)
                                    }
                                    .padding(.bottom, 16)
                                }
                            }
                            if panel != .none {
                                desktopSideCard(hugContent: panel == .edit)
                                    .frame(width: 318)
                                    .padding(.vertical, 16)
                                    .padding(.trailing, 18)
                                    .transition(.move(edge: .trailing).combined(with: .opacity))
                            }
                        }
                    }
                }

                // Bottom Filmstrip Scrubber or Spatial Horizon Pill (Watch Mode)
                if showsChrome && panel != .edit && !(isCompact && panel == .info) {
                    VStack {
                        Spacer()
                        if isSpatialActive && !reduceMotion {
                            spatialHorizonPill
                                .padding(.bottom, 18)
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
                        } else if sequence.count > 1 {
                            floatingFilmstripScrubber
                                .padding(.horizontal, 16)
                                .padding(.bottom, 16)
                                .transition(.opacity.combined(with: .offset(y: 8)))
                        }
                    }
                }

                // Instantaneous Darkroom "原片对照" badge while holding Compare
                if isEditing && isComparingOriginal {
                    VStack {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Darkroom.amber)
                                .frame(width: 6, height: 6)
                            Text("原片对照（未叠加调色）")
                                .font(.system(size: Darkroom.Typo.caption, weight: .semibold))
                                .foregroundStyle(Darkroom.ink)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6.5)
                        .background(Darkroom.elevated.opacity(0.95), in: Capsule())
                        .overlay(Capsule().strokeBorder(Darkroom.amberBorder, lineWidth: Darkroom.hairlineWidth))
                        .padding(.top, 12)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.20), value: showsChrome)
            .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: panel)
            .animation(reduceMotion ? nil : .snappy(duration: 0.20), value: isSpatialActive)
        }
        .task(id: index) {
            await prewarmNeighbors(around: index)
        }
        .task(id: isSpatialActive ? current.id : nil) {
            guard isSpatialActive else { return }
            await prepareSpatialImage()
        }
        #if os(macOS)
        .task {
            await Task.yield()
            hasKeyboardFocus = true
        }
        #endif
        .onChange(of: index) {
            resetTransform()
            isSpatialActive = false
            spatialParallax = .zero
            spatialPhotoCG = nil
            depthImage = nil
            isComparingOriginal = false
            isSplitComparing = false
            let saved = library.recipe(for: current.id)
            initialRecipe = saved
            draft = saved
        }
        .alert("放弃本次调色？", isPresented: $showsDiscardConfirmation) {
            Button("继续调色", role: .cancel) {}
            Button("放弃修改", role: .destructive, action: cancelEdit)
        } message: {
            Text("本次调整将丢失。")
        }
        .sheet(item: $similaritySource, onDismiss: openSimilarSelection) { source in
            PhotoSimilaritySheet(source: source) { selection in
                pendingSimilarSelection = selection
            }
        }
        .fileExporter(
            isPresented: $showsExporter,
            document: exportDoc,
            contentType: exportType,
            defaultFilename: exportFilename
        ) { result in
            if case .success = result {
                library.showToast("成片已导出")
            }
        }
        #if os(macOS)
        .focusable()
        .focusEffectDisabled()
        .focused($hasKeyboardFocus)
        .defaultFocus($hasKeyboardFocus, true)
        .onKeyPress(phases: [.down, .repeat]) { press in
            guard similaritySource == nil, !showsExporter else { return .ignored }
            if isSpatialActive && !reduceMotion {
                if press.key == .leftArrow {
                    withAnimation(.spring(duration: 0.26, bounce: 0.12)) {
                        spatialParallax = CGSize(width: -0.92, height: 0)
                    }
                    return .handled
                } else if press.key == .rightArrow {
                    withAnimation(.spring(duration: 0.26, bounce: 0.12)) {
                        spatialParallax = CGSize(width: 0.92, height: 0)
                    }
                    return .handled
                }
            }
            if press.phase == .down && !isEditing && !isSpatialActive {
                if press.key == .leftArrow {
                    step(-1)
                    return .handled
                } else if press.key == .rightArrow {
                    step(1)
                    return .handled
                }
            }
            return .ignored
        }
        .onKeyPress(phases: .up) { press in
            if isSpatialActive && (press.key == .leftArrow || press.key == .rightArrow) {
                withAnimation(.spring(duration: 0.42, bounce: 0.16)) {
                    spatialParallax = .zero
                }
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.space) {
            guard panel == .none && !isSpatialActive else { return .ignored }
            withAnimation(.snappy(duration: 0.20)) { chromeHidden.toggle() }
            return .handled
        }
        .onKeyPress(.escape) {
            guard !showsDiscardConfirmation else { return .ignored }
            if isSpatialActive {
                withAnimation(.snappy(duration: 0.20)) {
                    isSpatialActive = false
                    spatialParallax = .zero
                }
            } else if zoomScale > 1.05 {
                resetTransform()
            } else if chromeHidden {
                withAnimation(.snappy(duration: 0.20)) { chromeHidden = false }
            } else if isEditing {
                requestCancelEdit()
            } else if panel != .none {
                withAnimation(.snappy(duration: 0.20)) { panel = .none }
            } else {
                onClose()
            }
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "fFeEiIhH=+-0")) { press in
            let ch = press.characters.lowercased()
            if ch == "f", !isEditing {
                library.toggleFavorite(current.id)
                return .handled
            }
            if ch == "e", !isEditing {
                openEdit()
                return .handled
            }
            if ch == "i", !isEditing {
                withAnimation(.snappy(duration: 0.22)) {
                    chromeHidden = false
                    panel = panel == .info ? .none : .info
                }
                return .handled
            }
            if ch == "h", !isEditing, current.photo.isHDRCapable {
                library.toggleHDR()
                return .handled
            }
            if (ch == "=" || ch == "+"), !isSpatialActive {
                stepZoom(multiplier: 1.35)
                return .handled
            }
            if ch == "-", !isSpatialActive {
                stepZoom(multiplier: 1.0 / 1.35)
                return .handled
            }
            if ch == "0", !isSpatialActive {
                resetTransform()
                return .handled
            }
            return .ignored
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "pPxXuUvV12345")) { press in
            guard similaritySource == nil, !showsExporter,
                  press.modifiers.intersection([.command, .control, .option]).isEmpty
            else { return .ignored }
            let key = press.characters.lowercased()
            if isEditing && key == "v" {
                toggleSplitComparison()
                return .handled
            }
            guard !isEditing, !isSpatialActive else { return .ignored }

            switch key {
            case "p": library.setDecision(.picked, for: [current.id])
            case "x": library.setDecision(.skipped, for: [current.id])
            case "u": library.setDecision(.unreviewed, for: [current.id])
            default:
                guard let rating = Int(key) else { return .ignored }
                library.setRating(rating, for: [current.id])
                return .handled
            }
            if press.modifiers.contains(.shift), index + 1 < sequence.count { step(1) }
            return .handled
        }
        .onKeyPress(phases: [.down, .up]) { press in
            guard isEditing, !isSplitComparing, press.characters.lowercased() == "m" else { return .ignored }
            isComparingOriginal = (press.phase == .down)
            return .handled
        }
        #endif
    }

    @ToolbarContentBuilder
    private var viewerToolbar: some ToolbarContent {
        if isEditing {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消", role: .cancel, action: requestCancelEdit)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存修改", systemImage: "checkmark", action: saveEdit)
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!hasUnsavedChanges)
            }
        } else {
            #if !os(macOS)
            ToolbarItem(placement: .cancellationAction) {
                Button("关闭照片", systemImage: "xmark", action: onClose)
                    .accessibilityIdentifier("viewer-close")
            }
            #endif
            ToolbarItemGroup(placement: .primaryAction) {
                Button(
                    isFavorite ? "取消收藏" : "收藏照片",
                    systemImage: isFavorite ? "heart.fill" : "heart"
                ) {
                    library.toggleFavorite(current.id)
                }
                .tint(isFavorite ? Darkroom.heartRed : nil)
                .help(isFavorite ? "取消收藏 (F)" : "收藏照片 (F)")

                Button(
                    panel == .info ? "关闭照片信息" : "照片信息",
                    systemImage: panel == .info ? "info.circle.fill" : "info.circle"
                ) {
                    panel = panel == .info ? .none : .info
                }
                .help("照片信息与导出 (I)")
                .accessibilityAddTraits(panel == .info ? .isSelected : [])

                Button("调色", systemImage: "slider.horizontal.3", action: openEdit)
                    .help("调色 (E)")
                    .accessibilityIdentifier("viewer-edit")

                reviewMenu
            }
        }
    }

    private var reviewMenu: some View {
        let review = library.review(for: current.id)
        let symbol = review.decision == .unreviewed && review.rating > 0 ? "star.fill" : review.decision.symbol

        return Menu("更多照片操作", systemImage: symbol) {
            PhotoReviewActions(photoID: current.id)
            Divider()
            Menu("加入专辑", systemImage: "rectangle.stack.badge.plus") {
                ForEach(JourneyAlbum.allCases) { album in
                    Button(album.rawValue, systemImage: album.symbol) {
                        library.setAlbumMembership(true, in: album, ids: [current.id])
                    }
                }
            }
            Button("寻找相似照片", systemImage: "photo.on.rectangle.angled") {
                similaritySource = current
            }

            if current.photo.isHDRCapable {
                Button(
                    library.hdrEnabled ? "关闭 HDR" : "开启 HDR",
                    systemImage: library.hdrEnabled ? "sun.max.fill" : "sun.max"
                ) {
                    library.toggleHDR()
                }
            }

            if current.photo.isSpatialCapable {
                Button(
                    isSpatialActive ? "退出空间回看" : "开启空间回看",
                    systemImage: "cube.transparent",
                    action: toggleSpatialMode
                )
            }
        }
        .help("挑片、相似照片与显示选项")
        .accessibilityValue(review.rating > 0 ? "\(review.decision.title)，\(review.rating) 星" : review.decision.title)
        .accessibilityIdentifier("viewer-review")
    }

    private func openSimilarSelection() {
        if let selection = pendingSimilarSelection {
            pendingSimilarSelection = nil
            library.openViewer(selection)
        } else {
            restoreKeyboardFocus()
        }
    }

    // MARK: - Full-Bleed Photo Stage

    private func photoStage(isCompact: Bool) -> some View {
        GeometryReader { stageGeo in
            ZStack {
                if isSpatialActive && !reduceMotion, let photoCG = spatialPhotoCG, let depthImage {
                    let shiftX = Float(spatialParallax.width * 0.022)
                    let shiftY = Float(spatialParallax.height * 0.012)
                    Image(decorative: photoCG, scale: 1)
                        .resizable()
                        .allowedDynamicRange(effectiveHDR ? .high : .standard)
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: Darkroom.Radius.medium, style: .continuous))
                        .layerEffect(
                            ShaderLibrary.spatialParallax(
                                .float2(Float(stageGeo.size.width), Float(stageGeo.size.height)),
                                .float2(shiftX, shiftY),
                                .image(depthImage)
                            ),
                            maxSampleOffset: CGSize(width: 48, height: 32)
                        )
                        .padding(.horizontal, 24)
                        .padding(.top, 16)
                        .padding(.bottom, 64)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let travelX = max(120, stageGeo.size.width * 0.24)
                                    let travelY = max(120, stageGeo.size.height * 0.28)
                                    let nx = max(-1.0, min(1.0, value.translation.width / travelX))
                                    let ny = max(-0.65, min(0.65, value.translation.height / travelY))
                                    withAnimation(.interactiveSpring(response: 0.16, dampingFraction: 0.86)) {
                                        spatialParallax = CGSize(width: nx, height: ny)
                                    }
                                }
                                .onEnded { _ in
                                    withAnimation(.spring(duration: 0.44, bounce: 0.16)) {
                                        spatialParallax = .zero
                                    }
                                }
                        )
                } else if isEditing && isSplitComparing && !isComparingOriginal {
                    SplitComparisonStage(
                        photo: current.photo,
                        source: current.photo.imageSource(archiveFolder: library.archiveFolder),
                        recipe: draft,
                        allowHDR: effectiveHDR,
                        position: $comparisonPosition
                    )
                    .padding(.horizontal, isCompact ? 12 : 28)
                    .padding(.vertical, 12)
                } else {
                    JourneyImage(
                        source: current.photo.imageSource(archiveFolder: library.archiveFolder),
                        limit: 2560,
                        contentMode: .fit,
                        recipe: activeRecipe,
                        allowHDR: effectiveHDR,
                        dynamicRange: .high
                    )
                    .scaleEffect(zoomScale)
                    .offset(x: panOffset.width + swipeOffset + edgeBounceOffset, y: panOffset.height)
                    .id(current.id)
                    .transition(
                        reduceMotion
                            ? .identity
                            : .asymmetric(
                                insertion: .offset(x: CGFloat(stepDirection * 10)).combined(with: .opacity),
                                removal: .opacity
                            )
                    )
                    .padding(.horizontal, chromeHidden ? 0 : (isCompact ? 12 : 28))
                    .padding(.top, chromeHidden ? 0 : 12)
                    .padding(.bottom, chromeHidden ? 0 : (isEditing ? 12 : (sequence.count > 1 ? 66 : 16)))
                    .contentShape(Rectangle())
                    .highPriorityGesture(
                        TapGesture(count: 2).onEnded {
                            withAnimation(.spring(duration: 0.30, bounce: 0.10)) {
                                if zoomScale > 1.05 {
                                    zoomScale = 1.0
                                    baseZoomScale = 1.0
                                    panOffset = .zero
                                    panAnchor = .zero
                                } else {
                                    zoomScale = 2.2
                                    baseZoomScale = 2.2
                                    panOffset = .zero
                                    panAnchor = .zero
                                }
                            }
                        }
                    )
                    .onTapGesture {
                        guard panel == .none && zoomScale <= 1.05 else { return }
                        withAnimation(.snappy(duration: 0.20)) {
                            chromeHidden.toggle()
                        }
                    }
                    .gesture(
                        MagnifyGesture()
                            .onChanged { value in
                                let proposed = max(0.85, min(5.0, baseZoomScale * value.magnification))
                                zoomScale = proposed
                                panOffset = clampedPan(panOffset, scale: proposed, in: stageGeo.size)
                            }
                            .onEnded { _ in
                                let settled = zoomScale < 1.06 ? 1.0 : min(4.5, zoomScale)
                                withAnimation(.spring(duration: 0.28, bounce: 0.10)) {
                                    zoomScale = settled
                                    baseZoomScale = settled
                                    panOffset = clampedPan(panOffset, scale: settled, in: stageGeo.size)
                                    panAnchor = panOffset
                                }
                            }
                    )
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 12, coordinateSpace: .global)
                            .updating($swipeOffset) { drag, translation, transaction in
                                guard !reduceMotion, !isEditing, zoomScale <= 1.05, sequence.count > 1,
                                      let direction = PhotoSwipeMotion.direction(for: drag.translation)
                                else {
                                    translation = 0
                                    return
                                }
                                transaction.animation = nil
                                translation = PhotoSwipeMotion.offset(
                                    for: drag.translation.width,
                                    canTurn: sequence.indices.contains(index + direction)
                                )
                            }
                            .onChanged { drag in
                                guard zoomScale > 1.05 else { return }
                                let proposed = CGSize(
                                    width: panAnchor.width + drag.translation.width,
                                    height: panAnchor.height + drag.translation.height
                                )
                                panOffset = clampedPan(proposed, scale: zoomScale, in: stageGeo.size)
                            }
                            .onEnded { drag in
                                if zoomScale > 1.05 {
                                    panAnchor = panOffset
                                } else if !isEditing,
                                          let direction = PhotoSwipeMotion.direction(for: drag.translation, minimumDistance: 44) {
                                    selectPhoto(at: index + direction)
                                }
                            }
                    )
                }

                // Edge Step Chevrons
                if !chromeHidden && !isEditing && !isSpatialActive && sequence.count > 1 && zoomScale <= 1.05 {
                    HStack {
                        DarkroomCircleButton(symbol: "chevron.left", label: "上一张 (←)", size: 36) {
                            step(-1)
                        }
                        .opacity(index > 0 ? 0.94 : 0.28)

                        Spacer()

                        DarkroomCircleButton(symbol: "chevron.right", label: "下一张 (→)", size: 36) {
                            step(1)
                        }
                        .opacity(index < sequence.count - 1 ? 0.94 : 0.28)
                    }
                    .padding(.horizontal, 18)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
    }

    // MARK: - Bottom Filmstrip & Spatial Horizon

    private let thumbnailTarget = CGSize(width: 52, height: 44)
    private let thumbnailGap: CGFloat = 4
    private let thumbnailLensRadius: CGFloat = 10

    private var floatingFilmstripScrubber: some View {
        let stripWidth = CGFloat(sequence.count) * (thumbnailTarget.width + thumbnailGap) - thumbnailGap + 4

        return HStack(spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: thumbnailGap) {
                        ForEach(sequence.indices, id: \.self) { position in
                            thumbnail(at: position)
                        }
                    }
                    .background(alignment: .leading) {
                        JourneySlidingLens(
                            outline: RoundedRectangle(cornerRadius: thumbnailLensRadius),
                            index: index,
                            size: thumbnailTarget,
                            spacing: thumbnailGap
                        )
                    }
                    .padding(.horizontal, 2)
                }
                .scrollIndicators(.never, axes: .horizontal)
                .frame(maxWidth: min(520, stripWidth), maxHeight: thumbnailTarget.height)
                .onChange(of: index, initial: true) { previous, selected in
                    withAnimation(reduceMotion || previous == selected ? nil : .journalSnap) {
                        proxy.scrollTo(current.id, anchor: .center)
                    }
                }
            }

            Rectangle()
                .fill(Darkroom.hairline)
                .frame(width: Darkroom.hairlineWidth, height: 16)
                .accessibilityHidden(true)

            Text("\(index + 1) / \(sequence.count)")
                .font(.system(size: Darkroom.Typo.caption, weight: .medium).monospacedDigit())
                .foregroundStyle(Darkroom.inkSecondary)
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(index + 1)))
                .animation(reduceMotion ? nil : .journalSnap, value: index)
                .fixedSize()
                .padding(.trailing, 6)
                .accessibilityLabel("第 \(index + 1) 张，共 \(sequence.count) 张")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .modifier(JourneyGlassCapsule())
    }

    private func thumbnail(at position: Int) -> some View {
        let context = context(at: position)
        let isCurrent = position == index

        return Button {
            selectPhoto(at: position)
        } label: {
            JourneyImage(
                source: context.photo.imageSource(archiveFolder: library.archiveFolder),
                limit: 160,
                recipe: library.recipe(for: context.id)
            )
            .frame(width: 44, height: 34)
            .clipShape(.rect(cornerRadius: Darkroom.Radius.concentric(outer: thumbnailLensRadius, inset: 4)))
            .opacity(isCurrent ? 1 : 0.72)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isCurrent)
            .frame(width: thumbnailTarget.width, height: thumbnailTarget.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(DarkroomPressStyle(scale: 0.96))
        .accessibilityLabel(context.photo.name)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("viewer-thumbnail-\(context.id)")
        .id(context.id)
    }

    private var spatialHorizonPill: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "cube.transparent")
                    .font(.system(size: Darkroom.Typo.caption, weight: .semibold))
                    .foregroundStyle(Darkroom.amber)
                Text("空间视角")
                    .font(.system(size: Darkroom.Typo.caption, weight: .medium))
                    .foregroundStyle(Darkroom.ink)
            }

            GeometryReader { geo in
                let w = geo.size.width
                let pos = max(6, min(w - 6, w * ((spatialParallax.width + 1.0) * 0.5)))
                ZStack(alignment: .leading) {
                    Capsule().fill(Radix.whiteA(3)).frame(height: 3)
                    Rectangle().fill(Radix.whiteA(5)).frame(width: 1.5, height: 9).position(x: w / 2, y: geo.size.height / 2)
                    Circle().fill(Darkroom.amber).frame(width: 8, height: 8).position(x: pos, y: geo.size.height / 2)
                }
            }
            .frame(width: 92, height: 14)

            Text(String(format: "%+.1f°", spatialParallax.width * 6.5))
                .font(.system(size: Darkroom.Typo.caption, weight: .medium, design: .monospaced))
                .foregroundStyle(Darkroom.inkSecondary)
                .frame(width: 42, alignment: .trailing)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 8.5)
        .background(Darkroom.panelFill, in: Capsule())
        .overlay(Capsule().strokeBorder(Darkroom.hairlineStrong, lineWidth: Darkroom.hairlineWidth))
    }

    // MARK: - Content-Hugging Desktop Darkroom Inspector (No empty bottom black void!)

    @ViewBuilder
    private func desktopSideCard(hugContent: Bool) -> some View {
        let cardContent = Group {
            if panel == .edit {
                desktopQuickEditContent
            } else if panel == .info {
                photoInfoContent
            }
        }

        if hugContent {
            cardContent
                .background(Darkroom.panelFill, in: RoundedRectangle(cornerRadius: Darkroom.Radius.large, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Darkroom.Radius.large, style: .continuous)
                        .strokeBorder(Darkroom.hairlineStrong, lineWidth: Darkroom.hairlineWidth)
                )
        } else {
            ScrollView(showsIndicators: false) {
                cardContent
            }
            .scrollIndicators(.never, axes: .vertical)
            .background(Darkroom.panelFill, in: RoundedRectangle(cornerRadius: Darkroom.Radius.large, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Darkroom.Radius.large, style: .continuous)
                    .strokeBorder(Darkroom.hairlineStrong, lineWidth: Darkroom.hairlineWidth)
            )
        }
    }

    private var desktopQuickEditContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("调色")
                    .font(.system(size: Darkroom.Typo.title, weight: .semibold))
                    .foregroundStyle(Darkroom.ink)
                Spacer()
                Text(draft.isDefault ? "自动默认" : "已调整")
                    .font(.system(size: Darkroom.Typo.caption, weight: .semibold))
                    .foregroundStyle(draft.isDefault ? Darkroom.inkMuted : Darkroom.amberBright)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(draft.isDefault ? Radix.whiteA(1) : Darkroom.amberSoft, in: Capsule())
            }

            LiveLuminanceHistogramView(
                source: current.photo.imageSource(archiveFolder: library.archiveFolder),
                recipe: isComparingOriginal ? .default : draft,
                compareOriginal: isComparingOriginal
            )

            VStack(alignment: .leading, spacing: 8) {
                Text("风格外观")
                    .font(.system(size: Darkroom.Typo.caption, weight: .semibold))
                    .foregroundStyle(Darkroom.inkSecondary)

                HStack(spacing: 8) {
                    ForEach(PhotoPreset.allCases) { preset in
                        let selected = draft.preset == preset
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                draft.preset = preset
                            }
                        } label: {
                            VStack(spacing: 6) {
                                JourneyImage(
                                    source: current.photo.imageSource(archiveFolder: library.archiveFolder),
                                    limit: 200,
                                    recipe: PhotoRecipe(
                                        preset: preset,
                                        exposure: draft.exposure,
                                        highlights: draft.highlights,
                                        shadows: draft.shadows,
                                        hdr: draft.hdr,
                                        lookStrength: draft.lookStrength
                                    )
                                )
                                .aspectRatio(1.38, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: Darkroom.Radius.small, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: Darkroom.Radius.small, style: .continuous)
                                        .strokeBorder(selected ? Darkroom.amber : Darkroom.hairline, lineWidth: Darkroom.hairlineWidth)
                                )

                                Text(preset.title)
                                    .font(.system(size: Darkroom.Typo.caption, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? Darkroom.ink : Darkroom.inkSecondary)
                            }
                        }
                        .buttonStyle(DarkroomPressStyle(scale: 0.97))
                    }
                }
            }

            Rectangle()
                .fill(Darkroom.hairline)
                .frame(height: Darkroom.hairlineWidth)

            VStack(alignment: .leading, spacing: 13) {
                ForEach(adjustmentParameters) { param in
                    DarkroomAdjustmentSlider(
                        parameter: param,
                        value: Binding(
                            get: { draft[param] },
                            set: { draft[param] = $0 }
                        )
                    )
                }
            }

            Rectangle()
                .fill(Darkroom.hairline)
                .frame(height: Darkroom.hairlineWidth)

            compareAndResetBar
        }
        .padding(18)
    }

    // MARK: - Compact Quick Edit Controls

    private var compactQuickEditDeck: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    presetPicker
                        .pickerStyle(.segmented)
                        .fixedSize()
                    presetPicker.pickerStyle(.menu)
                }
                .labelsHidden()

                Spacer(minLength: 4)
                resetAdjustmentsButton(compact: true)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 10) {
                ForEach(adjustmentParameters) { param in
                    DarkroomAdjustmentSlider(
                        parameter: param,
                        value: Binding(
                            get: { draft[param] },
                            set: { draft[param] = $0 }
                        ),
                        compact: true
                    )
                }
            }

            HStack(spacing: 8) {
                originalCompareToggle(compact: true)
                splitCompareToggle(compact: true)
                Spacer()
            }
        }
        .padding(14)
        .background(Darkroom.panelFill, in: RoundedRectangle(cornerRadius: Darkroom.Radius.large, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Darkroom.Radius.large, style: .continuous).strokeBorder(Darkroom.hairlineStrong, lineWidth: Darkroom.hairlineWidth))
    }

    private var presetPicker: some View {
        Picker("风格外观", selection: $draft.preset) {
            ForEach(PhotoPreset.allCases) { preset in
                Text(preset.title).tag(preset)
            }
        }
    }

    private var compareAndResetBar: some View {
        HStack(spacing: 8) {
            originalCompareToggle(compact: false)
            splitCompareToggle(compact: false)
            resetAdjustmentsButton(compact: false)
        }
    }

    private func resetAdjustmentsButton(compact: Bool) -> some View {
        Button {
            draft = .default
        } label: {
            if compact {
                Image(systemName: "arrow.counterclockwise")
            } else {
                Label("恢复自动", systemImage: "arrow.counterclockwise")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(compact ? .small : .regular)
        .accessibilityLabel("恢复自动调色")
        .help("恢复自动调色")
        .disabled(draft.isDefault)
    }

    private func originalCompareToggle(compact: Bool) -> some View {
        Toggle(isOn: $isComparingOriginal) {
            Label("查看原片", systemImage: "circle.lefthalf.filled")
        }
        .toggleStyle(.button)
        .controlSize(compact ? .small : .regular)
        .disabled(isSplitComparing)
        #if os(macOS)
        .help("查看原片，也可按住 M 键临时查看")
        #endif
    }

    private func splitCompareToggle(compact: Bool) -> some View {
        let selection = Binding(
            get: { isSplitComparing },
            set: { if $0 != isSplitComparing { toggleSplitComparison() } }
        )
        return Toggle(isOn: selection) {
            Label("分屏对比", systemImage: "rectangle.split.2x1")
        }
        .toggleStyle(.button)
        .controlSize(compact ? .small : .regular)
        #if os(macOS)
        .help("拖动分界线比较原片和当前调整 (V)")
        #endif
        .accessibilityIdentifier("viewer-split")
    }

    // MARK: - Photo Info & Export Inspector

    private var photoInfoContent: some View {
        let p = current.photo
        let journey = current.journeyID.flatMap { library.journey(for: $0) }
        let isCover = journey.map { library.coverPhoto(for: $0)?.id == p.id } ?? false
        let hdrLabel: String = {
            if p.isHDRCapable {
                if library.hasCustomEdit(for: p.id) { return "HDR 成片" }
                return library.hdrEnabled ? "高动态范围（HDR）" : "标准亮度预览"
            }
            return "标准动态范围 (SDR)"
        }()

        let formatLabel: String = {
            if let fmt = p.format, !fmt.isEmpty {
                return p.isHDRCapable ? "\(fmt)（HDR）" : fmt
            }
            let ext = p.imageURL(archiveFolder: library.archiveFolder)?.pathExtension.uppercased() ?? "照片"
            return p.isHDRCapable ? "\(ext)（HDR）" : ext
        }()

        let rows: [(String, String)] = [
            ("拍摄日期", current.day.map { EditorialDate.fullChinese($0) } ?? ""),
            ("地点", (current.place == "本机归档" ? nil : current.place) ?? ""),
            ("所属旅程", current.journeyName),
            ("拍摄器材", p.device ?? ""),
            ("像素尺寸", (p.width != nil && p.height != nil) ? "\(p.width!) × \(p.height!)" : ""),
            ("动态范围", hdrLabel),
            ("调色状态", library.recipe(for: p.id).summary),
            ("挑片", library.review(for: p.id).decision.title),
            ("星级", library.review(for: p.id).rating > 0 ? "\(library.review(for: p.id).rating) 星" : ""),
            ("文件格式", formatLabel),
        ].filter { !$0.1.isEmpty }

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("照片信息")
                    .font(.system(size: Darkroom.Typo.title, weight: .semibold))
                    .foregroundStyle(Darkroom.ink)
                Spacer()
                DarkroomCircleButton(symbol: "xmark", label: "关闭信息面板", size: 26) {
                    withAnimation(.snappy(duration: 0.20)) { panel = .none }
                }
            }

            VStack(spacing: 10) {
                ForEach(rows, id: \.0) { label, value in
                    HStack(alignment: .firstTextBaseline) {
                        Text(label)
                            .font(.system(size: Darkroom.Typo.caption))
                            .foregroundStyle(Darkroom.inkMuted)
                        Spacer(minLength: 10)
                        Text(value)
                            .font(.system(size: Darkroom.Typo.caption, weight: .medium).monospacedDigit())
                            .foregroundStyle(Darkroom.ink)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
            .padding(13)
            .background(Darkroom.surface, in: RoundedRectangle(cornerRadius: Darkroom.Radius.medium, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Darkroom.Radius.medium, style: .continuous).strokeBorder(Darkroom.hairline, lineWidth: Darkroom.hairlineWidth))

            if let colors = p.colors, !colors.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("主色")
                        .font(.system(size: Darkroom.Typo.caption, weight: .semibold))
                        .foregroundStyle(Darkroom.inkSecondary)

                    HStack(spacing: 8) {
                        ForEach(colors, id: \.self) { hex in
                            Button {
                                Darkroom.copyToPasteboard(hex.uppercased())
                                library.showToast("已复制色值 \(hex.uppercased())")
                            } label: {
                                RoundedRectangle(cornerRadius: Darkroom.Radius.small, style: .continuous)
                                    .fill(Darkroom.color(hex: hex))
                                    .frame(height: 28)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: Darkroom.Radius.small, style: .continuous)
                                            .strokeBorder(Radix.whiteA(4), lineWidth: Darkroom.hairlineWidth)
                                    )
                            }
                            .buttonStyle(DarkroomPressStyle(scale: 0.94))
                            .help("复制 \(hex.uppercased())")
                        }
                    }
                }
            }

            if let journey {
                DarkroomCapsuleButton(
                    title: isCover ? "当前已是这趟旅程的封面" : "设为旅程封面",
                    symbol: isCover ? "checkmark.circle.fill" : "photo.badge.checkmark",
                    prominence: isCover ? .subtle : .standard
                ) {
                    library.setCoverPhoto(p.id, for: journey.id)
                }
                .disabled(isCover)
            }

            DarkroomCapsuleButton(title: "寻找相似照片", symbol: "photo.on.rectangle.angled") {
                similaritySource = current
            }

            Rectangle()
                .fill(Darkroom.hairline)
                .frame(height: Darkroom.hairlineWidth)

            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("导出成片")
                        .font(.system(size: Darkroom.Typo.caption, weight: .semibold))
                        .foregroundStyle(Darkroom.inkSecondary)
                    if isExporting {
                        ProgressView().controlSize(.mini)
                    }
                }

                HStack(spacing: 8) {
                    if p.isHDRCapable {
                        DarkroomCapsuleButton(
                            title: "HDR HEIC",
                            symbol: "square.and.arrow.up",
                            prominence: .amberTint
                        ) {
                            Task { await performExport(asHDR: true) }
                        }
                        .disabled(isExporting)
                    }

                    DarkroomCapsuleButton(
                        title: "JPEG 成片",
                        symbol: "square.and.arrow.up",
                        prominence: .standard
                    ) {
                        Task { await performExport(asHDR: false) }
                    }
                    .disabled(isExporting)
                }
            }
        }
        .padding(18)
    }

    // MARK: - Actions & Prewarming

    private func prewarmNeighbors(around center: Int) async {
        for offset in [-1, 1] {
            let neighbor = center + offset
            guard sequence.indices.contains(neighbor) else { continue }
            let ctx = context(at: neighbor)
            guard let source = ctx.photo.imageSource(archiveFolder: library.archiveFolder),
                  case .file = source else { continue }
            _ = await PhotoProcessor.shared.render(
                source: source,
                recipe: library.recipe(for: ctx.id),
                limit: 2560,
                allowHDR: library.hdrEnabled && library.recipe(for: ctx.id).hdr > 0
            )
        }
    }

    private func toggleSpatialMode() {
        if isSpatialActive {
            withAnimation(.snappy(duration: 0.20)) {
                isSpatialActive = false
                spatialParallax = .zero
            }
            return
        }
        resetTransform()
        panel = .none
        isSpatialActive = true
    }

    private func prepareSpatialImage() async {
        let context = current
        guard let source = context.photo.imageSource(archiveFolder: library.archiveFolder),
              let photo = await PhotoProcessor.shared.render(
                source: source, recipe: library.recipe(for: context.id), limit: 1920, allowHDR: effectiveHDR
              ),
              !Task.isCancelled else { return }
        let map = await JourneyDepth.shared.depth(for: context.photo, source: source, image: photo)
        guard !Task.isCancelled, isSpatialActive, current.id == context.id else { return }
        if let map {
            spatialPhotoCG = photo
            depthImage = Image(decorative: map, scale: 1)
            if !reduceMotion && !hasPlayedSpatialIntro {
                hasPlayedSpatialIntro = true
                withAnimation(.journalGlide) { spatialParallax = CGSize(width: 0.34, height: -0.08) }
                do { try await Task.sleep(for: .milliseconds(380)) } catch { return }
                withAnimation(.journalFlow) { spatialParallax = .zero }
            }
        } else {
            isSpatialActive = false
        }
    }

    private func openEdit() {
        isSpatialActive = false
        spatialParallax = .zero
        chromeHidden = false
        resetTransform()
        let saved = library.recipe(for: current.id)
        initialRecipe = saved
        draft = saved
        isComparingOriginal = false
        isSplitComparing = false
        withAnimation(.snappy(duration: 0.22)) {
            panel = .edit
        }
    }

    private func requestCancelEdit() {
        if hasUnsavedChanges {
            showsDiscardConfirmation = true
        } else {
            cancelEdit()
        }
    }

    private func cancelEdit() {
        draft = initialRecipe
        isComparingOriginal = false
        isSplitComparing = false
        withAnimation(.snappy(duration: 0.20)) {
            panel = .none
        }
    }

    private func restoreKeyboardFocus() {
        #if os(macOS)
        hasKeyboardFocus = true
        #endif
    }

    private func saveEdit() {
        library.saveRecipe(draft, for: current.id)
        initialRecipe = draft
        isComparingOriginal = false
        isSplitComparing = false
        withAnimation(.snappy(duration: 0.20)) {
            panel = .none
        }
    }

    private func toggleSplitComparison() {
        isComparingOriginal = false
        if !isSplitComparing {
            resetTransform()
            comparisonPosition = 0.5
        }
        isSplitComparing.toggle()
    }

    private func clampedPan(_ proposed: CGSize, scale: CGFloat, in size: CGSize) -> CGSize {
        guard scale > 1.01 else { return .zero }
        let maxX = max(0, size.width * (scale - 1.0) * 0.5)
        let maxY = max(0, size.height * (scale - 1.0) * 0.5)
        return CGSize(
            width: max(-maxX, min(maxX, proposed.width)),
            height: max(-maxY, min(maxY, proposed.height))
        )
    }

    private func stepZoom(multiplier: CGFloat) {
        let next = max(1.0, min(4.5, baseZoomScale * multiplier))
        withAnimation(.spring(duration: 0.26, bounce: 0.1)) {
            zoomScale = next < 1.05 ? 1.0 : next
            baseZoomScale = zoomScale
            if zoomScale <= 1.01 {
                panOffset = .zero
                panAnchor = .zero
            }
        }
    }

    private func resetTransform() {
        withAnimation(.snappy(duration: 0.20)) {
            zoomScale = 1.0
            baseZoomScale = 1.0
            panOffset = .zero
            panAnchor = .zero
        }
    }

    private func step(_ delta: Int) {
        let next = index + delta
        guard sequence.indices.contains(next) else {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 0.08)) {
                edgeBounceOffset = delta > 0 ? -12 : 12
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(90))
                withAnimation(.spring(duration: 0.28, bounce: 0.25)) {
                    edgeBounceOffset = 0
                }
            }
            return
        }
        selectPhoto(at: next)
    }

    private func selectPhoto(at position: Int) {
        guard position != index, sequence.indices.contains(position) else { return }
        stepDirection = position > index ? 1 : -1
        withAnimation(reduceMotion ? nil : .journalSnap) {
            index = position
        }
    }

    private func performExport(asHDR: Bool) async {
        let photo = current.photo
        guard let source = photo.imageSource(archiveFolder: library.archiveFolder) else { return }
        isExporting = true
        defer { isExporting = false }
        let recipe = library.recipe(for: photo.id)
        let data: Data? = asHDR
            ? await PhotoProcessor.shared.exportHDRHEIC(source: source, recipe: recipe)
            : await PhotoProcessor.shared.exportJPEG(source: source, recipe: recipe)
        guard let data else {
            library.showToast("导出未完成，请重试")
            return
        }
        exportDoc = ExportDocument(data: data)
        exportType = asHDR ? .heic : .jpeg
        exportFilename = asHDR ? "\(photo.name)-HDR" : photo.name
        showsExporter = true
    }
}

private struct SplitComparisonStage: View {
    let photo: JourneyPhoto
    let source: JourneyImageSource?
    let recipe: PhotoRecipe
    let allowHDR: Bool
    @Binding var position: CGFloat

    var body: some View {
        GeometryReader { geometry in
            let ratio = CGFloat(photo.aspectRatio)
            let width = max(1, min(geometry.size.width, geometry.size.height * ratio))
            let height = width / ratio
            let split = width * position

            ZStack(alignment: .leading) {
                JourneyImage(source: source, limit: 2560, contentMode: .fit, recipe: recipe,
                             allowHDR: allowHDR, dynamicRange: .high)
                JourneyImage(source: source, limit: 2560, contentMode: .fit)
                    .mask(alignment: .leading) { Rectangle().frame(width: split) }
                Rectangle()
                    .fill(Darkroom.ink)
                    .frame(width: 1.5, height: height)
                    .offset(x: split - 0.75)
                    .allowsHitTesting(false)

                HStack {
                    caption("原片")
                    Spacer()
                    caption("当前调整")
                }
                .padding(10)
                .frame(maxHeight: .infinity, alignment: .top)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                ZStack {
                    Color.clear
                    Image(systemName: "arrow.left.and.right")
                        .font(.system(size: Darkroom.Typo.caption, weight: .semibold))
                        .foregroundStyle(Darkroom.amberInk)
                        .frame(width: 32, height: 32)
                        .background(Darkroom.amberBright, in: Circle())
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named("comparison-photo"))
                        .onChanged { moveDivider(to: $0.location.x / width) }
                )
                .position(x: split, y: height / 2)
                .accessibilityLabel("原片对比分界线")
                .accessibilityValue("原片占 \(Int(position * 100))%")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: moveDivider(to: position + 0.1)
                    case .decrement: moveDivider(to: position - 0.1)
                    @unknown default: break
                    }
                }
                .accessibilityIdentifier("viewer-split-divider")
            }
            .frame(width: width, height: height)
            .clipped()
            .coordinateSpace(name: "comparison-photo")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func caption(_ title: String) -> some View {
        Text(title)
            .font(.system(size: Darkroom.Typo.caption, weight: .semibold))
            .foregroundStyle(Darkroom.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Radix.blackA(9), in: Capsule())
    }

    private func moveDivider(to fraction: CGFloat) {
        position = min(0.94, max(0.06, fraction))
    }
}

// MARK: - Live Real-Photo Luminance Histogram (Replaces non-interactive diagonal curve!)

private struct LiveLuminanceHistogramView: View {
    let source: JourneyImageSource?
    let recipe: PhotoRecipe
    let compareOriginal: Bool

    @State private var bins: [Double] = Array(repeating: 0.18, count: 40)

    private var requestKey: String {
        "\(source?.cacheKey ?? "nil")|\(recipe.cacheKey)"
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("亮度分布")
                    .font(.system(size: Darkroom.Typo.caption, weight: .semibold))
                    .foregroundStyle(Darkroom.inkSecondary)
                Spacer()
                Text(recipe.hdrScopeLabel(compareOriginal: compareOriginal))
                    .font(.system(size: Darkroom.Typo.caption, weight: .semibold, design: .monospaced))
                    .foregroundStyle(compareOriginal ? Darkroom.inkMuted : Darkroom.amber)
            }

            Canvas { context, size in
                let w = size.width
                let h = size.height
                guard w > 10, h > 10, bins.count > 2 else { return }

                // Subtle quarter-tone reference hairlines (Shadows / Midtones / Highlights)
                var grid = Path()
                for col in [0.25, 0.5, 0.75] {
                    grid.move(to: CGPoint(x: w * col, y: 0))
                    grid.addLine(to: CGPoint(x: w * col, y: h))
                }
                context.stroke(grid, with: .color(Radix.whiteA(1)), lineWidth: Darkroom.hairlineWidth)

                var curve = Path()
                for (i, val) in bins.enumerated() {
                    let x = (CGFloat(i) / CGFloat(bins.count - 1)) * w
                    let y = h - max(2, min(h - 3, CGFloat(val) * (h - 5)))
                    if i == 0 {
                        curve.move(to: CGPoint(x: x, y: y))
                    } else {
                        curve.addLine(to: CGPoint(x: x, y: y))
                    }
                }

                var fillPath = curve
                fillPath.addLine(to: CGPoint(x: w, y: h))
                fillPath.addLine(to: CGPoint(x: 0, y: h))
                fillPath.closeSubpath()

                let tint = compareOriginal ? Darkroom.inkSecondary : Darkroom.ink
                context.fill(
                    fillPath,
                    with: .linearGradient(
                        Gradient(colors: [tint.opacity(0.32), tint.opacity(0.04)]),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: 0, y: h)
                    )
                )
                context.stroke(
                    curve,
                    with: .color(compareOriginal ? Darkroom.inkMuted : Darkroom.amberBright.opacity(0.9)),
                    style: StrokeStyle(lineWidth: Darkroom.hairlineWidth, lineCap: .round, lineJoin: .round)
                )
            }
            .frame(height: 50)

            HStack {
                Text("暗部")
                Spacer()
                Text("中间调")
                Spacer()
                Text("高光")
            }
            .font(.system(size: Darkroom.Typo.caption))
            .foregroundStyle(Darkroom.inkFaint)
        }
        .padding(11)
        .background(Darkroom.surface, in: RoundedRectangle(cornerRadius: Darkroom.Radius.medium, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Darkroom.Radius.medium, style: .continuous).strokeBorder(Darkroom.hairline, lineWidth: Darkroom.hairlineWidth))
        .task(id: requestKey) {
            guard let source else { return }
            let computed = await PhotoProcessor.shared.luminanceHistogram(source: source, recipe: recipe, bins: 40)
            guard !Task.isCancelled else { return }
            bins = computed
        }
    }
}

private struct DarkroomAdjustmentSlider: View {
    let parameter: PhotoRecipe.Parameter
    @Binding var value: Double
    var compact = false

    private var formattedValue: String { PhotoRecipe.formatted(parameter, value: value) }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(parameter.title)
                    .accessibilityHidden(true)
                Spacer(minLength: 4)
                Text(formattedValue)
                    .monospacedDigit()
                    .foregroundStyle(Darkroom.inkSecondary)
                    .accessibilityHidden(true)

                Button("复位\(parameter.title)", systemImage: "arrow.counterclockwise") {
                    value = parameter.defaultValue
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(abs(value - parameter.defaultValue) < 0.5)
            }
            .font(Darkroom.font(Darkroom.Typo.caption))

            Slider(value: $value, in: parameter.range, step: 1, neutralValue: parameter.defaultValue) {
                Text(parameter.title)
            }
            .labelsHidden()
            .accessibilityValue(formattedValue)
        }
        .controlSize(compact ? .small : .regular)
    }
}
