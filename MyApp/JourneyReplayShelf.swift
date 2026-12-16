import SwiftUI

/// Concentrated Gemini-inspired optical light wash that follows focus and diffuses gently into the canvas.
struct JourneyLightWash: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var tint: Color?

    let source: JourneyImageSource?
    var strength = 0.68
    var travel = 0.0
    var elevation = 0.0

    var body: some View {
        GeometryReader { geometry in
            let radius = max(geometry.size.width, geometry.size.height)
            let photoColor = tint ?? Radix.Mist.auraBlue
            let focus = CGPoint(x: 0.50 + sin(travel * 0.72) * 0.14, y: 0.42 + elevation * 0.12)
            let intensity = strength
            ZStack {
                Darkroom.void
                if !reduceTransparency {
                    RadialGradient(
                        colors: [photoColor.opacity(0.30 * intensity), .clear],
                        center: UnitPoint(x: 0.22, y: 0.26),
                        startRadius: 0,
                        endRadius: radius * 0.74
                    )
                    if reduceMotion {
                        Self.spectrum(at: 0, size: geometry.size, focus: focus, color: photoColor, intensity: intensity)
                    } else {
                        Color.clear.keyframeAnimator(initialValue: 0.0, trigger: source?.cacheKey) { _, pulse in
                            Self.spectrum(at: pulse, size: geometry.size, focus: focus, color: photoColor, intensity: intensity)
                        } keyframes: { _ in
                            KeyframeTrack(\.self) {
                                LinearKeyframe(0.0, duration: 0.06)
                                CubicKeyframe(1.0, duration: 0.62)
                            }
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: source?.cacheKey) {
            let rgb: SIMD3<Double>?
            if let source {
                rgb = await PhotoProcessor.shared.journeyCover(
                    source: source,
                    recipe: .default,
                    allowHDR: false,
                    limit: 144
                )?.tone
            } else {
                rgb = nil
            }
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.7)) {
                tint = rgb.map { Color(.sRGB, red: $0.x, green: $0.y, blue: $0.z) }
            }
        }
    }

    private nonisolated static func spectrum(
        at pulse: Double,
        size: CGSize,
        focus: CGPoint,
        color: Color,
        intensity: Double
    ) -> some View {
        Radix.whiteA(12)
            .colorEffect(ShaderLibrary.chromaticAtmosphere(
                .float2(size),
                .float(pulse),
                .float2(focus),
                .color(color),
                .color(Radix.Mist.auraBlue),
                .color(Radix.Mist.auraViolet),
                .color(Radix.Mist.auraTeal),
                .float(intensity)
            ))
    }
}

/// Editorial / temporal spotlight entry curated for the top open showcase card.
struct JourneySpotlightItem: Identifiable, Equatable {
    let journey: Journey
    let cue: String

    var id: String { journey.id }

    static func == (lhs: JourneySpotlightItem, rhs: JourneySpotlightItem) -> Bool {
        lhs.journey.id == rhs.journey.id && lhs.cue == rhs.cue
    }

    /// Curates timely & eye-catching journeys (seasonal anniversary, most recent, spatial, richest multi-day)
    /// so every spotlight push feels intentional rather than an arbitrary dump.
    static func curate(from journeys: [Journey], featuredMemoryJourneyID: String?, now: Date = .now) -> [JourneySpotlightItem] {
        let eligible = journeys.filter { $0.photoCount >= 3 }
        let pool = eligible.isEmpty ? journeys.filter { $0.photoCount > 0 } : eligible
        guard !pool.isEmpty else { return [] }

        let cal = Calendar(identifier: .gregorian)
        let todayMD = cal.dateComponents([.year, .month, .day], from: now)
        let currentYear = todayMD.year ?? 2026
        let currentOrdinal = cal.ordinality(of: .day, in: .year, for: now) ?? 1

        var picked: [JourneySpotlightItem] = []
        var usedIDs = Set<String>()

        func add(_ journey: Journey, cue: String) {
            guard !usedIDs.contains(journey.id), picked.count < 5 else { return }
            usedIDs.insert(journey.id)
            let spokenCue = journey.latestDay.isEmpty ? JourneyDay.keepsakes : cue
            picked.append(JourneySpotlightItem(journey: journey, cue: spokenCue))
        }

        // 1. Seasonal / On-This-Day resonance (±18 days in a previous year, or active memory)
        if let memoryID = featuredMemoryJourneyID, let memoryJourney = pool.first(where: { $0.id == memoryID }) {
            add(memoryJourney, cue: "重温旅程")
        } else if let seasonal = pool.first(where: { journey in
            guard let date = DayFormat.date(journey.firstDay) else { return false }
            let comps = cal.dateComponents([.year], from: date)
            guard (comps.year ?? currentYear) < currentYear,
                  let ord = cal.ordinality(of: .day, in: .year, for: date) else { return false }
            let diff = min(abs(ord - currentOrdinal), 365 - abs(ord - currentOrdinal))
            return diff <= 18
        }) {
            add(seasonal, cue: "往年此时")
        }

        // 2. Most recent journey
        if let latest = pool.first {
            add(latest, cue: "最近")
        }

        // 3. Spatial depth highlight
        if let spatial = pool.first(where: { $0.hasSpatialCover && !usedIDs.contains($0.id) }) {
            add(spatial, cue: "空间精选")
        }

        // 4. Richest multi-day travel story
        if let richest = pool
            .filter({ !usedIDs.contains($0.id) })
            .max(by: { ($0.days.count, $0.photoCount) < ($1.days.count, $1.photoCount) }) {
            let datedCount = richest.days.count(where: { $0.captureDate != nil })
            add(richest, cue: datedCount > 1 ? "\(datedCount)日纪行" : "精选时刻")
        }

        // 5. Fill remaining up to 5 with diverse journeys
        for journey in pool where picked.count < 5 {
            let cue = journey.shortRegionTag.isEmpty ? journey.dateCaption : journey.shortRegionTag
            add(journey, cue: cue.isEmpty ? "精选" : cue)
        }

        return picked
    }
}

/// Draw once per cover and fade its colour into the curved photo strip.
private struct JourneyReplayBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let source: JourneyImageSource?
    @State private var tint = Radix.Mist.auraBlue

    var body: some View {
        ZStack {
            Darkroom.theater
            if !reduceTransparency {
                GeometryReader { geo in
                    RadialGradient(colors: [tint.opacity(0.74), tint.opacity(0.25), .clear],
                                   center: .init(x: 0.73, y: 1.08), startRadius: 0,
                                   endRadius: max(geo.size.width * 0.46, geo.size.height))
                }
                JourneyContours()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: source?.cacheKey) {
            let tone: SIMD3<Double>?
            if let source {
                tone = await PhotoProcessor.shared.journeyCover(source: source, recipe: .default,
                                                                allowHDR: false, limit: 120)?.tone
            } else {
                tone = nil
            }
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) {
                tint = tone.map { Color(.sRGB, red: $0.x, green: $0.y, blue: $0.z) } ?? Radix.Mist.auraBlue
            }
        }
    }
}

