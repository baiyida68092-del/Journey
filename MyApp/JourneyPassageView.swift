#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Keep the original multi-photo corridor available, opening it around the selected
/// photo rather than silently moving people to photo 36 of a long journey.
struct JourneySpaceGallery: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let journey: Journey
    let photos: [PhotoContext]
    let onRequestDismiss: (() -> Void)?
    @State private var currentID: String?
    @State private var entryAnchor: SIMD2<Float>?
    @State private var corridor: [PhotoContext]?

    init(journey: Journey, photos: [PhotoContext], startingAt photoID: String?, anchor: SIMD2<Float>? = nil,
         onRequestDismiss: (() -> Void)? = nil) {
        self.journey = journey
        self.photos = photos
        self.onRequestDismiss = onRequestDismiss
        _currentID = State(initialValue: photoID ?? photos.first?.id)
        _entryAnchor = State(initialValue: anchor)
    }

    static func corridorRange(count: Int, selected: Int) -> Range<Int> {
        let n = min(SpatialUniverseGeometry.maxClusters, count)
        let start = min(max(selected - n / 2, 0), count - n)
        return start..<(start + n)
    }

    var body: some View {
        Group {
            if photos.isEmpty {
                ContentUnavailableView("暂无照片", systemImage: "photo")
            } else if let corridor {
                JourneySpaceCorridor(journey: journey, photos: corridor, startingAt: currentID,
                                     onRequestDismiss: onRequestDismiss, onFocusedPhoto: { currentID = $0 })
            } else {
                JourneyPassageView(photos: photos, currentID: $currentID, entryAnchor: entryAnchor,
                                   onRequestDismiss: onRequestDismiss)
            }
        }
        .onChange(of: currentID) { entryAnchor = nil }
        .background(Color.black.ignoresSafeArea())
        .toolbar {
            if !photos.isEmpty && library.activeViewer == nil {
                ToolbarItem(placement: .primaryAction) {
                    Button(corridor == nil ? "点云长廊" : "入画",
                           systemImage: corridor == nil ? "square.stack.3d.up" : "figure.walk") {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                            if corridor == nil {
                                entryAnchor = nil
                                let index = photos.firstIndex { $0.id == currentID } ?? 0
                                corridor = Array(photos[Self.corridorRange(count: photos.count, selected: index)])
                            } else {
                                corridor = nil
                            }
                        }
                    }
                    .help(corridor == nil ? "切换到点云长廊" : "回到入画")
                    .accessibilityIdentifier("space-switch-mode")
                }
            }
        }
    }
}

