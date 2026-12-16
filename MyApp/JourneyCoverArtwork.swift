import SwiftUI

/// Load a single graded image and its palette for each card.
struct JourneyCoverArtwork: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var photo: JourneyCardImage?
    @State private var loadedKey: String?

    let source: JourneyImageSource?
    let recipe: PhotoRecipe
    let aspect: Double
    let allowHDR: Bool
    let limit: Int

    private var key: String { "\(source?.cacheKey ?? "")#\(recipe.cacheKey)#\(allowHDR)#\(limit)" }

    var body: some View {
        GeometryReader { geometry in
            let coverHeight = geometry.size.width / aspect
            if let photo, loadedKey == key, coverHeight > 0, geometry.size.height > 0 {
                JourneyCoverSurface(photo: photo, size: geometry.size, coverHeight: coverHeight, allowHDR: allowHDR)
                    .transition(.opacity)
            } else {
                Darkroom.surface
                    .overlay(alignment: .top) {
                        ZStack {
                            if source == nil || loadedKey == key {
                                Image(systemName: "photo")
                                    .foregroundStyle(Darkroom.inkFaint)
                            } else {
                                ProgressView().controlSize(.small)
                            }
                        }
                        .frame(height: coverHeight)
                    }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .task(id: key) {
            let requestKey = key
            guard let source else { return }
            let next = await PhotoProcessor.shared.cardImage(source: source, recipe: recipe, allowHDR: allowHDR, limit: limit)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                photo = next
                loadedKey = requestKey
            }
        }
    }
}

/// The tint reaches full opacity just before the last image pixel. The fade
/// stays aligned with the photo when the title wraps or there's a note.
struct JourneyCoverSurface: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let photo: JourneyCardImage
    let size: CGSize
    let coverHeight: CGFloat
    let allowHDR: Bool

    var body: some View {
        let tint = color(photo.palette.primary)
        let accent = color(photo.palette.accent)
        let shade = color(photo.palette.primary * 0.44 + SIMD3(repeating: 0.018))
        let edge = min(coverHeight, size.height)
        let fade = min(94, edge * (reduceTransparency ? 0.18 : 0.32))
        let start = (edge - fade) / size.height
        let end = max(start, (edge - 1) / size.height)

        ZStack(alignment: .top) {
            shade
            Image(decorative: photo.image, scale: 1)
                .resizable()
                .allowedDynamicRange(allowHDR ? .constrainedHigh : .standard)
                .aspectRatio(contentMode: .fill)
                .frame(width: size.width, height: edge)
                .clipped()

            LinearGradient(stops: [
                .init(color: tint.opacity(0), location: start),
                .init(color: tint.opacity(0.13), location: start + (end - start) * 0.36),
                .init(color: tint.opacity(0.62), location: start + (end - start) * 0.72),
                .init(color: tint, location: end),
                .init(color: shade, location: 1)
            ], startPoint: .top, endPoint: .bottom)

            if !reduceTransparency {
                RadialGradient(colors: [accent.opacity(0.58), accent.opacity(0.18), accent.opacity(0)],
                               center: UnitPoint(x: 0.94, y: 1.08), startRadius: 0,
                               endRadius: min(size.width * 0.86, size.height - edge + fade * 1.35))
            }
        }
    }

    private func color(_ rgb: SIMD3<Double>) -> Color {
        Color(.sRGB, red: rgb.x, green: rgb.y, blue: rgb.z)
    }
}