/// A cover opens the journey. The strip opens individual photos in the same order.
struct JourneyReplayShelf: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize

    @AppStorage("journey.home.replayAutoPlay") private var autoPlay = true
    @State private var selection: String?
    @State private var isInView = true
    @State private var isHovering = false
    @State private var coverHovered = false

    let items: [JourneySpotlightItem]
    let compact: Bool
    let height: CGFloat
    let onOpen: (String, String?) -> Void
    var onOpenSpace: ((String, String?) -> Void)? = nil

    private var selectedIndex: Int {
        items.firstIndex { $0.id == selection } ?? 0
    }

    private var stacked: Bool { compact || typeSize.isAccessibilitySize }
    private var canPlay: Bool { !reduceMotion && !voiceOver }
    private var visible: Bool { isInView && scenePhase == .active && library.activeViewer == nil }

    var body: some View {
        if !items.isEmpty {
            let item = items[selectedIndex]
            let journey = item.journey
            let photos = library.photoContexts(for: journey)
            let cover = library.coverPhoto(for: journey) ?? photos.first?.photo
            let source = cover?.imageSource(archiveFolder: library.archiveFolder)
            let hasStrip = photos.count > 1
            let title = library.title(for: journey)
            let shape = RoundedRectangle(cornerRadius: Darkroom.Radius.showcase, style: .continuous)
            GeometryReader { proxy in
                let width = proxy.size.width
                let tileWidth = min(148, max(86, min(width * 0.185, (height - 102) / 1.36)))
                let tile = stacked ? CGSize(width: 86, height: 98) : CGSize(width: tileWidth, height: tileWidth * 1.36)
                let spacing: CGFloat = stacked || width < 710 ? 8 : 12
                let reelWidth = stacked ? width : width * 0.51
                let loops = photos.count > 2 && CGFloat(photos.count) * (tile.width + spacing) > reelWidth - 28
                let playing = visible && canPlay && autoPlay && !isHovering && loops

                ZStack(alignment: .topLeading) {
                    if hasStrip { JourneyReplayBackdrop(source: source) }

                    JourneyImage(
                        source: source, limit: stacked ? 1080 : 1600,
                        recipe: cover.map { library.recipe(for: $0.id) } ?? .default,
                        allowHDR: library.hdrEnabled, dynamicRange: .constrainedHigh, fadeOnLoad: true
                    )
                    .scaleEffect(coverHovered && !reduceMotion ? 1.037 : 1)
                    .animation(reduceMotion ? nil : .journalFlow, value: coverHovered)
                    .overlay {
                        LinearGradient(
                            stops: [
                                .init(color: .black.opacity(0.06), location: 0),
                                .init(color: .black.opacity(0.08), location: 0.34),
                                .init(color: .black.opacity(0.72), location: 0.86),
                                .init(color: .black.opacity(0.84), location: 1)
                            ], startPoint: .top, endPoint: .bottom
                        )
                    }
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .white, location: stacked ? 0.73 : 0.44),
                                .init(color: hasStrip ? .clear : .white, location: 1)
                            ],
                            startPoint: stacked ? .top : .leading, endPoint: stacked ? .bottom : .trailing
                        )
                    }
                    .frame(width: stacked || !hasStrip ? width : width * 0.70,
                           height: stacked && hasStrip ? proxy.size.height - 57 : proxy.size.height)
                    .id(journey.id)
                    .transition(reduceMotion ? .identity : .opacity)
                    .allowsHitTesting(false)

                    coverButton(item: item, title: title, width: width)
                        .frame(width: stacked || !hasStrip ? width : width * 0.50,
                               height: stacked && hasStrip ? proxy.size.height - 110 : proxy.size.height)
                        .onHover { coverHovered = $0 }
                        .simultaneousGesture(switchGesture)

                    if hasStrip {
                        JourneyPhotoStripReel(
                            photos: photos, archiveFolder: library.archiveFolder,
                            tileSize: tile, spacing: spacing,
                            isAutoScrolling: playing, isVisible: visible, loops: loops && canPlay,
                            onSelectPhoto: { index in
                                library.openViewer(PhotoSelection(sequence: photos, index: index))
                            }
                        )
                        .frame(width: reelWidth, height: tile.height + (stacked ? 28 : 68))
                        .onHover { isHovering = $0 }
                        .id(journey.id)
                        .transition(reduceMotion ? .identity : .offset(x: 25).combined(with: .opacity))
                        .offset(y: stacked ? 0 : 16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: stacked ? .bottom : .trailing)
                    }

                    cardUtilityControls(journey: journey, cover: cover, loops: loops,
                                        single: photos.count == 1 ? photos.first : nil)
                        .padding(stacked ? 8 : 12)
                        .frame(maxWidth: .infinity, alignment: .topTrailing)
                }
                .background(Darkroom.surface)
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(
                        reduceTransparency ? AnyShapeStyle(Darkroom.hairline) : AnyShapeStyle(Darkroom.Luminous.specularRim),
                        lineWidth: Darkroom.hairlineWidth
                    )
                    .allowsHitTesting(false)
                }
            }
            .frame(height: typeSize.isAccessibilitySize ? 416 : height)
            .onScrollVisibilityChange(threshold: 0.2) { isInView = $0 }
            .onChange(of: items.map(\.id)) { _, ids in
                if let selection, !ids.contains(selection) { self.selection = nil }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home-journey-replay")
        }
    }

    private func coverButton(item: JourneySpotlightItem, title: String, width: CGFloat) -> some View {
        let journey = item.journey
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                onOpen(journey.id, nil)
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Spacer(minLength: 0)
                    HStack(spacing: 12) {
                        Text(title)
                            .font(.system(size: stacked ? 26 : min(40, max(26, width * 0.053)), weight: .medium))
                            .tracking(-0.7)
                            .lineLimit(2)
                            .minimumScaleFactor(0.76)
                            .multilineTextAlignment(.leading)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: stacked ? 15 : 20, weight: .medium))
                            .offset(x: coverHovered && !reduceMotion ? 3 : 0, y: coverHovered && !reduceMotion ? -3 : 0)
                            .animation(reduceMotion ? nil : .journalGlide, value: coverHovered)
                            .accessibilityHidden(true)
                    }
                    if !journey.dateCaption.isEmpty && title != journey.dateCaption {
                        Text(journey.dotDateCaption)
                            .font(.system(size: stacked ? 13 : 15, weight: .medium).monospacedDigit())
                            .foregroundStyle(Radix.whiteA(11))
                            .lineLimit(1)
                    }
                }
                .id(journey.id)
                .transition(reduceMotion ? .identity : .offset(y: 10).combined(with: .opacity))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.32), radius: 6, y: 2)
                .padding(.leading, stacked || width < 710 ? 20 : 32)
                .padding(.trailing, 12)
                .padding(.top, 44)
                .padding(.bottom, items.count > 1 ? 2 : 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .contentShape(Rectangle())
            }
            .buttonStyle(DarkroomPressStyle(scale: 0.99))
            .accessibilityLabel(title)
            .accessibilityValue(EditorialDate.join([item.cue, journey.dateCaption]))
            .accessibilityIdentifier("replay-open-journey")
            #if os(macOS)
            .onMoveCommand { direction in
                if direction == .left { select(selectedIndex - 1) }
                if direction == .right { select(selectedIndex + 1) }
            }
            #endif
            if items.count > 1 {
                HStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, entry in
                        let active = i == selectedIndex
                        Button { select(i) } label: {
                            Capsule()
                                .fill(active ? AnyShapeStyle(Darkroom.sunrise) : AnyShapeStyle(.white.opacity(0.42)))
                                .frame(width: active ? 26 : 16, height: 4)
                                .frame(width: 34, height: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(library.title(for: entry.journey))
                        .accessibilityLabel(library.title(for: entry.journey))
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
                .padding(.leading, stacked || width < 710 ? 16 : 28)
            }
        }
        .padding(.bottom, stacked ? 0 : 14)
    }

    private var switchGesture: some Gesture {
        DragGesture(minimumDistance: 18).onEnded { value in
            let dx = value.translation.width
            guard abs(dx) > 36, abs(dx) > abs(value.translation.height) * 1.5 else { return }
            select(selectedIndex + (dx < 0 ? 1 : -1))
        }
    }

    private func select(_ index: Int) {
        guard items.count > 1 else { return }
        let next = items[(index + items.count) % items.count].id
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) { selection = next }
    }

    private func cardUtilityControls(journey: Journey, cover: JourneyPhoto?, loops: Bool, single: PhotoContext?) -> some View {
        HStack(spacing: 0) {
            if let single {
                Button {
                    library.openViewer(PhotoSelection(sequence: [single], index: 0))
                } label: {
                    Label("查看照片", systemImage: "photo")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.leading, 14)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("replay-single-photo")
            }
            if let onOpenSpace {
                Button { onOpenSpace(journey.id, cover?.id) } label: {
                    #if os(macOS)
                    Label("入画", systemImage: "cube.transparent")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.leading, 14)
                        .padding(.trailing, canPlay && loops ? 6 : 14)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                    #else
                    Image(systemName: "cube.transparent")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                    #endif
                }
                #if os(macOS)
                .help("进入这趟旅程的三维画廊")
                .accessibilityLabel("入画")
                .accessibilityHint("走进封面照片，用方向键切换视角和照片")
                #else
                .help("空间浏览")
                .accessibilityLabel("空间浏览")
                #endif
                .accessibilityIdentifier("replay-open-space")
            }
            if canPlay && loops {
                Button { autoPlay.toggle() } label: {
                    Image(systemName: autoPlay ? "pause.fill" : "play.fill")
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .help(autoPlay ? "暂停放映" : "继续放映")
                .accessibilityLabel(autoPlay ? "暂停放映" : "继续放映")
                .accessibilityIdentifier("replay-playback")
            }
        }
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(.white)
        .buttonStyle(DarkroomPressStyle(scale: 0.94))
        .background(Darkroom.theater.opacity(reduceTransparency ? 1 : 0.72), in: Capsule())
        .overlay(Capsule(style: .circular).strokeBorder(.white.opacity(0.26), lineWidth: 1).allowsHitTesting(false))
    }
}