private struct JourneyPassageView: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @State private var player = PassagePlayer()
    @State private var showingStrip = false
    @State private var showingHelp = false
    @State private var exportTask: Task<Void, Never>?
    @State private var exportProgress: Double = 0
    @State private var failure: String?
    @State private var retry = 0
    let photos: [PhotoContext]
    @Binding var currentID: String?
    let entryAnchor: SIMD2<Float>?
    let onRequestDismiss: (() -> Void)?

    private var index: Int { photos.firstIndex { $0.id == currentID } ?? 0 }
    private var ready: Bool { player.artwork != nil }
    private var active: Bool { phase == .active && library.activeViewer == nil }
    private var atCloud: Bool { abs(player.level - PassagePose.cloud) < 0.01 }

    var body: some View {
        let position = index
        let photo = photos[position].photo
        let source = photo.imageSource(archiveFolder: library.archiveFolder)
        let recipe = library.recipe(for: photo.id)
        GeometryReader { geo in
            let compact = geo.size.width < 750
            ZStack {
                Color.black.ignoresSafeArea()
                PassageCanvas(player: player, active: active)
                    .opacity(ready ? 1 : 0)
                    .accessibilityLabel(photo.name)
                    .accessibilityHint("点按照片中的位置，向那里走近")
                    .accessibilityAction { player.go(1) }
                    .accessibilityIdentifier("passage-canvas")

                if !ready {
                    if let message = player.error {
                        ContentUnavailableView {
                            Label(message, systemImage: "photo")
                        } actions: {
                            Button("重试") { retry += 1 }
                        }
                    } else {
                        JourneyImage(source: source, limit: entryAnchor == nil ? 1280 : 640, contentMode: .fit, recipe: recipe)
                            .opacity(entryAnchor == nil ? 1 : 0.32)
                            .frame(width: geo.size.width * 0.785, height: geo.size.height * 0.785)
                            .offset(y: -geo.size.height * 0.0275)
                            .allowsHitTesting(false)
                    }
                }
                if photos.count > 1 {
                    HStack {
                        arrow(-1, at: position)
                        Spacer()
                        arrow(1, at: position)
                    }
                    .padding(.horizontal, compact ? 12 : 24)
                }
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    dock(photo: photo, position: position, compact: compact)
                        .padding(.horizontal, compact ? 12 : 26)
                        .padding(.top, 26)
                        .padding(.bottom, compact ? 14 : 20)
                        .background(LinearGradient(colors: [.clear, .black.opacity(0.55)],
                                                   startPoint: .top, endPoint: .bottom).allowsHitTesting(false))
                }
            }
        }
        .foregroundStyle(.white)
        .focusable(true, interactions: .automatic)
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
        .onKeyPress(.upArrow) { player.go(player.level < 0.42 ? PassagePose.cloud : 1); return .handled }
        .onKeyPress(.downArrow) { player.go(player.level > 0.44 ? PassagePose.cloud : 0); return .handled }
        .onKeyPress(.space) { player.toggleOriginal(); return .handled }
        .onKeyPress(.return) { openPhoto(); return .handled }
        .onKeyPress("r") { player.reset(); return .handled }
        .onKeyPress(.escape) { back(); return .handled }
        .toolbar { actions }
        .task(id: "\(photo.id)|\(source?.cacheKey ?? "")|\(recipe.cacheKey)|\(retry)") {
            focused = true
            player.setMotion(reduceMotion)
            await player.load(photo: photo, source: source, recipe: recipe, entryAnchor: entryAnchor)
        }
        .onChange(of: active) { _, visible in if visible { focused = true } }
        .onChange(of: reduceMotion) { _, value in player.setMotion(value) }
        .alert("无法导出短片", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(failure ?? "") }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journey-space-gallery")
    }

    @ToolbarContentBuilder private var actions: some ToolbarContent {
        if library.activeViewer == nil {
            if let onRequestDismiss {
                ToolbarItem(placement: .navigation) {
                    Button("返回画廊", systemImage: "chevron.backward", action: onRequestDismiss)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("查看原片", systemImage: "arrow.up.left.and.arrow.down.right", action: openPhoto)
                    .help("打开照片查看器（回车）")
                    .accessibilityIdentifier("passage-viewer")
            }
            ToolbarItem(placement: .primaryAction) {
                Button("视角复位", systemImage: "viewfinder") { player.reset() }
                    .disabled(!ready)
                    .help("视角复位（R）")
                    .accessibilityIdentifier("journey-space-reset")
            }
            ToolbarItem(placement: .primaryAction) {
                if let exportTask {
                    Button { exportTask.cancel() } label: {
                        ZStack {
                            ProgressView(value: exportProgress).progressViewStyle(.circular).controlSize(.small)
                            Image(systemName: "stop.fill").font(.system(size: 7))
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .help("取消导出")
                    .accessibilityLabel("取消导出")
                } else {
                    Button("导出入画短片", systemImage: "square.and.arrow.up", action: saveFilm)
                        .help("导出 8 秒入画短片（MP4）")
                        .disabled(!ready || player.refining)
                        .accessibilityIdentifier("passage-save")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("操作提示", systemImage: "info.circle") { showingHelp.toggle() }
                    .help("操作提示")
                    .popover(isPresented: $showingHelp) {
                        VStack(alignment: .leading, spacing: 13) {
                            Label("点照片，走近那个位置", systemImage: "cursorarrow.click")
                            Label("拖动环顾，滚动或捏合进退", systemImage: "hand.draw")
                            Label("空格对照原片，左右键换片", systemImage: "keyboard")
                            Label("Esc 退回点云，再按返回画廊", systemImage: "escape")
                            if player.flatDepth {
                                Text("未能获取深度，当前使用平面运镜。").foregroundStyle(.secondary)
                            }
                        }
                        .font(.body).padding(18)
                    }
            }
        }
    }

    private func arrow(_ delta: Int, at position: Int) -> some View {
        let enabled = photos.indices.contains(position + delta)
        return Button { step(delta) } label: {
            Image(systemName: delta < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: 16, weight: .medium))
                .frame(width: 42, height: 42)
                .modifier(JourneyGlassCapsule(interactive: true))
                .contentShape(Circle())
        }
        .buttonStyle(DarkroomPressStyle())
        .opacity(enabled ? 1 : 0)
        .disabled(!enabled)
        .accessibilityHidden(!enabled)
        .help(delta < 0 ? "上一张（←）" : "下一张（→）")
        .accessibilityLabel(delta < 0 ? "上一张" : "下一张")
        .accessibilityIdentifier(delta < 0 ? "space-side-prev" : "space-side-next")
    }

    private func dock(photo: JourneyPhoto, position: Int, compact: Bool) -> some View {
        let layout = compact ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 22))
        return layout {
            Button { showingStrip.toggle() } label: {
                HStack(spacing: 9) {
                    Text(photo.name)
                        .font(.system(size: compact ? 14 : 16, weight: .semibold))
                        .lineLimit(1).truncationMode(.middle)
                    if photos.count > 1 {
                        Text("\(position + 1) / \(photos.count)").font(.callout.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.70)).fixedSize()
                        Image(systemName: "chevron.up").font(.caption.weight(.semibold))
                    }
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(photos.count == 1)
            .help("浏览这趟旅程的照片")
            .accessibilityIdentifier("passage-strip")
            .popover(isPresented: $showingStrip, arrowEdge: .top) { filmstrip(selected: position) }
            if !compact { Spacer(minLength: 0) }
            HStack(spacing: 8) {
                Button { player.toggleOriginal() } label: {
                    Image(systemName: "photo")
                        .foregroundStyle(player.level < 0.01 ? Darkroom.amberSolid : .white)
                        .frame(width: 34, height: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("原片对照（空格）")
                .accessibilityLabel("原片对照")
                .accessibilityIdentifier("space-peek-pill")
                PassageRuler(player: player)
                    .frame(minWidth: 60, idealWidth: compact ? 136 : 184, maxWidth: compact ? 136 : 184)
                Button {
                    player.go(player.isInside ? PassagePose.cloud : 1, duration: 1.35)
                } label: {
                    Label(player.isInside ? "退回" : "入画", systemImage: player.isInside ? "arrow.uturn.backward" : "figure.walk")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Darkroom.amberInk)
                        .frame(width: 78, height: 35)
                        .background(Darkroom.amberSolid, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(DarkroomPressStyle())
                .help(player.isInside ? "退回点云（↓）" : "走入照片（↑）")
                .accessibilityIdentifier("passage-enter")
                if !reduceMotion {
                    Button { player.toggleFilm() } label: {
                        Image(systemName: player.playing ? "pause.fill" : "play.fill")
                            .frame(width: 32, height: 36).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(player.playing ? "暂停放映" : (player.previewing ? "继续放映" : "预览 8 秒短片"))
                    .accessibilityLabel(player.playing ? "暂停放映" : (player.previewing ? "继续放映" : "预览短片"))
                    .accessibilityIdentifier("passage-play")
                }
            }
            .font(.system(size: 15, weight: .medium))
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .modifier(JourneyGlassCapsule(luminousBorder: true))
            .disabled(!ready)
        }
        .frame(maxWidth: .infinity)
    }

    private func filmstrip(selected: Int) -> some View {
        ScrollViewReader { scroller in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(photos.enumerated(), id: \.element.id) { offset, context in
                        Button {
                            showingStrip = false
                            select(offset)
                        } label: {
                            JourneyImage(source: context.photo.imageSource(archiveFolder: library.archiveFolder),
                                         limit: 240, recipe: library.recipe(for: context.id))
                                .frame(width: 84, height: 72)
                                .clipShape(.rect(cornerRadius: 8))
                                .overlay {
                                    if offset == selected {
                                        RoundedRectangle(cornerRadius: 8).strokeBorder(Darkroom.amberSolid, lineWidth: 2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(context.photo.name)
                        .accessibilityAddTraits(offset == selected ? .isSelected : [])
                        .id(offset)
                    }
                }.padding(12)
            }
            .frame(width: min(490, CGFloat(photos.count) * 92 + 16), height: 96)
            .onAppear { scroller.scrollTo(selected, anchor: .center) }
        }
    }

    private func step(_ delta: Int) { select(index + delta) }

    private func select(_ target: Int) {
        guard photos.indices.contains(target) else { return }
        currentID = photos[target].id
        focused = true
    }

    private func openPhoto() { library.openViewer(PhotoSelection(sequence: photos, index: index)) }

    private func back() {
        if player.previewing { player.go(player.level) }
        else if !atCloud { player.go(PassagePose.cloud) }
        else if let onRequestDismiss { onRequestDismiss() }
        else { dismiss() }
    }

    private func saveFilm() {
        guard let artwork = player.artwork, !player.refining, exportTask == nil else { return }
        let anchor = player.anchor, orbit = player.orbit
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = photos[index].photo.name.replacingOccurrences(of: "/", with: "-") + " · 入画.mp4"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        exportProgress = 0
        exportTask = Task {
            defer { exportTask = nil }
            do {
                try await PassageMovie.save(artwork, anchor: anchor, orbit: orbit, to: url) {
                    exportProgress = $0
                }
                library.showToast("短片已保存")
            } catch is CancellationError {
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

private struct PassageRuler: View {
    let player: PassagePlayer

    var body: some View {
        let level = player.indicatedLevel
        Canvas { ctx, size in
            let width = size.width - 8
            let mid = size.height / 2
            for i in 0...40 {
                let x = 4 + width * CGFloat(i) / 40
                let h: CGFloat = i.isMultiple(of: 5) ? 13 : 6
                let fill = Float(i) / 40 <= level ? Darkroom.amberSolid : Color.white.opacity(0.36)
                ctx.fill(Path(roundedRect: CGRect(x: x - 0.65, y: mid - h / 2, width: 1.3, height: h),
                              cornerRadius: 0.65), with: .color(fill))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: 2.5 + CGFloat(PassagePose.cloud) * width, y: mid + 10, width: 3, height: 3)),
                     with: .color(.white.opacity(0.9)))
            ctx.fill(Path(roundedRect: CGRect(x: 2 + width * CGFloat(level), y: mid - 11, width: 4, height: 22),
                          cornerRadius: 2), with: .color(.white))
        }
        .frame(height: 36)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
            // Converted to normalized progress by the backing geometry below.
            let t = Float((value.location.x - 4) / max(1, rulerWidth - 8))
            player.go(abs(t - PassagePose.cloud) < 0.032 ? PassagePose.cloud : t, duration: 0)
        })
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { rulerWidth = $0 }
        .help("拖动控制深度（滚轮或捏合）")
        .accessibilityRepresentation {
            Slider(value: Binding(get: { Double(level) }, set: { player.go(Float($0), duration: 0) }),
                   in: 0...1, step: 0.01) { Text("入画深度") }
        }
        .accessibilityLabel("入画深度")
        .accessibilityValue("\(Int((level * 100).rounded()))%")
        .accessibilityIdentifier("passage-depth")
    }
    @State private var rulerWidth: CGFloat = 184
}
#endif
