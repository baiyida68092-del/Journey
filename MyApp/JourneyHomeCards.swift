import SwiftUI

struct JourneyHomeLayout {
    enum Arrangement { case beside, row, grid }

    let arrangement: Arrangement
    let compactCover: Bool
    let width: CGFloat
    let gap: CGFloat
    let height: CGFloat
    let coverHeight: CGFloat
    let albumHeight: CGFloat
    var albumWidth: CGFloat {
        arrangement == .grid ? max(0, (width - gap) / 2) : (width - 2 * gap) / 3
    }

    init(available: CGFloat) {
        let span = max(0, available)
        compactCover = span < 650
        gap = compactCover ? 10 : 14
        if span >= 944 {
            arrangement = .beside
            width = min(692, (span - gap) * 0.51)
            height = max(224, (width - 2 * gap) / (3 * 0.72))
            albumHeight = height
            coverHeight = height
        } else if span >= 560 {
            arrangement = .row
            width = span
            height = min(314, span * 0.39)
            albumHeight = height
            coverHeight = compactCover ? 288 : 276
        } else {
            arrangement = .grid
            width = span
            albumHeight = min(286, max(182, span * 0.60))
            height = albumHeight + gap + min(116, max(88, span * 0.24))
            coverHeight = 288
        }
    }
}

/// The catalogue already deduplicates photos. Only walk as far as the next usable
/// frame, without making a second copy of a large library on each visit to Home.
nonisolated enum JourneySurprise {
    static func pick(in catalog: PhotoCatalog, reviews: [String: PhotoReview],
                     previousID: String?) -> PhotoContext? {
        let entries = catalog.entries
        guard let start = entries.indices.randomElement() else { return nil }
        var last: PhotoContext?
        for step in entries.indices {
            let entry = entries[(start + step) % entries.count]
            guard entry.context.journeyID != nil, reviews[entry.id]?.decision != .skipped else { continue }
            if entry.id != previousID { return entry.context }
            last = entry.context
        }
        return last
    }
}

struct JourneyHomeCards: View {
    @Environment(JourneyLibrary.self) private var library
    @State private var previousID: String?

    let layout: JourneyHomeLayout
    let memory: MemoryItem?
    let onAlbum: (JourneyAlbum) -> Void
    let onMap: () -> Void
    let onMemory: (MemoryItem) -> Void
    let onAnniversary: () -> Void
    let onSettings: () -> Void

    var body: some View {
        let stacked = layout.arrangement == .grid
        let column = AnyLayout(VStackLayout(spacing: layout.gap))
        let row = AnyLayout(HStackLayout(spacing: layout.gap))
        let matrix = stacked ? column : row
        let tools = stacked ? row : column
        matrix {
            JourneyAlbumCards(gap: layout.gap, onOpen: onAlbum)
                .frame(width: 2 * layout.albumWidth + layout.gap, height: layout.albumHeight)
            tools { discoveries }
        }
        .frame(width: layout.width, height: layout.height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("探索照片")
    }

    @ViewBuilder private var discoveries: some View {
        let count = library.overviewCoordinates.count
        let mapHint = count > 0 ? "\(count) 处拍摄地点" : "还没有带位置的旅程"
        let recallHint = memory?.title ?? (library.catalog.entries.count == 1 ? "重看这张照片" : "随机打开一张旅程照片")
        JourneyHomeCard(kind: .map, action: onMap)
            .help(mapHint)
            .accessibilityLabel("照片地图")
            .accessibilityValue(mapHint)
            .accessibilityIdentifier("home-atlas-card")
        JourneyHomeCard(kind: .recall) {
            if let memory { onMemory(memory) } else { surprise() }
        }
        .help(recallHint)
        .accessibilityLabel("时光回顾")
        .accessibilityValue(recallHint)
        .accessibilityIdentifier("home-recall-card")
        .contextMenu {
            Button("随机一张", systemImage: "shuffle", action: surprise)
            if library.journeyYears.contains(where: { !$0.isEmpty }) {
                Button("往年今日", systemImage: "clock.arrow.circlepath", action: onAnniversary)
            }
            Button("回忆提醒设置", systemImage: "bell", action: onSettings)
        }
    }

    private func surprise() {
        guard let pick = JourneySurprise.pick(in: library.catalog, reviews: library.photoReviews,
                                              previousID: previousID),
              let id = pick.journeyID, let trip = library.journey(for: id) else {
            library.showToast("没有可回顾的照片，已跳过标为「略过」的照片")
            return
        }
        let frames = library.photoContexts(for: trip).filter { library.photoReviews[$0.id]?.decision != .skipped }
        guard let index = frames.firstIndex(where: { $0.id == pick.id }) else { return }
        previousID = pick.id
        library.openViewer(PhotoSelection(sequence: frames, index: index))
    }
}

private struct JourneyHomeCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false
    @FocusState private var focused: Bool

