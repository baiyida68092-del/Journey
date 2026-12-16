import SwiftUI

nonisolated enum JourneyImageSource: Hashable, Sendable {
    case file(URL)
    case photos(id: String, version: Double?)

    var cacheKey: String {
        switch self {
        case .file(let url): "file:" + url.path
        case .photos(let id, let version): "photos:\(id)#\(version ?? 0)"
        }
    }
}

struct JourneyImage: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let source: JourneyImageSource?
    var limit = 640
    var contentMode: ContentMode = .fill
    var recipe: PhotoRecipe = .default
    var allowHDR = false
    var dynamicRange: Image.DynamicRange = .standard
    var fadeOnLoad = false
    var alignment: Alignment = .center
    var galleryID: String? = nil

    @State private var loaded: CGImage?
    @State private var loadedKey: String?
    @State private var failed = false

    private var requestKey: String {
        "\(source?.cacheKey ?? "nil")|\(limit)|\(recipe.cacheKey)|\(allowHDR)"
    }

    var body: some View {
        GeometryReader { geometry in
            if let loaded, loadedKey == requestKey {
                Image(decorative: loaded, scale: 1)
                    .resizable()
                    .allowedDynamicRange(allowHDR ? dynamicRange : .standard)
                    .aspectRatio(contentMode: contentMode)
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: alignment)
                    .clipped()
                    .transition(.opacity)
                    #if os(macOS)
                    .background {
                        if let galleryID {
                            Color.clear.anchorPreference(key: GalleryGridFrames.self, value: .bounds) {
                                [.init(id: galleryID, bounds: $0, image: loaded)]
                            }
                        }
                    }
                    #endif
            } else {
                Rectangle()
                    .fill(colorScheme == .light ? Radix.SandLight.s3 : Darkroom.elevated)
                    .overlay {
                        if source == nil || (failed && loadedKey == requestKey) {
                            Image(systemName: "photo")
                                .foregroundStyle(colorScheme == .light ? Radix.SandLight.s11 : Darkroom.inkFaint)
                        } else {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
            }
        }
        .accessibilityHidden(true)
        .task(id: requestKey) {
            if loaded != nil, loadedKey == requestKey { return }
            guard let source else {
                loaded = nil
                loadedKey = requestKey
                failed = true
                return
            }
            let image = await PhotoProcessor.shared.render(
                source: source,
                recipe: recipe,
                limit: limit,
                allowHDR: allowHDR
            )
            guard !Task.isCancelled else { return }
            withAnimation(fadeOnLoad && loadedKey != requestKey && !reduceMotion ? .easeOut(duration: 0.22) : nil) {
                loaded = image
                loadedKey = requestKey
                failed = image == nil
            }
        }
    }
}
