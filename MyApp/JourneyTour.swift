import SwiftUI

enum JourneyTourPage: Int, CaseIterable, Identifiable {
    case journeys, space, reunion, albums
    var id: Self { self }

    var title: String {
        switch self {
        case .journeys: "几张照片，一趟旅程"
        case .space: "走进一张照片"
        case .reunion: "在同一个街角重逢"
        case .albums: "一路上的美食与人物"
        }
    }

    var caption: String {
        switch self {
        case .journeys: "连接图库，按时间和地点整理成册。\n横移光标翻看，点书签留住整趟旅途。"
        case .space: "把光标停在上方照片上 2.5 秒，看看光点散开。\n打开自己的旅途，也能这样入画。"
        case .reunion: "相隔 30 天以上，在附近拍的照片有机会重逢。\n拖动分界线，对照两次的风景。"
        case .albums: "从主页点开「美食」或「人物」。\n一张聚餐照，可以同时出现在两本专辑里。"
        }
    }
}

struct JourneyTour: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @AppStorage("journey.tour.albums.seen") private var seen = false
    @State private var page: JourneyTourPage
    @State private var overview: Bool
    @State private var forward = true
    @State private var entered = false
    let includesWelcome: Bool
    @AccessibilityFocusState private var heading: Bool
    let offerExamples: Bool
    let onFinish: () -> Void

    init(offerExamples: Bool, start: JourneyTourPage? = .journeys, onFinish: @escaping () -> Void) {
        self.offerExamples = offerExamples
        self.onFinish = onFinish
        self.includesWelcome = start == nil
        _overview = State(initialValue: start == nil)
        _page = State(initialValue: start ?? .journeys)
    }

    var body: some View {
        Group {
            if overview {
                JourneyLanding(state: .welcome, tour: go) {
                    JourneyCloseButton(label: "关闭欢迎页")
                } actions: {
                    HStack(spacing: 10) {
                        Button("开始导览", systemImage: "play.fill") { go(to: .journeys) }
                            .buttonStyle(JourneyWelcomeActionStyle(prominent: true))
                            .keyboardShortcut(.defaultAction)
                        Button("美食与人物", systemImage: "rectangle.stack") { go(to: .albums) }
                            .buttonStyle(JourneyWelcomeActionStyle(secondary: true, prominent: true))
                    }
                }
            } else {
                steps
            }
        }
        .background(Darkroom.theater)
        .foregroundStyle(.white)
        #if os(macOS)
        .frame(minWidth: 372, idealWidth: includesWelcome ? 850 : 550, maxWidth: includesWelcome ? 960 : 600,
               minHeight: 392, idealHeight: includesWelcome ? 604 : 485, maxHeight: includesWelcome ? 720 : 546)
        .presentationSizing(.fitted)
        .onMoveCommand { direction in
            if direction == .left { move(-1) }
            if direction == .right { move(1) }
        }
        #endif
        .accessibilityIdentifier("journey-tour")
    }

    private var steps: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                JourneyTourIllustration(page: page, entered: $entered)
                    .id(page)
                    .transition(reduceMotion ? .identity : .asymmetric(
                        insertion: .offset(x: forward ? 48 : -48).combined(with: .opacity),
                        removal: .offset(x: forward ? -48 : 48).combined(with: .opacity)))
                JourneyCloseButton(label: "关闭功能介绍").padding(15)
            }
            .frame(minHeight: 142, idealHeight: 276, maxHeight: .infinity)
            .clipped()

            VStack(spacing: 10) {
                Text(page.title)
                    .font(.system(size: 25, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($heading)
                Text(page == .space && reduceMotion ? "在旅程里点「入画」查看空间照片。\n已按系统设置减少动态效果。" : (page == .space && entered ? "拖动山脊变换视角，点一下想走近的地方。\n打开自己的旅途，悬停在任意照片上也能入画。" : page.caption))
                    .font(Darkroom.font(Darkroom.Typo.body))
                    .foregroundStyle(Darkroom.inkSecondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 385)
            }
            .multilineTextAlignment(.center)
            .id(page)
            .transition(reduceMotion ? .identity : .opacity)
            .padding(.horizontal, 26)
            .padding(.vertical, 18)
            .frame(minHeight: 130)
            HStack {
                if page == .journeys && !includesWelcome {
                    Button("跳过") { dismiss() }
                        .buttonStyle(DarkroomPressStyle())
                        .frame(minWidth: 62, minHeight: 34)
                } else {
                    Button(page == .journeys ? "欢迎页" : "上一步") { move(-1) }
                        .buttonStyle(JourneyWelcomeActionStyle(secondary: true))
                }
                Spacer()
                Button(page == .albums ? (offerExamples ? "看示例" : "回到主页") : "下一步") {
                    if page == .albums { onFinish() } else { move(1) }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(JourneyWelcomeActionStyle())
                .accessibilityIdentifier("tour-next")
            }
            .controlSize(.large)
            .overlay { pages }
            .padding(.horizontal, 22)
            .padding(.bottom, 21)
        }
        .onAppear { seen = true }
    }

    private var pages: some View {
        HStack(spacing: 0) {
            ForEach(JourneyTourPage.allCases) { item in
                Button { go(to: item) } label: {
                    Capsule()
                        .fill(item == page ? AnyShapeStyle(Darkroom.sunrise) : AnyShapeStyle(Darkroom.inkSecondary.opacity(0.44)))
                        .frame(width: item == page ? 20 : 6, height: 6)
                        .frame(width: 27, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(DarkroomPressStyle())
                .help(item.title)
                .accessibilityLabel("第 \(item.rawValue + 1) 页，\(item.title)")
                .accessibilityAddTraits(item == page ? .isSelected : [])
            }
        }
    }

    private func move(_ delta: Int) {
        if overview {
            if delta > 0 { go(to: .journeys) }
            return
        }
        if includesWelcome && page == .journeys && delta < 0 {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) { overview = true }
            return
        }
        guard let target = JourneyTourPage(rawValue: page.rawValue + delta) else { return }
        go(to: target)
    }

    private func go(to target: JourneyTourPage) {
        guard overview || target != page else { return }
        entered = false
        forward = overview || target.rawValue > page.rawValue
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) {
            page = target
            overview = false
        }
        heading = true
    }
}

