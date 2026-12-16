import SwiftUI
#if os(iOS)
import UIKit
#endif

/// 3D Volumetric Point-Cloud Exhibition Space:
/// Explodes 2D photographs into a sweeping 3D corridor of high-density depth-sculpted point clouds
/// powered by Metal GPU splats + Apple CoreML DepthAnythingV2 / AVDepthData,
/// with zero persistent teaching text and a lightweight in-place Original Photo Peek.
struct JourneySpaceCorridor: View {
    var onFocusedPhoto: ((String) -> Void)?
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var keyboardFocus: Bool

    let journey: Journey
    let photos: [PhotoContext]
    private let initialPhotoID: String?
    var onRequestDismiss: (() -> Void)? = nil

    @State private var controller = SpatialUniverseController()
    @State private var focusedIndex: Int
    @State private var isPeekingOriginal = false
    @State private var isAutoTouring = false
    @State private var isImplodingOut = false
    @State private var showsGestureGuide = false
    @State private var shockwaveFlash: Double = 0
    @State private var lastDragLocation: CGPoint?
    @State private var lastDragTime: TimeInterval = 0
    @State private var lastPinchScale: CGFloat = 1.0
    @State private var isDraggingStage = false
    @State private var peekTilt = CGSize.zero

    init(
        journey: Journey,
        photos: [PhotoContext],
        startingAt photoID: String?,
        onRequestDismiss: (() -> Void)? = nil,
        onFocusedPhoto: ((String) -> Void)? = nil
    ) {
        self.onFocusedPhoto = onFocusedPhoto
        self.journey = journey
        self.photos = photos
        self.initialPhotoID = photoID
        self.onRequestDismiss = onRequestDismiss
        let cappedCount = min(SpatialUniverseGeometry.maxClusters, photos.count)
        let rawIndex = photoID.flatMap { id in photos.firstIndex { $0.id == id } } ?? 0
        _focusedIndex = State(initialValue: min(max(0, rawIndex), max(0, cappedCount - 1)))
    }

    private var universePhotos: [PhotoContext] {
        Array(photos.prefix(SpatialUniverseGeometry.maxClusters))
    }

    private var focusedPhoto: PhotoContext? {
        guard universePhotos.indices.contains(focusedIndex) else { return nil }
        return universePhotos[focusedIndex]
    }

