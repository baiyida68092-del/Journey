import ImageIO
import SwiftUI

/// Real-time Metal GPU Depth-Parallax Spatial Cover ("空间回看") with native macOS toolbar.
struct SpatialCoverView: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var stageFocused: Bool

    let photo: JourneyPhoto

    @State private var photoCG: CGImage?
    @State private var depthImage: Image?
    @State private var parallax = CGSize.zero

    private var normalizedHorizon: Double {
        (parallax.width + 1.0) * 0.5
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                spatialStage
                    .aspectRatio(1.5, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Darkroom.Radius.large, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Darkroom.Radius.large, style: .continuous)
                            .strokeBorder(Darkroom.hairlineStrong, lineWidth: Darkroom.hairlineWidth)
                    )

                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(photo.name)
                            .font(Darkroom.font(Darkroom.Typo.title))
                        Text(reduceMotion ? "系统已开启「减少动态效果」，展示静态画面" : "左右轻拖或按住方向键切换视角，松手回正")
                            .font(Darkroom.font(Darkroom.Typo.caption))
                            .foregroundStyle(Darkroom.inkSecondary)
                    }

                    Spacer()

                    if !reduceMotion {
                        horizonGauge
                    }
                }
            }
            .padding(22)
            .background(Darkroom.void)
            .navigationTitle("空间回看")
            #if os(macOS)
            .navigationSubtitle("前后景深视差")
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label("关闭", systemImage: "xmark")
                            .labelStyle(.iconOnly)
                    }
                    .keyboardShortcut(.cancelAction)
                }

                if !reduceMotion {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            resetToCenter()
                        } label: {
                            Label("视角归中", systemImage: "arrow.counterclockwise")
                                .labelStyle(.iconOnly)
                        }
                        .disabled(abs(parallax.width) < 0.01 && abs(parallax.height) < 0.01)
                        .help("视角归中")
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await loadAssets()
        }
        #if os(macOS)
        .frame(minWidth: 720, idealWidth: 900, minHeight: 560, idealHeight: 680)
        .focusable()
        .focusEffectDisabled()
        .focused($stageFocused)
        .defaultFocus($stageFocused, true)
        .onKeyPress(phases: [.down, .repeat]) { press in
            guard !reduceMotion else { return .ignored }
            if press.key == .leftArrow {
                withAnimation(.spring(duration: 0.28, bounce: 0.12)) {
                    parallax = CGSize(width: -0.92, height: 0)
                }
                return .handled
            } else if press.key == .rightArrow {
                withAnimation(.spring(duration: 0.28, bounce: 0.12)) {
                    parallax = CGSize(width: 0.92, height: 0)
                }
                return .handled
            }
            return .ignored
        }
        .onKeyPress(phases: .up) { press in
            if press.key == .leftArrow || press.key == .rightArrow {
                resetToCenter()
                return .handled
            }
            return .ignored
        }
        #endif
    }

    private var spatialStage: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let shiftX = Float(parallax.width * 0.020)
            let shiftY = Float(parallax.height * 0.011)

            ZStack {
                Darkroom.elevated

                if let photoCG {
                    let baseImage = Image(decorative: photoCG, scale: 1)
                        .resizable()
                        .allowedDynamicRange(library.hdrEnabled ? .high : .standard)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: size.width, height: size.height)
                        .clipped()

                    if let depthImage, !reduceMotion {
                        baseImage
                            .layerEffect(
                                ShaderLibrary.spatialParallax(
                                    .float2(Float(size.width), Float(size.height)),
                                    .float2(shiftX, shiftY),
                                    .image(depthImage)
                                ),
                                maxSampleOffset: CGSize(width: 48, height: 32)
                            )
                    } else {
                        baseImage
                    }
                } else {
                    ProgressView()
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard !reduceMotion else { return }
                        let travelX = max(120, size.width * 0.24)
                        let travelY = max(120, size.height * 0.30)
                        let nx = max(-1.0, min(1.0, value.translation.width / travelX))
                        let ny = max(-0.65, min(0.65, value.translation.height / travelY))
                        withAnimation(.interactiveSpring(response: 0.16, dampingFraction: 0.86)) {
                            parallax = CGSize(width: nx, height: ny)
                        }
                    }
                    .onEnded { _ in
                        resetToCenter()
                    }
            )
            .accessibilityLabel("\(photo.name)，空间视差画布")
        }
    }

    private var horizonGauge: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(String(format: "%+.1f°", parallax.width * 6.5))
                .font(.system(size: Darkroom.Typo.caption, weight: .medium, design: .monospaced))
                .foregroundStyle(abs(parallax.width) > 0.05 ? .primary : .secondary)

            GeometryReader { geo in
                let w = geo.size.width
                let thumbX = max(8, min(w - 8, w * normalizedHorizon))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Radix.whiteA(2))
                        .frame(height: 4)

                    Rectangle()
                        .fill(Radix.whiteA(5))
                        .frame(width: 1.5, height: 10)
                        .position(x: w / 2, y: geo.size.height / 2)

                    Circle()
                        .fill(Darkroom.ink)
                        .frame(width: 10, height: 10)
                        .position(x: thumbX, y: geo.size.height / 2)
                }
            }
            .frame(width: 144, height: 14)
        }
    }

    private func resetToCenter() {
        withAnimation(.spring(duration: 0.44, bounce: 0.18)) {
            parallax = .zero
        }
    }

    private func loadAssets() async {
        let recipe = library.recipe(for: photo.id)
        if let url = photo.imageURL(archiveFolder: library.archiveFolder) {
            photoCG = await PhotoProcessor.shared.render(
                url: url,
                recipe: recipe,
                limit: 1920,
                allowHDR: library.hdrEnabled && photo.isHDRCapable
            )
        }
        let depthURL = Bundle.main.url(forResource: "seceda-depth", withExtension: "png")
            ?? Bundle.main.url(forResource: "seceda-depth", withExtension: "png", subdirectory: "ExampleMedia")
        if let depthURL,
           let src = CGImageSourceCreateWithURL(depthURL as CFURL, nil),
           let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            depthImage = Image(decorative: cg, scale: 1)
        }
    }
}
