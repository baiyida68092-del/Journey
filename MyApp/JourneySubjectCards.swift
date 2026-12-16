#if os(macOS)
import SwiftUI

/// Small still lifes on the same paper stock. Each object has its own hover response.
struct JourneySubjectCards: View {
    @Environment(JourneyLibrary.self) private var library
    let layout: EditionLayout
    let map: () -> Void
    let album: (JourneyAlbum) -> Void
    private var height: CGFloat { min(116, layout.topicSide * 0.81) }

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: layout.gap), count: layout.topicColumns)
        LazyVGrid(columns: columns, spacing: layout.gap) {
            SubjectCard(title: "照片地图", height: height, action: map) { active in
                FoldedAtlas(lifted: active)
            }
            .accessibilityIdentifier("home-atlas-card")
            .help(library.overviewCoordinates.isEmpty ? "照片地图" : "查看 \(library.overviewCoordinates.count) 处拍摄地点")
            ForEach(JourneyAlbum.allCases) { kind in
                SubjectCard(title: kind.rawValue, height: height, action: { album(kind) }) { active in
                    AlbumObject(album: kind, lifted: active)
                        .id([library.albumRevision, library.filterRevision, library.editRevision])
                }
                .accessibilityIdentifier(kind == .food ? "home-album-food" : "home-album-people")
            }
        }
    }
}

private struct SubjectCard<Artwork: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hover = false
    @FocusState private var focus: Bool
    let title: String
    let height: CGFloat
    let action: () -> Void
    @ViewBuilder let artwork: (Bool) -> Artwork

    var body: some View {
        let active = hover || focus
        let radius = EditionMetrics.corner
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Button(action: action) {
            GeometryReader { geo in
                let scale = min(geo.size.width / 180, height / 172)
                ZStack(alignment: .topLeading) {
                    shape.fill(EditionInk.mount)
                    artwork(active && !reduced)
                        .frame(width: 180, height: 180)
                        .scaleEffect(scale)
                        .frame(width: geo.size.width, height: height)
                        .accessibilityHidden(true)
                    HStack {
                        Text(title).font(.system(size: 15, weight: .semibold))
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(EditionInk.text)
                            .opacity(active ? 1 : 0)
                            .offset(x: active && !reduced ? 2 : 0, y: active && !reduced ? -2 : 0)
                    }
                    .padding(.horizontal, max(9, 18 * scale))
                    .padding(.top, max(10, 14 * scale))
                }
                .foregroundStyle(EditionInk.text)
                .clipShape(shape)
                .contentShape(shape)
            }
            .frame(height: height)
            .animation(reduced ? nil : .spring(duration: 0.42, bounce: 0.16), value: active)
        }
        .buttonStyle(.plain)
        .focused($focus)
        .onHover { hover = $0 }
        .accessibilityLabel(title)
    }
}

/// A drawn map icon. Only the atlas opened by the button displays real locations.
private struct FoldedAtlas: View {
    let lifted: Bool
    private let outline = [(0,16), (46,0), (94,17), (140,1), (140,110), (94,127), (46,110), (0,126)]
    var body: some View {
        ZStack {
            Canvas { ctx, _ in
                func polygon(_ points: [(Int,Int)]) -> Path {
                    var path = Path()
                    path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                    path.closeSubpath()
                    return path
                }
                let paper = polygon(outline)
                ctx.fill(paper, with: .color(.white))
                ctx.clip(to: paper)
                ctx.fill(paper, with: .color(Color(red: 0.88, green: 0.87, blue: 0.78)))
                ctx.fill(polygon([(0,4),(38,5),(32,40),(8,52),(0,43)]), with: .color(Color(red: 0.53,green: 0.70,blue: 0.44)))
                ctx.fill(polygon([(95,120),(125,68),(140,75),(140,115)]), with: .color(Color(red: 0.62,green: 0.73,blue: 0.46)))
                var roads = Path()
                for i in stride(from: -86, through: 163, by: 12) {
                    roads.move(to: CGPoint(x: i, y: 0))
                    roads.addLine(to: CGPoint(x: i + 56, y: 130))
                    roads.move(to: CGPoint(x: 0, y: i))
                    roads.addLine(to: CGPoint(x: 140, y: i - 53))
                }
                ctx.stroke(roads, with: .color(.white.opacity(0.86)), lineWidth: 2.2)
                var water = Path()
                water.move(to: CGPoint(x: -5, y: 82))
                water.addCurve(to: CGPoint(x: 148, y: 30), control1: CGPoint(x: 92, y: 124), control2: CGPoint(x: 51, y: 28))
                ctx.stroke(water, with: .color(Color(red: 0.39,green: 0.69,blue: 0.84)), lineWidth: 20)
                var route = Path()
                route.addLines([CGPoint(x:-3,y:70), CGPoint(x:56,y:39), CGPoint(x:82,y:72),CGPoint(x:148,y:56)])
                ctx.stroke(route, with: .color(.white), lineWidth: 7)
                ctx.stroke(route, with: .color(Color(red: 0.97,green: 0.70,blue: 0.24)), lineWidth: 4)
                for x: CGFloat in [0,46,94] {
                    let fade = Gradient(colors: [.black.opacity(x == 46 ? 0.22 : 0.09), .white.opacity(0.25)])
                    ctx.fill(Path(CGRect(x: x, y: 0, width: x == 46 ? 48 : 46, height: 128)),
                             with: .linearGradient(fade, startPoint: CGPoint(x: x,y: 0), endPoint: CGPoint(x: x+46,y: 0)))
                }
                ctx.stroke(paper, with: .color(.white.opacity(0.9)), lineWidth: 5)
            }
            .frame(width: 140, height: 127)
            .rotationEffect(.degrees(lifted ? -4 : -10))
            .shadow(color: .black.opacity(0.17), radius: 6, x: 1, y: 6)
            Ellipse().fill(.black.opacity(0.19)).frame(width: 20, height: 6).blur(radius: 1.5)
                .offset(x: 15, y: -5)
            Image(systemName: "mappin.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Color(red: 0.94,green: 0.22,blue: 0.10))
                .font(.system(size: 40, weight: .medium))
                .background(.white, in: Circle().inset(by: 2))
                .shadow(color: .black.opacity(0.20), radius: 3, y: 3)
                .offset(x: 15, y: lifted ? -40 : -28)
        }
        .offset(y: lifted ? 26 : 36)
    }
}

private struct AlbumObject: View {
    @Environment(JourneyLibrary.self) private var library
    @State private var images = [CGImage]()
    let album: JourneyAlbum
    let lifted: Bool