    var body: some View {
        let items = universePhotos
        GeometryReader { geometry in
            let compact = geometry.size.width < 640
            ZStack {
                // Restrained cool-obsidian architectural exhibition wash + subtle floor light pool
                ZStack {
                    Color(.sRGB, red: 0.032, green: 0.038, blue: 0.062, opacity: 1)
                    JourneyLightWash(
                        source: focusedPhoto?.photo.imageSource(archiveFolder: library.archiveFolder),
                        strength: 0.42,
                        travel: Double(focusedIndex) * 0.85,
                        elevation: isPeekingOriginal ? -0.14 : 0.08
                    )
                    .opacity(0.85)
                    if !reduceTransparency {
                        RadialGradient(
                            colors: [
                                Radix.Mist.auraBlue.opacity(0.11),
                                Radix.Mist.auraViolet.opacity(0.04),
                                .clear,
                            ],
                            center: UnitPoint(x: 0.5, y: 0.78),
                            startRadius: 10,
                            endRadius: max(geometry.size.width, geometry.size.height) * 0.48
                        )
                        .allowsHitTesting(false)
                    }
                }
                .ignoresSafeArea()

                if items.isEmpty {
                    ContentUnavailableView("暂无照片", systemImage: "cube.transparent")
                } else {
                    SpatialUniverseMetalStage(controller: controller)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .gesture(touringDragGesture(in: geometry.size))
                        .simultaneousGesture(zoomPinchGesture)
                        .simultaneousGesture(tapClusterGesture(in: geometry.size))

                    if !reduceMotion && shockwaveFlash > 0.01 {
                        explosionShockwaveRing(in: geometry.size)
                            .allowsHitTesting(false)
                    }

                    if isPeekingOriginal, let focusedPhoto {
                        originalPhotoPeekOverlay(for: focusedPhoto, in: geometry.size, compact: compact)
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                            .zIndex(5)
                    }

                    // Prominent, restrained Left & Right edge navigation buttons (unmistakable photo switching affordance)
                    if items.count > 1 {
                        sideNavigationControls(count: items.count, compact: compact)
                            .zIndex(7)
                    }

                    VStack(spacing: 0) {
                        Spacer()
                        bottomTouringDock(items: items, compact: compact)
                    }
                    .zIndex(6)
                }
            }
        }
        .foregroundStyle(Darkroom.ink)
        .toolbar {
            if library.activeViewer == nil && !items.isEmpty {
                if onRequestDismiss != nil {
                    ToolbarItem(placement: .navigation) {
                        Button("返回画廊", systemImage: "chevron.backward") {
                            exitSpaceSmoothly()
                        }
                        .help("收拢回流动画廊 (Esc)")
                        .accessibilityIdentifier("journey-space-back")
                    }
                }

                ToolbarItem(placement: .primaryAction) {
                    Button(isPeekingOriginal ? "点云" : "原图",
                           systemImage: isPeekingOriginal ? "cube.transparent" : "photo") {
                        toggleOriginalPeek()
                    }
                    .help(isPeekingOriginal ? "返回 3D 点云" : "轻看高清原图")
                    .accessibilityIdentifier("journey-space-peek-original")
                }

                ToolbarItem(placement: .primaryAction) {
                    Button("重新炸开", systemImage: "sparkles") {
                        replayExplosion()
                    }
                    .help("重新炸开 3D 空间")
                    .accessibilityIdentifier("journey-space-explode")
                }

                ToolbarItem(placement: .primaryAction) {
                    Button("视角复位", systemImage: "viewfinder") {
                        controller.resetView()
                    }
                    .help("恢复默认视角")
                    .accessibilityIdentifier("journey-space-reset")
                }

                ToolbarItem(placement: .primaryAction) {
                    Button("操控说明", systemImage: "info.circle") {
                        showsGestureGuide.toggle()
                    }
                    .help("拖动环绕 3D 深度 · 捏合/滚轮拉近 · 轻点照片切换或看原图")
                    .popover(isPresented: $showsGestureGuide, arrowEdge: .top) {
                        gestureGuidePopover
                    }
                }
            }
        }
        .task(id: items.map(\.id)) {
            await bootstrapUniverse(items: items)
        }
        .onChange(of: focusedIndex) { _, index in
            if items.indices.contains(index) { onFocusedPhoto?(items[index].id) }
        }
        .onChange(of: isPeekingOriginal) { _, peeking in
            controller.targetOriginalPeekBlend = peeking ? 1.0 : 0.0
            if !peeking { peekTilt = .zero }
        }
        .onChange(of: isAutoTouring) { _, touring in
            controller.isAutoTouring = touring
        }
        #if os(macOS)
        .focusable()
        .focusEffectDisabled()
        .focused($keyboardFocus)
        .onKeyPress(.leftArrow) { stepFocus(-1); return .handled }
        .onKeyPress(.rightArrow) { stepFocus(1); return .handled }
        .onKeyPress(.space) { toggleOriginalPeek(); return .handled }
        .onKeyPress(.return) { openFullViewer(); return .handled }
        .onKeyPress("r") { replayExplosion(); return .handled }
        .onKeyPress(.escape) {
            if isPeekingOriginal {
                dissolveBackToPointCloud(withExplosion: false)
            } else {
                exitSpaceSmoothly()
            }
            return .handled
        }
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journey-space-gallery")
    }