/// Seamless, continuously auto-scrolling horizontal photo strip with Codrops ClothCarousel fabric inertia.
/// Pure photography: zero location tags stamped over thumbnails.
private struct JourneyPhotoStripReel: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let photos: [PhotoContext]
    let archiveFolder: URL?
    let tileSize: CGSize
    let spacing: CGFloat
    let isAutoScrolling: Bool
    let isVisible: Bool
    let loops: Bool
    let onSelectPhoto: (Int) -> Void

    @State private var hovered: Int?
    @State private var scrollOffset: CGFloat = 0
    @State private var velocity: CGFloat = 0
    @State private var smoothedVelocity: CGFloat = 0
    @State private var phase: Double = 0
    @State private var lastTick: TimeInterval?
    @State private var dragStartOffset: CGFloat?
    @State private var lastDragX: CGFloat = 0
    @State private var lastDragTime: TimeInterval = 0

    private var itemStride: CGFloat { tileSize.width + spacing }

    var body: some View {
        if reduceMotion || !loops {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: spacing) {
                    ForEach(photos.enumerated(), id: \.element.id) { idx, context in
                        let center = CGFloat(idx) - CGFloat(photos.count - 1) / 2
                        let position = CGFloat(min(1, max(-1, center * 0.72)))
                        photoCard(context, index: idx, clothVelocity: 0, yaw: 0)
                            .rotationEffect(.degrees(reduceMotion ? 0 : position * 7))
                            .offset(y: reduceMotion ? 0 : position * position * tileSize.height * 0.065)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, reduceMotion ? 0 : tileSize.height * 0.1)
            }
            .defaultScrollAnchor(.center, for: .alignment)
        } else {
            GeometryReader { geometry in
                let viewportWidth = max(1, geometry.size.width)
                let visibleSlots = Int(ceil(viewportWidth / itemStride)) + 3
                let normalizedVel = Float(max(-1.0, min(1.0, smoothedVelocity / 520.0)))
                let clothYaw = Double(max(-10.0, min(10.0, -smoothedVelocity / 68.0)))

                let paused = !isVisible || (!isAutoScrolling && abs(velocity) < 1 && dragStartOffset == nil)
                let first = Int(floor(scrollOffset / itemStride)) - 1
                let interval = abs(velocity) > 65 || dragStartOffset != nil ? 1.0 / 60.0 : 1.0 / 30.0
                TimelineView(.animation(minimumInterval: interval, paused: paused)) { timeline in
                    ZStack(alignment: .leading) {
                        // Keep each visible image's identity as the leading edge moves by one slot.
                        ForEach(first..<(first + visibleSlots), id: \.self) { baseIndex in
                            let wrappedIndex = ((baseIndex % photos.count) + photos.count) % photos.count
                            let xPosition = CGFloat(baseIndex) * itemStride - scrollOffset + 18
                            let normalizedCenter = (xPosition + tileSize.width * 0.5) / viewportWidth
                            let distance = min(1, max(-1, (normalizedCenter - 0.5) * 2))
                            let arc = distance * distance

                            photoCard(
                                photos[wrappedIndex],
                                index: wrappedIndex,
                                clothVelocity: normalizedVel,
                                yaw: clothYaw
                            )
                            .rotationEffect(.degrees(distance * 9))
                            .scaleEffect(1 - arc * 0.047)
                            .position(x: xPosition + tileSize.width * 0.5,
                                      y: geometry.size.height * 0.5 + (arc - 0.36) * tileSize.height * 0.135)
                        }
                    }
                    .frame(width: viewportWidth, height: geometry.size.height)
                    .onChange(of: timeline.date) { _, now in
                        advance(to: now.timeIntervalSinceReferenceDate)
                    }
                }
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .white, location: 0.06),
                            .init(color: .white, location: 0.94),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                }
                .contentShape(Rectangle())
                .simultaneousGesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { value in
                            guard dragStartOffset != nil || abs(value.translation.width) > abs(value.translation.height) else { return }
                            let now = Date.timeIntervalSinceReferenceDate
                            if dragStartOffset == nil {
                                dragStartOffset = scrollOffset
                                lastDragX = value.translation.width
                                lastDragTime = now
                            }
                            if let start = dragStartOffset {
                                scrollOffset = start - value.translation.width
                            }
                            let dt = max(0.008, now - lastDragTime)
                            let dx = value.translation.width - lastDragX
                            let inst = -dx / CGFloat(dt)
                            velocity = max(-1400, min(1400, velocity * 0.4 + inst * 0.6))
                            lastDragX = value.translation.width
                            lastDragTime = now
                        }
                        .onEnded { value in
                            guard dragStartOffset != nil else { return }
                            let predicted = value.predictedEndTranslation.width - value.translation.width
                            let fling = max(-1100, min(1100, -predicted * 1.8))
                            if abs(fling) > abs(velocity) { velocity = fling }
                            dragStartOffset = nil
                            lastTick = nil
                        }
                )
            }
            .onChange(of: isVisible) { _, visible in
                if !visible {
                    velocity = 0
                    smoothedVelocity = 0
                    dragStartOffset = nil
                    lastTick = nil
                }
            }
        }
    }

    private func advance(to timestamp: TimeInterval) {
        defer { lastTick = timestamp }
        guard let lastTick else { return }
        let dt = CGFloat(min(0.05, max(0, timestamp - lastTick)))
        guard dt > 0 else { return }

        if dragStartOffset == nil {
            let cruise: CGFloat = isAutoScrolling ? 26.0 : 0.0
            let decay = CGFloat(pow(0.08, Double(dt)))
            velocity = cruise + (velocity - cruise) * decay
            scrollOffset += velocity * dt
        }
        smoothedVelocity += (velocity - smoothedVelocity) * min(1.0, dt * 11.0)
        phase += Double(dt) * (1.2 + Double(abs(smoothedVelocity)) * 0.006)
    }

    private func photoCard(_ context: PhotoContext, index: Int, clothVelocity: Float, yaw: Double) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: Darkroom.Radius.concentric(outer: Darkroom.Radius.showcase, inset: 11),
            style: .continuous
        )
        return Button {
            guard !loops || abs(smoothedVelocity) < 180 else { return }
            onSelectPhoto(index)
        } label: {
            JourneyImage(
                source: context.photo.imageSource(archiveFolder: archiveFolder),
                limit: 420,
                contentMode: .fill,
                recipe: library.recipe(for: context.id),
                allowHDR: library.hdrEnabled,
                dynamicRange: .constrainedHigh,
                fadeOnLoad: true
            )
            .frame(width: tileSize.width, height: tileSize.height)
            .layerEffect(
                ShaderLibrary.clothCarouselWarp(
                    .float2(Float(tileSize.width), Float(tileSize.height)),
                    .float(clothVelocity),
                    .float(Float(phase))
                ),
                maxSampleOffset: CGSize(width: 24, height: 14),
                isEnabled: abs(clothVelocity) > 0.10
            )
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(.white.opacity(hovered == index ? 0.97 : 0.52), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .rotation3DEffect(.degrees(yaw), axis: (x: 0, y: 1, z: 0), perspective: 0.42)
            .shadow(color: Color.black.opacity(0.32), radius: 10, y: 6)
            .offset(y: hovered == index && !reduceMotion ? -9 : 0)
            .animation(reduceMotion ? nil : .journalSnap, value: hovered == index)
            .contentShape(shape)
        }
        .buttonStyle(DarkroomPressStyle(scale: 0.96))
        .onHover { inside in
            if inside { hovered = index } else if hovered == index { hovered = nil }
        }
        .accessibilityLabel(context.photo.name)
        .accessibilityIdentifier("reel-photo-\(context.id)")
        .contextMenu {
            let favorite = library.favorites.contains(context.id)
            Button(favorite ? "移出收藏" : "加入收藏", systemImage: favorite ? "heart.slash" : "heart") {
                library.toggleFavorite(context.id)
            }
            if let id = context.journeyID {
                Button("设为旅程封面", systemImage: "photo") { library.setCoverPhoto(context.id, for: id) }
            }
        }
    }
}
