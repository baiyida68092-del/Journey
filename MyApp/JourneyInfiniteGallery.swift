import CoreGraphics
import CoreLocation
import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

// MARK: - Gallery layout and motion

@MainActor
final class InfiniteGalleryEngine {
    struct LayoutTile {
        let id: String
        let photoIndex: Int
        let column: Int
        let xCenter: CGFloat
        let baseY: CGFloat
        let width: CGFloat
        let height: CGFloat
        let parallaxRate: CGFloat
    }

    struct Placement {
        let tile: LayoutTile
        let y: CGFloat
    }

    struct ColumnPlan {
        let columns: [[LayoutTile]]
        let loopHeight: CGFloat
        let size: CGSize
        let revision: Int
        let day: String?

        // The rows in each column are sorted by center. Find its first visible
        // row by binary search, then visit just one viewport and a prefetch margin.
        func placements(at scroll: CGFloat, margin: CGFloat = 520) -> [Placement] {
            var result: [Placement] = []
            for rows in columns {
                guard let first = rows.first else { continue }
                let start = scroll * first.parallaxRate - margin
                let local = start - floor(start / loopHeight) * loopHeight
                var lower = 0, upper = rows.count
                while lower < upper {
                    let middle = (lower + upper) / 2
                    if rows[middle].baseY < local { lower = middle + 1 }
                    else { upper = middle }
                }
                var offset = -local - margin
                var index = lower
                while true {
                    if index == rows.count {
                        index = 0
                        offset += loopHeight
                    }
                    let tile = rows[index]
                    let y = tile.baseY + offset
                    guard y <= size.height + margin else { break }
                    result.append(Placement(tile: tile, y: y))
                    index += 1
                }
            }
            return result
        }
    }

    struct CachedTexture {
        let source: JourneyImageSource
        let recipe: PhotoRecipe
        let pixels: CGImage
        var image: Image { Image(decorative: pixels, scale: 1) }
        var width: CGFloat { CGFloat(pixels.width) }
        var height: CGFloat { CGFloat(pixels.height) }
    }

    // High-frequency state stays local to the animation timeline.
    var scrollY: CGFloat = 0
    var velocity: CGFloat = 0
    var visualVelocity: CGFloat = 0
    var elapsed: TimeInterval = 0
    var isHoverLocked = false
    var isDragging = false
    var isAutoScrolling = true
    var lastFrameTime: TimeInterval?

    // Tactile long-press charge & dimensional burst state
    var pressedTileID: String?
    var pressedPhotoIndex: Int?
    var pressCharge: CGFloat = 0
    var isExploding = false
    var explodeOrigin: CGPoint = .zero
    var explodeProgress: CGFloat = 0

    private(set) var cachedPlan: ColumnPlan?

    func plan(for items: [PhotoContext], in size: CGSize, compact: Bool, revision: Int, day: String?) -> ColumnPlan {
        if let existing = cachedPlan, existing.revision == revision, existing.day == day, existing.size == size {
            return existing
        }

        guard !items.isEmpty, size.width > 10, size.height > 10 else {
            let empty = ColumnPlan(columns: [], loopHeight: 1, size: size, revision: revision, day: day)
            cachedPlan = empty
            return empty
        }

        let columns = compact ? 2 : (size.width >= 1120 ? 3 : 2)
        let horizontalPad: CGFloat = compact ? 16 : 44
        let columnGap: CGFloat = compact ? 16 : 32
        let rowGap: CGFloat = compact ? 20 : 34
        let usableWidth = max(220, min(1240, size.width - horizontalPad * 2))
        let leadingX = (size.width - usableWidth) * 0.5
        let colWidth = (usableWidth - CGFloat(columns - 1) * columnGap) / CGFloat(columns)

        let minTileCount = max(items.count, columns * 5)
        var columnHeights = Array(repeating: CGFloat(0), count: columns)
        for c in 0..<columns {
            columnHeights[c] = CGFloat(c) * (compact ? 58 : 88)
        }

        let parallaxRates: [CGFloat] = columns == 3 ? [0.95, 1.07, 0.99] : [0.96, 1.06]
        var tiles = Array(repeating: [LayoutTile](), count: columns)

        for slot in 0..<minTileCount {
            let photoIdx = slot % items.count
            let photo = items[photoIdx].photo
            let col = columnHeights.indices.min { columnHeights[$0] < columnHeights[$1] } ?? 0

            let widthFactor: CGFloat = [1.0, 0.89, 0.96, 0.91, 0.98][slot % 5]
            let tileWidth = colWidth * widthFactor
            let clampedAspect = CGFloat(max(0.66, min(1.52, photo.aspectRatio)))
            let tileHeight = max(compact ? 148 : 196, min(compact ? 296 : 400, tileWidth / clampedAspect))

            let colOriginX = leadingX + CGFloat(col) * (colWidth + columnGap)
            let horizontalJitter = (colWidth - tileWidth) * (slot.isMultiple(of: 2) ? 0.25 : 0.75)
            let xCenter = colOriginX + horizontalJitter + tileWidth * 0.5
            let yCenter = columnHeights[col] + tileHeight * 0.5

            tiles[col].append(LayoutTile(
                id: "\(slot)-\(items[photoIdx].id)",
                photoIndex: photoIdx,
                column: col,
                xCenter: xCenter,
                baseY: yCenter,
                width: tileWidth,
                height: tileHeight,
                parallaxRate: parallaxRates[col % parallaxRates.count]
            ))
            columnHeights[col] += tileHeight + rowGap
        }

        let maxColHeight = (columnHeights.max() ?? size.height) + rowGap * 1.5
        let loopHeight = max(size.height * 1.5, maxColHeight)
        let built = ColumnPlan(columns: tiles, loopHeight: loopHeight, size: size, revision: revision, day: day)
        cachedPlan = built
        return built
    }