    var body: some View {
        ZStack {
            if album == .food {
                Circle()
                    .fill(LinearGradient(colors: [.white, Color(white: 0.82)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay { Circle().strokeBorder(.white.opacity(0.84), lineWidth: 2.5) }
                    .shadow(color: .black.opacity(0.16), radius: 8, x: 3, y: 8)
                    .frame(width: 148, height: 148)
                Circle().strokeBorder(Color(red: 0.18, green: 0.33, blue: 0.46).opacity(0.75),
                                      style: StrokeStyle(lineWidth: 1.8, dash: [1, 3.4]))
                    .frame(width: 136, height: 136)
                image(0, width: 124, height: 124)
                    .clipShape(Circle())
                    .overlay { Circle().strokeBorder(.black.opacity(0.1), lineWidth: 2) }
                    .rotationEffect(.degrees(lifted ? 9 : -4))
            } else {
                portrait(1, angle: lifted ? -18 : -12, x: lifted ? -30 : -25, y: 1)
                portrait(0, angle: lifted ? 13 : 8, x: lifted ? 28 : 22, y: 7)
            }
        }
        .offset(y: lifted ? 31 : 42)
        .task {
            let candidates: [JourneyPhoto]
            if library.showingExamples {
                let ids = album == .food ? ["sunlit-cafe"] : ["17907844", "16842473"]
                candidates = ids.map { JourneyPhoto(id: $0, name: "") }
            } else {
                candidates = await JourneyAlbumIndex.preview(album, catalog: library.catalog, assets: library.albumAssets,
                                                            choices: library.albumChoices, reviews: library.photoReviews)
            }
            var results = [CGImage]()
            for photo in candidates {
                guard !Task.isCancelled else { return }
                guard library.photoReviews[photo.id]?.decision != .skipped,
                      library.albumChoices[photo.id]?.applying(to: album.bit) != 0,
                      let source = photo.imageSource(archiveFolder: library.archiveFolder),
                      let cg = await PhotoProcessor.shared.render(source: source, recipe: library.recipe(for: photo.id),
                                                                 limit: 400, allowHDR: false, allowNetwork: false) else { continue }
                results.append(cg)
                if results.count == (album == .food ? 1 : 2) { break }
            }
            guard !Task.isCancelled else { return }
            images = results
        }
    }

    private func portrait(_ index: Int, angle: Double, x: CGFloat, y: CGFloat) -> some View {
        image(index, width: 82, height: 107)
            .saturation(index == 1 ? 0.38 : 1)
            .padding(5)
            .padding(.bottom, 11)
            .background(.white, in: .rect(cornerRadius: 3))
            .shadow(color: .black.opacity(0.18), radius: 5, x: 1, y: 5)
            .rotationEffect(.degrees(angle)).offset(x: x, y: y)
    }

    private func image(_ index: Int, width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            if images.indices.contains(index) {
                Image(decorative: images[index], scale: 1).resizable().scaledToFill()
            } else if album == .food {
                Color(red: 0.90, green: 0.80, blue: 0.61)
                Image(systemName: "fork.knife").foregroundStyle(.black).font(.system(size: 44, weight: .light))
            } else {
                Color(red: index == 0 ? 0.76 : 0.58, green: 0.76, blue: index == 0 ? 0.66 : 0.85)
                Image(systemName: "person.fill").font(.system(size: 83)).foregroundStyle(.white.opacity(0.8)).offset(y: 22)
            }
        }
        .frame(width: width, height: height).clipped()
    }
}

#endif