    let kind: JourneyGlassIcon.Kind
    let action: () -> Void

    private var active: Bool { hovered || focused }
    private var lifts: Bool { active && !reduceMotion }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Button(action: action) {
            GeometryReader { geometry in
                let size = geometry.size
                let side = min(size.width * 0.65, size.height * 1.24)
                let inset = max(10, min(21, size.width * 0.084))
                ZStack(alignment: .topLeading) {
                    backdrop(side)
                    JourneyGlassIcon(kind: kind, lift: lifts ? 1 : 0)
                        .rotationEffect(.degrees(kind.tilt + (lifts ? -4 : 0)))
                        .shadow(color: .black.opacity(0.22), radius: 6, y: 5)
                        .frame(width: side, height: side)
                        .position(x: size.width - side * 0.415, y: size.height * 0.53)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(kind.rawValue)
                            .font(Darkroom.font(min(21, max(14, size.width * 0.085)), .semibold))
                            .foregroundStyle(.white.opacity(0.94))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: inset * 0.67, weight: .medium))
                            .foregroundStyle(.white.opacity(active ? 1 : 0.74))
                            .frame(width: inset * 1.45, height: inset * 1.45)
                            .background(.white.opacity(active ? 0.11 : 0.025), in: Circle())
                            .overlay(Circle().strokeBorder(.white.opacity(active ? 0.65 : 0.30), lineWidth: 0.8))
                            .offset(x: lifts ? 2 : 0, y: lifts ? -2 : 0)
                            .accessibilityHidden(true)
                    }
                    .padding(inset)
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.38), .white.opacity(0.07), .white.opacity(0.22)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: Darkroom.hairlineWidth
                )
                if active || contrast == .increased {
                    shape.strokeBorder(.white.opacity(focused ? 0.95 : 0.42), lineWidth: focused ? 2 : 1)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(DarkroomPressStyle(scale: 0.977))
        .focused($focused)
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .spring(duration: 0.38, bounce: 0.12), value: active)
    }

    private func backdrop(_ side: CGFloat) -> some View {
        ZStack {
            Darkroom.void
            if reduceTransparency {
                active ? Darkroom.controlHover : Darkroom.surface
            } else {
                LinearGradient(colors: [kind.tint.opacity(0.06), kind.tint.opacity(active ? 0.29 : 0.21)],
                               startPoint: .leading, endPoint: .trailing)
                RadialGradient(colors: [kind.tint.opacity(active ? 0.30 : 0.21), .clear],
                               center: .init(x: 0.82, y: 1.04), startRadius: 0, endRadius: side)
            }
        }
    }
}

struct JourneyAlbumCards: View {
    let gap: CGFloat
    let onOpen: (JourneyAlbum) -> Void

    var body: some View {
        HStack(spacing: gap) {
            ForEach(JourneyAlbum.allCases) { album in
                JourneyAlbumCard(album: album) { onOpen(album) }
            }
        }
    }
}