struct JourneyTourIllustration: View {
    let page: JourneyTourPage
    @Binding var entered: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var divider = 0.49
    @State private var touched = false

    private func albumPrint(photo: String, width: CGFloat, sky: [Color]) -> some View {
        let shape = RoundedRectangle(cornerRadius: width * 0.13, style: .continuous)
        return JourneyColorPrint(photo: photo, sky: sky)
            .frame(width: width, height: width * 1.2)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.72), lineWidth: 1))
            .shadow(color: .black.opacity(0.42), radius: 12, y: 6)
    }

    private func example(_ id: String) -> some View {
        JourneyImage(source: JourneyPhoto.exampleURL(id).map(JourneyImageSource.file), limit: 980)
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let show = expanded || reduceMotion
            ZStack {
                switch page {
                case .journeys:
                    JourneyContours()
                    JourneyPostcards(hover: .constant(nil), select: nil).padding(.top, 22)
                case .space:
                    example("27586826")
                    #if os(macOS)
                    if !reduceMotion { JourneyTourSpace(entered: $entered) }
                    #endif
                case .reunion:
                    example("36900995")
                    example("32660559")
                        .mask(alignment: .leading) { Rectangle().frame(width: divider * width) }
                    Rectangle().fill(.white).frame(width: 2).offset(x: width * (divider - 0.5))
                    Image(systemName: "arrow.left.and.right")
                        .font(.body.bold()).foregroundStyle(.black)
                        .frame(width: 33, height: 33)
                        .background(.white, in: Circle())
                        .offset(x: width * (divider - 0.5))
                        .accessibilityElement()
                        .accessibilityLabel("两次旅程的分界线")
                        .accessibilityValue(Text(divider, format: .percent.precision(.fractionLength(0))))
                        .accessibilityAdjustableAction { direction in
                            touched = true
                            divider = min(0.95, max(0.05, divider + (direction == .increment ? 0.1 : -0.1)))
                        }
                case .albums:
                    HStack(spacing: 0) {
                        JourneyEmojiField(album: .food, dense: true)
                        JourneyEmojiField(album: .people, dense: true)
                    }
                    let card = min(height * 0.62, width * 0.32)
                    albumPrint(photo: "sunlit-cafe", width: card, sky: JourneyPostcard.road.sky)
                        .rotationEffect(.degrees(show ? -11 : 0))
                        .offset(x: show ? -card * 0.43 : 0)
                    albumPrint(photo: "17907844", width: card, sky: JourneyPostcard.evening.sky)
                        .rotationEffect(.degrees(show ? 9 : 0))
                        .offset(x: show ? card * 0.43 : 0)
                }
            }
            .frame(width: width, height: height)
            .overlay {
                if page == .reunion {
                    Color.clear.contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                            touched = true
                            divider = min(0.95, max(0.05, value.location.x / max(width, 1)))
                        })
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityHidden(page != .reunion && (page != .space || reduceMotion))
        .task {
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .milliseconds(135))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.62, bounce: 0.1)) { expanded = true }
            guard page == .reunion, !touched else { return }
            withAnimation(.easeInOut(duration: 0.75)) { divider = 0.69 }
            try? await Task.sleep(for: .milliseconds(840))
            guard !touched, !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.64)) { divider = 0.49 }
        }
    }
}