    func step(now: TimeInterval) {
        defer { lastFrameTime = now }
        guard let last = lastFrameTime else { return }
        let dt = CGFloat(min(0.05, max(0, now - last)))
        guard dt > 0 else { return }
        elapsed += Double(dt)

        if !isDragging && !isExploding && !isHoverLocked {
            let holdSlowdown: CGFloat = pressedTileID != nil ? 0.12 : 1.0
            let targetCruise: CGFloat = isAutoScrolling ? (28.0 * holdSlowdown) : 0.0
            let damping = CGFloat(pow(0.055, Double(dt)))
            velocity = targetCruise + (velocity - targetCruise) * damping
            scrollY += velocity * dt
        }

        visualVelocity += (velocity - visualVelocity) * min(1.0, dt * 10.5)

        if pressedTileID != nil && !isDragging && !isExploding {
            pressCharge = min(1.0, pressCharge + dt / 0.34)
        } else if !isExploding {
            pressCharge = max(0.0, pressCharge - dt * 6.5)
        }

        if isExploding {
            explodeProgress = min(1.0, explodeProgress + dt * 5.2)
        } else if explodeProgress > 0 {
            explodeProgress = max(0.0, explodeProgress - dt * 5.2)
        }
    }

    func applyScrollWheel(deltaY: CGFloat) {
        isHoverLocked = false
        guard cachedPlan != nil else { return }
        velocity = max(-2100, min(2100, velocity - deltaY * 12.5))
        scrollY -= deltaY * 1.08
    }

    static func tileScale(y: CGFloat, halfHeight: CGFloat) -> CGFloat {
        1 - min(0.048, abs((y - halfHeight) / halfHeight) * 0.04)
    }

    func hitTest(point: CGPoint) -> (tile: LayoutTile, rect: CGRect)? {
        guard let plan = cachedPlan else { return nil }
        for placement in plan.placements(at: scrollY, margin: 210).reversed() {
            let tile = placement.tile
            let y = placement.y
            let scale = Self.tileScale(y: y, halfHeight: max(1, plan.size.height / 2))
            let w = tile.width * scale, h = tile.height * scale
            let rect = CGRect(x: tile.xCenter - w / 2, y: y - h / 2, width: w, height: h)
            let corner: CGFloat = plan.size.width < 680 ? 16 : 20
            if rect.contains(point), Path(roundedRect: rect, cornerRadius: corner, style: .continuous).contains(point) {
                return (tile, rect)
            }
        }
        return nil
    }

    func centerPhotoID(in items: [PhotoContext], viewportSize: CGSize) -> String? {
        guard let plan = cachedPlan, !items.isEmpty else { return items.first?.id }
        let center = CGPoint(x: viewportSize.width * 0.5, y: viewportSize.height * 0.5)
        var bestDist = CGFloat.greatestFiniteMagnitude
        var bestIdx = 0
        for placement in plan.placements(at: scrollY, margin: 210) {
            let tile = placement.tile
            let y = placement.y
            let d = hypot(tile.xCenter - center.x, y - center.y)
            if d < bestDist {
                bestDist = d
                bestIdx = tile.photoIndex
            }
        }
        return items.indices.contains(bestIdx) ? items[bestIdx].id : items.first?.id
    }

    func resetScroll() {
        isHoverLocked = false
        scrollY = 0
        velocity = 0
        visualVelocity = 0
        pressedTileID = nil
        pressedPhotoIndex = nil
        pressCharge = 0
        isExploding = false
        explodeProgress = 0
    }

    func finishTransitionReset() {
        isHoverLocked = false
        isDragging = false
        isExploding = false
        explodeProgress = 0
        pressedTileID = nil
        pressedPhotoIndex = nil
        pressCharge = 0
        lastFrameTime = nil
    }

    var settled: Bool {
        let target: CGFloat = isAutoScrolling ? 28 : 0
        return !isDragging && !isExploding && pressedTileID == nil && pressCharge == 0
            && abs(velocity - target) < 0.5 && abs(visualVelocity - target) < 0.5
    }
}