    private var gestureGuidePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("左右按钮：切换不同照片", systemImage: "chevron.left.chevron.right")
            Label("轻点点云：聚焦为 2D 原图，再点进入全屏", systemImage: "photo")
            Label("长按原图：重新炸开为 3D 点云", systemImage: "cube.transparent")
            Label("拖动与捏合：环绕 3D 景深或拉近穿行", systemImage: "hand.draw")
        }
        .font(Darkroom.font(Darkroom.Typo.caption + 1, .medium))
        .foregroundStyle(Darkroom.ink)
        .padding(16)
        .presentationCompactAdaptation(.popover)
    }

    // MARK: - Left & Right Edge Photo Switch Controls

    private func sideNavigationControls(count: Int, compact: Bool) -> some View {
        let canGoPrev = focusedIndex > 0
        let canGoNext = focusedIndex < count - 1
        let buttonSize: CGFloat = compact ? 44 : 48

        return HStack {
            sideChevronButton(
                title: "上一张",
                symbol: "chevron.left",
                shortcutHint: "上一张 (←)",
                enabled: canGoPrev,
                size: buttonSize,
                identifier: "space-side-prev"
            ) {
                stepFocus(-1)
            }

            Spacer()

            sideChevronButton(
                title: "下一张",
                symbol: "chevron.right",
                shortcutHint: "下一张 (→)",
                enabled: canGoNext,
                size: buttonSize,
                identifier: "space-side-next"
            ) {
                stepFocus(1)
            }
        }
        .padding(.horizontal, compact ? 12 : 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private func sideChevronButton(
        title: String,
        symbol: String,
        shortcutHint: String,
        enabled: Bool,
        size: CGFloat,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size >= 48 ? 17 : 15, weight: .semibold))
                .foregroundStyle(enabled ? Radix.whiteA(12) : Radix.whiteA(4))
                .frame(width: size, height: size)
                .modifier(JourneyGlassCapsule(interactive: enabled, luminousBorder: enabled))
                .contentShape(Circle())
        }
        .buttonStyle(DarkroomPressStyle(scale: enabled ? 0.91 : 1.0))
        .disabled(!enabled)
        .opacity(enabled ? 0.94 : 0.30)
        .help(shortcutHint)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Lightweight Original Photo Focus (Tap again -> Full-Screen Viewer; Long-Press -> Explode back to 3D Point Cloud)

    private func originalPhotoPeekOverlay(for context: PhotoContext, in size: CGSize, compact: Bool) -> some View {
        let horizontalClearance: CGFloat = compact ? 116 : 164
        let maxW = min(compact ? size.width - horizontalClearance : 680, max(200, size.width - horizontalClearance))
        let maxH = min(compact ? size.height * 0.60 : 560, size.height * 0.68)
        let aspect = max(0.55, min(2.0, context.photo.aspectRatio))
        let fittedW = min(maxW, maxH * aspect)
        let fittedH = fittedW / aspect
        let shape = RoundedRectangle(cornerRadius: Darkroom.Radius.large, style: .continuous)

        return ZStack {
            Darkroom.void.opacity(0.44)
                .ignoresSafeArea()
                .onTapGesture {
                    dissolveBackToPointCloud(withExplosion: false)
                }

            JourneyImage(
                source: context.photo.imageSource(archiveFolder: library.archiveFolder),
                limit: 1600,
                contentMode: .fit,
                recipe: library.recipe(for: context.id),
                allowHDR: library.hdrEnabled,
                dynamicRange: .constrainedHigh,
                fadeOnLoad: true
            )
            .frame(width: fittedW, height: fittedH)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(Darkroom.Luminous.specularRim, lineWidth: 0.9)
                    .allowsHitTesting(false)
            }
            .shadow(color: Color.black.opacity(0.56), radius: 36, y: 18)
            .rotation3DEffect(
                .degrees(reduceMotion ? 0 : Double(peekTilt.width * 6.0)),
                axis: (x: 0, y: 1, z: 0),
                perspective: 0.45
            )
            .rotation3DEffect(
                .degrees(reduceMotion ? 0 : Double(-peekTilt.height * 4.5)),
                axis: (x: 1, y: 0, z: 0),
                perspective: 0.45
            )
            .contentShape(shape)
            .onTapGesture {
                openFullViewer()
            }
            .onLongPressGesture(minimumDuration: 0.34) {
                dissolveBackToPointCloud(withExplosion: true)
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        guard !reduceMotion else { return }
                        peekTilt = CGSize(
                            width: max(-1, min(1, value.translation.width / 140)),
                            height: max(-1, min(1, value.translation.height / 140))
                        )
                    }
                    .onEnded { value in
                        if abs(value.translation.height) > 85 {
                            dissolveBackToPointCloud(withExplosion: false)
                        } else if abs(value.translation.width) > 75 {
                            stepFocus(value.translation.width < 0 ? 1 : -1, keepOriginalPeek: true)
                            withAnimation(.journalSnap) { peekTilt = .zero }
                        } else {
                            withAnimation(.journalSnap) { peekTilt = .zero }
                        }
                    }
            )
            .padding(.bottom, 48)
            .accessibilityLabel(context.photo.name)
            .accessibilityHint("轻点进入全屏预览，长按回到 3D 点云")
            .accessibilityIdentifier("space-focused-original")
        }
    }

    // MARK: - Bottom Touring Dock (Clean, Self-Explanatory)

    private func bottomTouringDock(items: [PhotoContext], compact: Bool) -> some View {
        Group {
            if compact {
                VStack(spacing: 10) {
                    focusedCaption(centered: true, count: items.count)
                    touringControlsBar(count: items.count, compact: true)
                }
            } else {
                HStack(alignment: .center, spacing: 20) {
                    focusedCaption(centered: false, count: items.count)
                    Spacer()
                    touringControlsBar(count: items.count, compact: false)
                }
            }
        }
        .padding(.horizontal, compact ? 16 : 28)
        .padding(.bottom, compact ? 16 : 22)
    }

    private func focusedCaption(centered: Bool, count: Int) -> some View {
        HStack(spacing: 8) {
            if let focusedPhoto {
                Text(photoLabel(focusedPhoto, offset: focusedIndex))
                    .font(Darkroom.sectionTitleFont())
                    .foregroundStyle(Darkroom.ink)
                    .lineLimit(1)
            }
            Text("\(focusedIndex + 1) / \(count)")
                .font(Darkroom.font(Darkroom.Typo.caption, .medium, monospacedDigits: true))
                .foregroundStyle(Darkroom.inkSecondary)
        }
        .frame(maxWidth: centered ? .infinity : nil, alignment: centered ? .center : .leading)
    }

    private func touringControlsBar(count: Int, compact: Bool) -> some View {
        HStack(spacing: 8) {
            Button {
                toggleOriginalPeek()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isPeekingOriginal ? "cube.transparent" : "photo")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isPeekingOriginal ? Radix.Mist.auraTeal : Radix.Mist.auraBlue)
                    Text(isPeekingOriginal ? "点云" : "原图")
                        .font(Darkroom.font(Darkroom.Typo.caption + 1, .semibold))
                        .foregroundStyle(Darkroom.ink)
                }
                .padding(.horizontal, 13)
                .frame(height: 40)
                .modifier(JourneyGlassCapsule(interactive: true, luminousBorder: true))
            }
            .buttonStyle(DarkroomPressStyle(scale: 0.94))
            .accessibilityIdentifier("space-peek-pill")

            if count > 1 {
                Slider(
                    value: Binding(
                        get: { Double(focusedIndex) },
                        set: { flyTo(index: Int($0)) }
                    ),
                    in: 0...Double(max(1, count - 1)),
                    step: 1
                ) {
                    Text("照片序号")
                }
                .labelsHidden()
                .tint(Radix.Mist.auraBlue)
                .frame(minWidth: compact ? 88 : 132, maxWidth: compact ? 136 : 186)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .modifier(JourneyGlassCapsule(interactive: true))
                .accessibilityIdentifier("space-photo-progress")
            }

            if !reduceMotion && count > 1 {
                Button {
                    isAutoTouring.toggle()
                } label: {
                    Image(systemName: isAutoTouring ? "pause.fill" : "safari")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isAutoTouring ? Radix.Mist.auraTeal : Darkroom.ink)
                        .frame(width: 40, height: 40)
                        .modifier(JourneyGlassCapsule(interactive: true, luminousBorder: isAutoTouring))
                }
                .buttonStyle(DarkroomPressStyle(scale: 0.94))
                .help(isAutoTouring ? "停止漫游" : "自动漫游")
                .accessibilityLabel(isAutoTouring ? "停止漫游" : "自动漫游")
            }
        }
    }

    private func explosionShockwaveRing(in size: CGSize) -> some View {
        let diameter = max(size.width, size.height) * (0.16 + (1.0 - shockwaveFlash) * 1.15)
        return Circle()
            .strokeBorder(
                AngularGradient(
                    colors: [
                        Radix.Mist.auraBlue.opacity(0.62),
                        Radix.Mist.auraViolet.opacity(0.52),
                        Radix.Mist.auraTeal.opacity(0.56),
                        Radix.Mist.auraBlue.opacity(0.62),
                    ],
                    center: .center
                ),
                lineWidth: 2.0 + shockwaveFlash * 8
            )
            .blur(radius: 10 + (1.0 - shockwaveFlash) * 16)
            .frame(width: diameter, height: diameter)
            .opacity(shockwaveFlash * 0.80)
    }

    // MARK: - Gestures

    private func touringDragGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                let now = Date.timeIntervalSinceReferenceDate
                isAutoTouring = false
                isDraggingStage = true
                controller.isUserDragging = true
                if let last = lastDragLocation {
                    let dx = Float(value.location.x - last.x)
                    let dy = Float(value.location.y - last.y)
                    let dt = Float(max(0.008, now - lastDragTime))
                    controller.applyDrag(deltaX: dx, deltaY: dy, viewport: size, dt: dt)
                }
                lastDragLocation = value.location
                lastDragTime = now
            }
            .onEnded { value in
                lastDragLocation = nil
                isDraggingStage = false
                controller.isUserDragging = false
                let vx = value.predictedEndTranslation.width - value.translation.width
                if abs(value.translation.width) > size.width * 0.28 && abs(vx) > 220 {
                    stepFocus(value.translation.width < 0 ? 1 : -1)
                }
            }
    }

    private var zoomPinchGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                isAutoTouring = false
                let delta = value.magnification / max(0.01, lastPinchScale)
                controller.applyZoom(factor: Float(delta))
                lastPinchScale = value.magnification
            }
            .onEnded { _ in
                lastPinchScale = 1.0
            }
    }

    private func tapClusterGesture(in size: CGSize) -> some Gesture {
        SpatialTapGesture()
            .onEnded { event in
                guard !isDraggingStage else { return }
                if let hit = controller.hitTestCluster(at: event.location, in: size) {
                    if hit == focusedIndex {
                        toggleOriginalPeek()
                    } else {
                        flyTo(index: hit)
                    }
                }
            }
    }

    // MARK: - Actions & High-Density Batched CoreML Streaming

    private func flyTo(index: Int, keepOriginalPeek: Bool = false) {
        let count = universePhotos.count
        guard index >= 0 && index < count else { return }
        focusedIndex = index
        controller.focus(index: index)
        if isPeekingOriginal && !keepOriginalPeek {
            withAnimation(reduceMotion ? nil : .journalSnap) {
                isPeekingOriginal = false
            }
        }
    }

    private func stepFocus(_ delta: Int, keepOriginalPeek: Bool = false) {
        let target = focusedIndex + delta
        guard universePhotos.indices.contains(target) else { return }
        isAutoTouring = false
        flyTo(index: target, keepOriginalPeek: keepOriginalPeek || isPeekingOriginal)
    }

    private func dissolveBackToPointCloud(withExplosion: Bool) {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: withExplosion ? .medium : .light).impactOccurred()
        #endif
        withAnimation(reduceMotion ? nil : .journalSnap) {
            isPeekingOriginal = false
        }
        if withExplosion {
            controller.triggerExplosion()
            fireShockwaveVisual()
        }
    }

    private func exitSpaceSmoothly() {
        guard !isImplodingOut else { return }
        guard let onRequestDismiss else {
            dismiss()
            return
        }
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
        if reduceMotion {
            onRequestDismiss()
            return
        }
        isImplodingOut = true
        isPeekingOriginal = false
        controller.triggerImplosion()
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            await MainActor.run {
                onRequestDismiss()
            }
        }
    }

    private func toggleOriginalPeek() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
        withAnimation(reduceMotion ? nil : .journalSnap) {
            isPeekingOriginal.toggle()
        }
    }

    private func replayExplosion() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
        isPeekingOriginal = false
        controller.triggerExplosion()
        fireShockwaveVisual()
    }

    private func fireShockwaveVisual() {
        guard !reduceMotion else { return }
        shockwaveFlash = 1.0
        withAnimation(.easeOut(duration: 0.85)) {
            shockwaveFlash = 0.0
        }
    }

    private func openFullViewer() {
        guard let focusedPhoto,
              let fullIdx = photos.firstIndex(where: { $0.id == focusedPhoto.id }) else { return }
        library.openViewer(PhotoSelection(sequence: photos, index: fullIdx))
    }

    private func photoLabel(_ context: PhotoContext, offset: Int) -> String {
        if context.photo.systemAssetID == nil && journey.isLocalCluster != true {
            return context.photo.name
        }
        return "第 \(offset + 1) 张"
    }

    private func bootstrapUniverse(items: [PhotoContext]) async {
        #if os(macOS)
        keyboardFocus = true
        #endif

        controller.onFocusChanged = { newIdx in
            Task { @MainActor in
                focusedIndex = newIdx
            }
        }
        controller.configure(count: items.count, initialIndex: focusedIndex, reduceMotion: reduceMotion)

        guard !items.isEmpty else { return }

        // Priority order: focused photo -> immediate neighbors -> rest of ribbon
        let order = items.indices.sorted { abs($0 - focusedIndex) < abs($1 - focusedIndex) }
        let archiveFolder = library.archiveFolder
        var renderedImages: [Int: CGImage] = [:]

        // Stage 1A: Hero + immediate neighbors in ONE fast batch so explosion fires immediately with high clarity
        let firstWave = Array(order.prefix(5))
        var wave1Batch: [(Int, SpatialUniverseGeometry.BuiltCluster, Bool)] = []
        for idx in firstWave {
            guard !Task.isCancelled else { return }
            let context = items[idx]
            guard let source = context.photo.imageSource(archiveFolder: archiveFolder) else { continue }
            let recipe = library.recipe(for: context.id)
            if let cg = await PhotoProcessor.shared.render(source: source, recipe: recipe, limit: 640, allowHDR: false) {
                renderedImages[idx] = cg
                let aspect = context.photo.aspectRatio
                let side = idx == focusedIndex ? 128 : 96
                let built = await Task.detached(priority: .userInitiated) {
                    let samples = JourneyCloudSample.buildQuick(photo: cg, maxSide: side)
                    return SpatialUniverseGeometry.makeCluster(samples: samples, aspectRatio: aspect, clusterIndex: idx, maxSide: side)
                }.value
                wave1Batch.append((idx, built, false))
            }
        }
        guard !Task.isCancelled else { return }
        controller.applyClusters(wave1Batch)
        fireShockwaveVisual()

        // Stage 1B: Remaining sculptures loaded in one clean background batch (eliminates per-item buffer reallocs)
        let secondWave = Array(order.dropFirst(5))
        if !secondWave.isEmpty {
            var wave2Batch: [(Int, SpatialUniverseGeometry.BuiltCluster, Bool)] = []
            for idx in secondWave {
                guard !Task.isCancelled else { return }
                let context = items[idx]
                guard let source = context.photo.imageSource(archiveFolder: archiveFolder) else { continue }
                let recipe = library.recipe(for: context.id)
                if let cg = await PhotoProcessor.shared.render(source: source, recipe: recipe, limit: 480, allowHDR: false) {
                    renderedImages[idx] = cg
                    let aspect = context.photo.aspectRatio
                    let side = 84
                    let built = await Task.detached(priority: .utility) {
                        let samples = JourneyCloudSample.buildQuick(photo: cg, maxSide: side)
                        return SpatialUniverseGeometry.makeCluster(samples: samples, aspectRatio: aspect, clusterIndex: idx, maxSide: side)
                    }.value
                    wave2Batch.append((idx, built, false))
                }
            }
            guard !Task.isCancelled else { return }
            controller.applyClusters(wave2Batch)
        }

        // Stage 2: High-density Apple CoreML DepthAnythingV2 + AVDepthData sculptural upgrade (batched for smooth 120fps)
        await JourneyDepth.shared.prepare()
        var pendingAIBatch: [(Int, SpatialUniverseGeometry.BuiltCluster, Bool)] = []

        for (step, idx) in order.enumerated() {
            guard !Task.isCancelled else { return }
            let context = items[idx]
            guard let source = context.photo.imageSource(archiveFolder: archiveFolder),
                  let cg = renderedImages[idx] else { continue }
            if let depthMap = await JourneyDepth.shared.depth(for: context.photo, source: source, image: cg) {
                let aspect = context.photo.aspectRatio
                let isHeroZone = abs(idx - focusedIndex) <= 2
                let side = isHeroZone ? 156 : 96
                let built = await Task.detached(priority: .utility) {
                    let samples = JourneyCloudSample.build(photo: cg, depth: depthMap, maxSide: side)
                    return SpatialUniverseGeometry.makeCluster(samples: samples, aspectRatio: aspect, clusterIndex: idx, maxSide: side)
                }.value
                guard !Task.isCancelled else { return }
                if !built.vertices.isEmpty {
                    pendingAIBatch.append((idx, built, true))
                    // Commit hero immediately, then batch every 3 sculptures to keep frame pacing silky
                    if step < 2 || pendingAIBatch.count >= 3 {
                        controller.applyClusters(pendingAIBatch)
                        pendingAIBatch.removeAll(keepingCapacity: true)
                    }
                }
            }
        }
        if !pendingAIBatch.isEmpty && !Task.isCancelled {
            controller.applyClusters(pendingAIBatch)
        }
    }
}

#if !os(macOS)
typealias JourneySpaceGallery = JourneySpaceCorridor
#endif