private struct JourneyAlbumCard: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false
    @FocusState private var focused: Bool

    let album: JourneyAlbum
    let action: () -> Void

    private var active: Bool { hovered || focused }
    private var tone: Color {
        album == .food ? Color(red: 0.44, green: 0.18, blue: 0.105)
                       : Color(red: 0.055, green: 0.27, blue: 0.29)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Button(action: action) {
            GeometryReader { proxy in
                let size = proxy.size
                let inset = min(18, max(10, size.width * 0.07))
                ZStack(alignment: .bottomLeading) {
                    tone
                    JourneyAlbumCover(album: album)
                        .id([library.albumRevision, library.filterRevision])
                        .frame(height: size.height * 0.88)
                        .frame(maxHeight: .infinity, alignment: .top)
                    LinearGradient(stops: [
                        .init(color: tone.opacity(0), location: 0.32),
                        .init(color: tone.opacity(0.18), location: 0.49),
                        .init(color: tone.opacity(0.90), location: 0.73),
                        .init(color: tone, location: 0.86),
                        .init(color: tone, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: inset * 0.82) {
                        Text(album.rawValue)
                            .font(Darkroom.font(min(25, max(19, size.width * 0.108)), .bold))
                            .shadow(color: .black.opacity(0.26), radius: 4, y: 1)
                        HStack {
                            Text("打开专辑")
                                .font(Darkroom.font(min(15, max(12, size.width * 0.067)), .medium))
                            Spacer(minLength: 2)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .padding(.horizontal, inset * 0.85)
                        .frame(height: max(32, inset * 2.45))
                        .background(.black.opacity(active || contrast == .increased ? 0.35 : 0.23),
                                    in: RoundedRectangle(cornerRadius: Darkroom.Radius.small, style: .continuous))
                    }
                    .lineLimit(1)
                    .foregroundStyle(.white)
                    .padding(inset)
                }
                .frame(width: size.width, height: size.height)
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(.white.opacity(focused ? 0.95 : (active || contrast == .increased ? 0.54 : 0.20)),
                                   lineWidth: focused ? 2 : Darkroom.hairlineWidth)
            }
            .contentShape(shape)
            .shadow(color: tone.opacity(active ? 0.52 : 0.20), radius: active ? 11 : 6, y: 5)
            .offset(y: active && !reduceMotion ? -4 : 0)
        }
        .buttonStyle(DarkroomPressStyle(scale: 0.977))
        .focused($focused)
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .journalSnap, value: active)
        .accessibilityLabel("\(album.rawValue)专辑")
        .accessibilityIdentifier(album == .food ? "home-food-card" : "home-people-card")
    }
}

/// Use a cached match if it is local. Opening Home never runs Vision or requests iCloud media.
private struct JourneyAlbumCover: View {
    @Environment(JourneyLibrary.self) private var library
    @State private var cover: CGImage?
    let album: JourneyAlbum

    var body: some View {
        GeometryReader { proxy in
            if let cover {
                Image(decorative: cover, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
            } else {
                let photo = album == .food ? "sunlit-cafe" : "17907844"
                JourneyImage(source: JourneyPhoto.exampleURL(photo).map(JourneyImageSource.file),
                             limit: 640, alignment: album == .food ? .center : .bottom)
            }
        }
        .accessibilityHidden(true)
        .task {
            guard !library.showingExamples else { return }
            let photos = await JourneyAlbumIndex.preview(
                album, catalog: library.catalog, assets: library.albumAssets,
                choices: library.albumChoices, reviews: library.photoReviews
            )
            for photo in photos {
                guard !Task.isCancelled else { return }
                guard let source = photo.imageSource(archiveFolder: library.archiveFolder),
                      let image = await PhotoProcessor.shared.render(
                        source: source, recipe: library.recipe(for: photo.id), limit: 640,
                        allowHDR: false, allowNetwork: false
                      ) else { continue }
                guard !Task.isCancelled else { return }
                cover = image
                return
            }
            cover = nil
        }
    }
}