struct JourneyInfiniteGallery: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    let journey: Journey
    let photos: [PhotoContext]
    let mapCoordinates: [CLLocationCoordinate2D]
    let dayFilterID: String?
    var isPausedForSpace: Bool = false
    let onSelectDay: (String?) -> Void
    let onOpenPhoto: (PhotoContext, PhotoSelection.InitialPanel) -> Void
    let onExplodeSpace: (String?, SIMD2<Float>?) -> Void

    @State private var engine = InfiniteGalleryEngine()
    @State private var isAutoScrolling = true
    @State private var prefersGrid = false
    private var showGrid: Bool { reduceMotion || voiceOver || prefersGrid }
    @State private var interactionActive = false
    @State private var textures: [String: InfiniteGalleryEngine.CachedTexture] = [:]

    private struct TextureWindow: Equatable {
        let indices: [Int]
        let day: String?
        let revision: Int
        let editRevision: Int
        let active: Bool
    }
    @State private var accentTone: Color = Radix.Mist.auraBlue

    // Pointer/touch state for zero-latency Tap vs Drag vs Long-Press Explosion
    @State private var touchDownLocation: CGPoint?
    @State private var dragStartScrollY: CGFloat = 0
    @State private var lastDragY: CGFloat = 0
    @State private var lastDragTimestamp: TimeInterval = 0
    @State private var didExceedDragSlop = false
    @State private var longPressTask: Task<Void, Never>?
    @State private var didTriggerLongPress = false
    @State private var transitionTask: Task<Void, Never>?

    private var filteredPhotos: [PhotoContext] {
        guard let dayFilterID else { return photos }
        let matching = photos.filter { ($0.day ?? JourneyDay.undatedID) == dayFilterID }
        return matching.isEmpty ? photos : matching
    }

    private var activeCover: JourneyPhoto? {
        library.coverPhoto(for: journey) ?? filteredPhotos.first?.photo
    }

    private var active: Bool {
        !isPausedForSpace && !showGrid && scenePhase == .active && library.activeViewer == nil
    }

    var body: some View {
        let items = filteredPhotos
        GeometryReader { geometry in
            let size = geometry.size
            let isCompact = size.width < 680

            ZStack {
                // Layer 1: ReactBits Silk + Grainient + Micro Dot-Matrix optical backdrop (low-cost 24fps ambient shimmer)
                galleryOpticalBackdrop(size: size)
                    .ignoresSafeArea()

                // Layer 2: Monochrome Vector Map Line-Art Watermark (real streets/rivers/stops of this journey, gentle motion)
                if !mapCoordinates.isEmpty && !reduceTransparency {
                    cartographicWatermarkLayer(size: size)
                        .ignoresSafeArea()
                }

                // Layer 3: Photo stream
                if items.isEmpty {
                    ContentUnavailableView("这趟旅程还没有照片", systemImage: "photo")
                } else if showGrid {
                    staticAccessibleGrid(items: items, size: size, compact: isCompact)
                } else {
                    highPerfCanvasStage(items: items, size: size, compact: isCompact)
                }

                #if os(macOS)
                desktopEdgeShading(height: size.height)
                #else
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [Color(.sRGB, red: 0.032, green: 0.038, blue: 0.062, opacity: 0.72), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: journey.days.count > 1 ? 86 : 40)

                    Spacer()

                    LinearGradient(
                        colors: [.clear, Color(.sRGB, red: 0.032, green: 0.038, blue: 0.062, opacity: 0.78)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 92)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)

                VStack(spacing: 0) {
                    floatingDayBar(compact: isCompact)
                    Spacer()
                    floatingBottomDock(items: items, viewportSize: size, compact: isCompact)
                }
                #endif
            }
            #if os(macOS)
            .toolbar {
                if !items.isEmpty && !isPausedForSpace && library.activeViewer == nil {
                    if !reduceMotion && !voiceOver {
                        ToolbarItem(placement: .primaryAction) {
                            Button(prefersGrid ? "流动画廊" : "照片网格",
                                   systemImage: prefersGrid ? "rectangle.stack" : "square.grid.2x2") {
                                prefersGrid.toggle()
                            }
                            .keyboardShortcut("g", modifiers: [.command, .shift])
                            .help(prefersGrid ? "返回流动画廊（⇧⌘G）" : "逐张浏览网格（⇧⌘G）")
                            .accessibilityIdentifier("gallery-toggle-grid")
                        }
                    }
                    if !showGrid {
                        ToolbarItem(placement: .primaryAction) {
                            Button(isAutoScrolling ? "暂停画廊流动" : "继续画廊流动",
                                   systemImage: isAutoScrolling ? "pause.fill" : "play.fill") {
                                isAutoScrolling.toggle()
                            }
                            .keyboardShortcut(.space, modifiers: [])
                            .help(isAutoScrolling ? "暂停画廊流动（空格）" : "继续画廊流动（空格）")
                            .accessibilityIdentifier("gallery-playback")
                        }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("入画", systemImage: "cube.transparent") {
                            openSpace(items: items, size: size)
                        }
                        .labelStyle(.titleAndIcon)
                        .help("走进照片，体验三维纵深")
                        .accessibilityHint("用方向键换片或走近画面，按 Esc 返回")
                        .accessibilityIdentifier("journey-open-space")
                    }
                }
            }
            #endif
        }
        #if os(macOS)
        // Keep the canvas, pointer locations and spatial anchor in one coordinate space.
        .ignoresSafeArea(.container, edges: showGrid ? [] : .vertical)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .overlay(alignment: .topLeading) {
            if journey.days.count > 1 {
                GeometryReader { safeArea in
                    floatingDayBar(compact: safeArea.size.width < 680)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        #endif
        .onChange(of: active) { _, visible in
            if !visible { suspendGallery() }
        }
        .task(id: activeCover?.imageSource(archiveFolder: library.archiveFolder)?.cacheKey) {
            guard let source = activeCover?.imageSource(archiveFolder: library.archiveFolder) else { return }
            if let tone = await PhotoProcessor.shared.journeyCover(
                source: source, recipe: .default, allowHDR: false, limit: 120
            )?.tone, !Task.isCancelled {
                accentTone = Color(.sRGB, red: tone.x, green: tone.y, blue: tone.z)
            }
        }
        .onChange(of: dayFilterID) { _, _ in
            cancelLongPress()
            transitionTask?.cancel()
            engine.resetScroll()
            interactionActive = false
        }
        .onChange(of: isAutoScrolling) { _, auto in
            engine.isAutoScrolling = auto
            if !auto { interactionActive = !engine.settled }
        }
        .onDisappear { suspendGallery() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journey-infinite-gallery")
    }

    #if os(macOS)
    private func desktopEdgeShading(height: CGFloat) -> some View {
        VStack(spacing: 0) {
            LinearGradient(
                stops: [
                    .init(color: Darkroom.void.opacity(0.68), location: 0),
                    .init(color: Darkroom.void.opacity(0.60), location: 0.22),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: min(journey.days.count > 1 ? 146 : 112, height * 0.5))
            Spacer(minLength: 0)
            LinearGradient(colors: [.clear, Darkroom.void.opacity(0.24)], startPoint: .top, endPoint: .bottom)
                .frame(height: min(110, height * 0.4))
        }
        .ignoresSafeArea(.container, edges: .vertical)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    #endif

    private func suspendGallery() {
        cancelLongPress()
        transitionTask?.cancel()
        engine.finishTransitionReset()
        touchDownLocation = nil
        interactionActive = false
        textures.removeAll()
    }

    // MARK: - ReactBits Optical Backdrop + Animated Monochrome Vector Map Watermark

    @ViewBuilder
    private func galleryOpticalBackdrop(size: CGSize) -> some View {
        if reduceTransparency {
            Color(.sRGB, red: 0.042, green: 0.048, blue: 0.075, opacity: 1)
        } else if reduceMotion {
            Color.white
                .colorEffect(ShaderLibrary.showcaseBackdrop(
                    .float2(size),
                    .float(1.6),
                    .color(accentTone),
                    .float(0.68)
                ))
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !active || !isAutoScrolling)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                Color.white
                    .colorEffect(ShaderLibrary.showcaseBackdrop(
                        .float2(size),
                        .float(Float(t)),
                        .color(accentTone),
                        .float(0.68)
                    ))
            }
        }
    }

    private func cartographicWatermarkLayer(size: CGSize) -> some View {
        let baseMap = JourneyAtlasTexture(coordinates: mapCoordinates, style: .watermark)
            .frame(width: size.width * 1.18, height: size.height * 1.18)

        return Group {
            if reduceMotion {
                baseMap
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !active || !isAutoScrolling)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    let driftX = sin(t * 0.14) * 18.0
                    let scrollParallax = -sin(Double(engine.scrollY) * 0.0018) * 26.0
                    let driftY = cos(t * 0.11) * 12.0 + scrollParallax
                    baseMap
                        .offset(x: driftX, y: driftY)
                }
            }
        }
        // Keep the oversized, drifting map inside the viewport's layout bounds.
        .frame(width: size.width, height: size.height)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - Visible canvas

    private func highPerfCanvasStage(items: [PhotoContext], size: CGSize, compact: Bool) -> some View {
        let corner: CGFloat = compact ? 16 : 20

        let revision = library.photoIndexRevision
        let editRevision = library.editRevision
        let visible = active
        let running = visible && (isAutoScrolling || interactionActive)
        let plan = engine.plan(for: items, in: size, compact: compact, revision: revision, day: dayFilterID)

        return TimelineView(.animation(minimumInterval: interactionActive ? 1.0 / 120.0 : 1.0 / 60.0,
                                      paused: !running)) { timeline in
            let _ = running ? engine.step(now: timeline.date.timeIntervalSinceReferenceDate) : ()
            let placements = plan.placements(at: engine.scrollY)
            let window = TextureWindow(indices: placements.map(\.tile.photoIndex), day: dayFilterID,
                                       revision: revision, editRevision: editRevision, active: visible)
            let rawBend = Float(max(-1.0, min(1.0, engine.visualVelocity / 1280.0)))
            let bend: Float = abs(rawBend) > 0.012 ? rawBend * 0.62 : 0.0
            let pitch = Double(max(-5.5, min(5.5, -engine.visualVelocity / 240.0)))

            Canvas(opaque: false, rendersAsynchronously: false) { context, canvasSize in
                drawGallery(
                    in: &context,
                    size: canvasSize,
                    items: items,
                    placements: placements,
                    cornerRadius: corner
                )
            }
            .frame(width: size.width, height: size.height)
            .onChange(of: engine.settled) { _, resting in
                if resting { interactionActive = false }
            }
            .task(id: window) {
                guard window.active else { return }
                await preloadImages(for: items, placements: placements, height: size.height)
            }
            .layerEffect(
                ShaderLibrary.infiniteGalleryWarp(
                    .float2(Float(size.width), Float(size.height)),
                    .float(bend)
                ),
                maxSampleOffset: CGSize(width: 16, height: 36),
                isEnabled: abs(bend) > 0.04
            )
            .rotation3DEffect(.degrees(pitch), axis: (x: 1, y: 0, z: 0), perspective: 0.44)
        }
        .clipped()
        .contentShape(Rectangle())
        #if os(macOS)
        .overlay {
            if visible {
                GalleryPointerOverlay(
                    hasDayBar: journey.days.count > 1, revision: revision, day: dayFilterID,
                    resolve: { point in
                        guard touchDownLocation == nil, !engine.isDragging, !engine.isExploding,
                              abs(engine.visualVelocity) < 80, abs(engine.velocity) < 80,
                              let hit = engine.hitTest(point: point), items.indices.contains(hit.tile.photoIndex)
                        else { return nil }
                        let id = items[hit.tile.photoIndex].id
                        guard let texture = textures[id] else { return nil }
                        return GalleryHoverTarget(tileID: hit.tile.id, photoID: id, rect: hit.rect,
                                                  radius: corner, image: texture.pixels)
                    },
                    hold: { engine.isHoverLocked = $0 },
                    enter: { id, point in
                        guard !engine.isExploding, touchDownLocation == nil else { return }
                        onExplodeSpace(id, point)
                    },
                    scroll: { deltaY in
                        engine.applyScrollWheel(deltaY: deltaY)
                        interactionActive = true
                    }
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        #endif
        .gesture(unifiedPointerGesture(items: items))
    }

    private func drawGallery(
        in context: inout GraphicsContext,
        size: CGSize,
        items: [PhotoContext],
        placements: [InfiniteGalleryEngine.Placement],
        cornerRadius: CGFloat
    ) {
        let halfH = max(1, size.height * 0.5)
        let activePressID = engine.pressedTileID
        let charge = engine.pressCharge
        let explode = engine.explodeProgress
        let explodeOrigin = engine.explodeOrigin

        var heldTileDraw: (InfiniteGalleryEngine.LayoutTile, CGFloat)?

        for placement in placements {
            let tile = placement.tile
            let y = placement.y
            let visibleMinY = -tile.height * 0.72 - 36
            let visibleMaxY = size.height + tile.height * 0.72 + 36
            guard y >= visibleMinY && y <= visibleMaxY else { continue }

            if tile.id == activePressID && charge > 0.02 {
                heldTileDraw = (tile, y)
                continue
            }

            drawTile(
                tile,
                y: y,
                in: &context,
                halfH: halfH,
                items: items,
                cornerRadius: cornerRadius,
                isHeld: false,
                charge: charge,
                explode: explode,
                explodeOrigin: explodeOrigin
            )
        }

        if let (heldTile, heldY) = heldTileDraw {
            drawTile(
                heldTile,
                y: heldY,
                in: &context,
                halfH: halfH,
                items: items,
                cornerRadius: cornerRadius,
                isHeld: true,
                charge: charge,
                explode: explode,
                explodeOrigin: explodeOrigin
            )
        }
    }

    private func drawTile(
        _ tile: InfiniteGalleryEngine.LayoutTile,
        y: CGFloat,
        in context: inout GraphicsContext,
        halfH: CGFloat,
        items: [PhotoContext],
        cornerRadius: CGFloat,
        isHeld: Bool,
        charge: CGFloat,
        explode: CGFloat,
        explodeOrigin: CGPoint
    ) {
        guard items.indices.contains(tile.photoIndex) else { return }
        let photoID = items[tile.photoIndex].id

        var scale = InfiniteGalleryEngine.tileScale(y: y, halfHeight: halfH)
        #if os(macOS)
        var alpha: CGFloat = 1
        #else
        let centerProgress = (y - halfH) / halfH
        var alpha = max(0.32, 1.0 - max(0, abs(centerProgress) - 0.74) * 1.15)
        #endif
        var cx = tile.xCenter
        var cy = y

        if isHeld {
            scale *= (1.0 + charge * 0.068)
            alpha = 1.0
        } else if charge > 0.02 {
            alpha *= (1.0 - charge * 0.38)
            scale *= (1.0 - charge * 0.016)
        }

        if explode > 0.001 {
            let dx = cx - explodeOrigin.x
            let dy = cy - explodeOrigin.y
            cx += dx * explode * 0.45
            cy += dy * explode * 0.45
            scale *= isHeld ? (1.0 + explode * 0.16) : (1.0 - explode * 0.24)
            alpha *= max(0, 1.0 - explode * 1.15)
        }

        guard alpha > 0.01 else { return }

        let w = tile.width * scale
        let h = tile.height * scale
        let rect = CGRect(x: cx - w * 0.5, y: cy - h * 0.5, width: w, height: h)
        let rounded = Path(roundedRect: rect, cornerRadius: cornerRadius, style: .continuous)

        var baseContext = context
        baseContext.opacity = alpha

        if isHeld && charge > 0.04 {
            let glowExpand = 4.0 + charge * 11.0
            let auraRect = rect.insetBy(dx: -glowExpand, dy: -glowExpand)
            let auraPath = Path(roundedRect: auraRect, cornerRadius: cornerRadius + glowExpand * 0.65, style: .continuous)
            let auraGradient = Gradient(colors: [
                Radix.Mist.auraBlue.opacity(0.78 * charge),
                Radix.Mist.auraViolet.opacity(0.70 * charge),
                Radix.Mist.auraTeal.opacity(0.72 * charge),
            ])
            baseContext.stroke(
                auraPath,
                with: .linearGradient(
                    auraGradient,
                    startPoint: auraRect.origin,
                    endPoint: CGPoint(x: auraRect.maxX, y: auraRect.maxY)
                ),
                lineWidth: 2.0 + charge * 3.0
            )
        }

        if let tex = textures[photoID] {
            var clipped = baseContext
            clipped.clip(to: rounded)
            let drawRect = aspectFillRect(imageWidth: tex.width, imageHeight: tex.height, in: rect)
            clipped.draw(tex.image, in: drawRect)
        } else {
            baseContext.fill(rounded, with: .color(Color(.sRGB, red: 0.09, green: 0.10, blue: 0.14, opacity: 0.86)))
        }

        let borderColor = isHeld && charge > 0.05
            ? Radix.Mist.auraBlue.opacity(0.45 + charge * 0.55)
            : Radix.whiteA(3)
        baseContext.stroke(rounded, with: .color(borderColor), lineWidth: isHeld ? 1.2 : 0.65)
    }

    private func aspectFillRect(imageWidth: CGFloat, imageHeight: CGFloat, in target: CGRect) -> CGRect {
        guard imageWidth > 0, imageHeight > 0 else { return target }
        let scale = max(target.width / imageWidth, target.height / imageHeight)
        let w = imageWidth * scale
        let h = imageHeight * scale
        return CGRect(
            x: target.midX - w * 0.5,
            y: target.midY - h * 0.5,
            width: w,
            height: h
        )
    }

    // MARK: - Unified Pointer Gesture (Tap = Viewer, Drag = 120fps Scroll, Long-Press = Explode to 3D Space)

    private func unifiedPointerGesture(items: [PhotoContext]) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let now = Date.timeIntervalSinceReferenceDate
                if touchDownLocation == nil {
                    interactionActive = true
                    touchDownLocation = value.startLocation
                    dragStartScrollY = engine.scrollY
                    lastDragY = value.translation.height
                    lastDragTimestamp = now
                    didExceedDragSlop = false
                    didTriggerLongPress = false

                    if let hit = engine.hitTest(point: value.startLocation) {
                        engine.pressedTileID = hit.tile.id
                        engine.pressedPhotoIndex = hit.tile.photoIndex
                        engine.pressCharge = 0.05
                        scheduleLongPressExplosion(
                            tile: hit.tile,
                            origin: CGPoint(x: hit.rect.midX, y: hit.rect.midY),
                            items: items
                        )
                    }
                }

                let travel = hypot(value.translation.width, value.translation.height)
                if travel > 9 && !didTriggerLongPress {
                    if !didExceedDragSlop {
                        didExceedDragSlop = true
                        cancelLongPress()
                        engine.isDragging = true
                    }
                    engine.scrollY = dragStartScrollY - value.translation.height
                    let dt = max(0.008, now - lastDragTimestamp)
                    let dy = value.translation.height - lastDragY
                    let instVel = -dy / CGFloat(dt)
                    engine.velocity = max(-2200, min(2200, engine.velocity * 0.42 + instVel * 0.58))
                    lastDragY = value.translation.height
                    lastDragTimestamp = now
                }
            }
            .onEnded { value in
                cancelLongPress()
                defer {
                    touchDownLocation = nil
                    engine.isDragging = false
                    if !didTriggerLongPress {
                        engine.pressedTileID = nil
                        engine.pressedPhotoIndex = nil
                        if engine.settled { interactionActive = false }
                    }
                }

                if didTriggerLongPress { return }

                if didExceedDragSlop {
                    let predictedDelta = value.predictedEndTranslation.height - value.translation.height
                    let fling = max(-1850, min(1850, -predictedDelta * 2.05))
                    if abs(fling) > abs(engine.velocity) {
                        engine.velocity = fling
                    }
                } else if abs(engine.visualVelocity) < 320,
                          let hit = engine.hitTest(point: value.startLocation),
                          items.indices.contains(hit.tile.photoIndex) {
                    onOpenPhoto(items[hit.tile.photoIndex], .none)
                }
            }
    }

    private func scheduleLongPressExplosion(
        tile: InfiniteGalleryEngine.LayoutTile,
        origin: CGPoint,
        items: [PhotoContext]
    ) {
        longPressTask?.cancel()
        longPressTask = Task {
            #if os(iOS)
            try? await Task.sleep(for: .milliseconds(110))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            }
            try? await Task.sleep(for: .milliseconds(230))
            #else
            try? await Task.sleep(for: .milliseconds(340))
            #endif
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard !didExceedDragSlop, items.indices.contains(tile.photoIndex) else { return }
                didTriggerLongPress = true
                triggerExplosion(anchorID: items[tile.photoIndex].id, origin: origin)
            }
        }
    }

    private func cancelLongPress() {
        longPressTask?.cancel()
        longPressTask = nil
    }

    // MARK: - Floating Chrome

    @ViewBuilder
    private func floatingDayBar(compact: Bool) -> some View {
        if journey.days.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    JourneyFilterPill(title: "全部", isSelected: dayFilterID == nil) {
                        onSelectDay(nil)
                    }
                    ForEach(journey.days) { day in
                        let label = journey.filterLabel(for: day)
                        JourneyFilterPill(title: label, isSelected: dayFilterID == day.id) {
                            onSelectDay(day.id)
                        }
                    }
                }
                #if os(macOS)
                .padding(4)
                .background(Darkroom.void.opacity(reduceTransparency ? 1 : 0.84), in: Capsule())
                .overlay(Capsule().strokeBorder(Darkroom.hairline, lineWidth: Darkroom.hairlineWidth))
                #endif
                .padding(.horizontal, compact ? 16 : 28)
                .padding(.top, compact ? 8 : 10)
            }
        }
    }

    private func openSpace(items: [PhotoContext], size: CGSize) {
        let anchor = showGrid ? items.first?.id : engine.centerPhotoID(in: items, viewportSize: size)
        triggerExplosion(anchorID: anchor, origin: CGPoint(x: size.width * 0.5, y: size.height * 0.5))
    }

    #if !os(macOS)
    private func floatingBottomDock(items: [PhotoContext], viewportSize: CGSize, compact: Bool) -> some View {
        HStack(spacing: 10) {
            Button {
                openSpace(items: items, size: viewportSize)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "cube.transparent")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Darkroom.Luminous.spatialSpectrum)
                    Text("3D 空间")
                        .font(Darkroom.font(Darkroom.Typo.caption + 1, .semibold))
                        .foregroundStyle(Darkroom.ink)
                }
                .padding(.horizontal, 16)
                .frame(height: 40)
                .modifier(JourneyGlassCapsule(interactive: true, luminousBorder: true))
            }
            .buttonStyle(DarkroomPressStyle(scale: 0.94))
            .help("炸开为 3D 点云空间")
            .accessibilityLabel("进入 3D 点云空间")
            .accessibilityIdentifier("journey-explode-space")

            if !reduceMotion && !voiceOver {
                Button {
                    isAutoScrolling.toggle()
                } label: {
                    Image(systemName: isAutoScrolling ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Darkroom.ink)
                        .frame(width: 40, height: 40)
                        .modifier(JourneyGlassCapsule(interactive: true))
                }
                .buttonStyle(DarkroomPressStyle(scale: 0.94))
                .help(isAutoScrolling ? "暂停画廊流动" : "继续画廊流动")
                .accessibilityLabel(isAutoScrolling ? "暂停画廊流动" : "继续画廊流动")
            }
        }
        .padding(.bottom, compact ? 16 : 22)
    }

    #endif

    // MARK: - Accessible Static Fallback

    private func staticAccessibleGrid(items: [PhotoContext], size: CGSize, compact: Bool) -> some View {
        let cols = compact ? 2 : 3
        let spacing: CGFloat = compact ? 12 : 18
        let gridCols = Array(repeating: GridItem(.flexible(), spacing: spacing), count: cols)

        return ScrollView {
            LazyVGrid(columns: gridCols, spacing: spacing) {
                ForEach(items) { context in
                    Button {
                        onOpenPhoto(context, .none)
                    } label: {
                        JourneyImage(
                            source: context.photo.imageSource(archiveFolder: library.archiveFolder),
                            limit: 640,
                            contentMode: .fill,
                            recipe: library.recipe(for: context.id),
                            allowHDR: false, galleryID: context.id
                        )
                        .aspectRatio(max(0.75, min(1.45, context.photo.aspectRatio)), contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: Darkroom.Radius.large, style: .continuous))
                    }
                    .buttonStyle(DarkroomPressStyle(scale: 0.98))
                    .accessibilityLabel(context.photo.name)
                    .accessibilityHint("打开原图，也可从操作菜单选择入画")
                    .accessibilityAction(named: "入画") { onExplodeSpace(context.id, nil) }
                    .contextMenu {
                        Button("入画", systemImage: "cube.transparent") { onExplodeSpace(context.id, nil) }
                    }
                    .onLongPressGesture(minimumDuration: 0.35) {
                        onExplodeSpace(context.id, nil)
                    }
                }
            }
            .padding(.horizontal, compact ? 16 : 32)
            .padding(.top, journey.days.count > 1 ? 62 : 24)
            .padding(.bottom, 96)
        }
        #if os(macOS)
        .overlayPreferenceValue(GalleryGridFrames.self) { cells in
            if !reduceMotion && !voiceOver && !isPausedForSpace && scenePhase == .active && library.activeViewer == nil {
                GeometryReader { proxy in
                    let tiles = cells.map { cell in
                        GalleryHoverTarget(tileID: cell.id, photoID: cell.id, rect: proxy[cell.bounds],
                                           radius: Darkroom.Radius.large, image: cell.image)
                    }
                    GalleryPointerOverlay(
                        hasDayBar: journey.days.count > 1, revision: library.photoIndexRevision, day: dayFilterID,
                        resolve: { p in
                            tiles.first { tile in
                                tile.rect.contains(p) && Path(roundedRect: tile.rect, cornerRadius: tile.radius,
                                                               style: .continuous).contains(p)
                            }
                        },
                        hold: { _ in },
                        enter: { id, point in onExplodeSpace(id, point) }
                    )
                    .accessibilityHidden(true)
                }
                .allowsHitTesting(false)
            }
        }
        #endif
    }

    // Only retain visible thumbnails and a short lead on both sides. Start at
    // the viewport center so a long trip opens without decoding every photo.
    private func preloadImages(
        for items: [PhotoContext], placements: [InfiniteGalleryEngine.Placement], height: CGFloat
    ) async {
        let ordered = placements.sorted { abs($0.y - height / 2) < abs($1.y - height / 2) }
        var seen: Set<String> = []
        let visible = ordered.compactMap { placement -> PhotoContext? in
            let index = placement.tile.photoIndex
            guard items.indices.contains(index), seen.insert(items[index].id).inserted else { return nil }
            return items[index]
        }
        let folder = library.archiveFolder
        let recipes = library.edits
        let keep = textures.filter { id, texture in
            seen.contains(id) && (recipes[id] ?? .default) == texture.recipe
        }
        if keep.count != textures.count { textures = keep }
        await withTaskGroup(of: (String, CGImage?).self) { group in
            var pending: [String: JourneyImageSource] = [:]
            @MainActor func receive(_ id: String, _ image: CGImage?) {
                guard !Task.isCancelled, let source = pending.removeValue(forKey: id), let image else { return }
                textures[id] = InfiniteGalleryEngine.CachedTexture(
                    source: source, recipe: recipes[id] ?? .default, pixels: image
                )
            }
            for item in visible {
                guard !Task.isCancelled else { return }
                guard let source = item.photo.imageSource(archiveFolder: folder),
                      textures[item.id]?.source != source else { continue }
                let id = item.id
                textures[id] = nil
                let recipe = recipes[id] ?? .default
                pending[id] = source
                group.addTask {
                    let image = await PhotoProcessor.shared.render(source: source, recipe: recipe,
                                                                   limit: 640, allowHDR: false)
                    return (id, image)
                }
                if pending.count == 3, let (id, image) = await group.next() { receive(id, image) }
            }
            for await (id, image) in group { receive(id, image) }
        }
    }

    private func triggerExplosion(anchorID: String?, origin: CGPoint) {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif

        guard active else {
            onExplodeSpace(anchorID, nil)
            return
        }

        interactionActive = true
        engine.explodeOrigin = origin
        engine.isExploding = true
        engine.explodeProgress = 0.02

        transitionTask?.cancel()
        transitionTask = Task {
            try? await Task.sleep(for: .milliseconds(145))
            guard !Task.isCancelled else { return }
            onExplodeSpace(anchorID, nil)
        }
    }
}