#if os(macOS)
/// Use the same camera, depth estimator and mouse input as the gallery.
/// The sample image stays underneath until the first frame can be presented.
private struct JourneyTourSpace: View {
    @Environment(\.scenePhase) private var phase
    @Binding var entered: Bool
    @State private var player = PassagePlayer()
    @State private var pixels: CGImage?
    @State private var anchor: SIMD2<Float>?
    private let photo = JourneyPhoto(id: "27586826", name: "塞切达的山脊", width: 1440, height: 959)

    var body: some View {
        GeometryReader { proxy in
            if entered {
                PassageCanvas(player: player, active: phase == .active)
                    .opacity(player.artwork == nil ? 0 : 1)
                    .accessibilityLabel("入画示例，塞切达的山脊")
                    .accessibilityAction(named: "走近") { player.go(1) }
                    .accessibilityAction(named: "回到原位") { player.reset() }
                    .task {
                        await player.load(photo: photo, source: photo.imageSource(archiveFolder: nil),
                                          recipe: .default, entryAnchor: anchor)
                    }
                    .onDisappear { player.setVisible(false) }
                    .overlay(alignment: .bottomTrailing) {
                        Button("再试一次", systemImage: "arrow.counterclockwise") {
                            player.setVisible(false)
                            player = PassagePlayer()
                            entered = false
                        }
                        .buttonStyle(EditionButton(small: true)).modifier(EditionGlass(interactive: true)).padding(12)
                    }
            } else {
                Button { start(SIMD2(repeating: 0.5)) } label: {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("点按或悬停入画")
                .overlay {
                    if let pixels {
                        let target = GalleryHoverTarget(tileID: photo.id, photoID: photo.id,
                                                        rect: CGRect(origin: .zero, size: proxy.size),
                                                        radius: 0, image: pixels)
                        GalleryPointerOverlay(hasDayBar: false, revision: 0, day: nil,
                                              resolve: { _ in target }, hold: { _ in },
                                              enter: { _, point in start(point) })
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .task {
            guard let source = photo.imageSource(archiveFolder: nil) else { return }
            pixels = await PhotoProcessor.shared.render(source: source, recipe: .default, limit: 640,
                                                        allowHDR: false, allowNetwork: false)
        }
    }

    private func start(_ point: SIMD2<Float>) {
        anchor = point
        entered = true
    }
}
#endif
