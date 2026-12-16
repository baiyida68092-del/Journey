import SwiftUI

struct FavoritesExhibitionView: View {
    enum DisplayMode: String {
        // Preserve the stored values used by existing installations.
        case wall = "精选墙"
        case grouped = "按旅程"
    }

    @Environment(JourneyLibrary.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("journey.v08.favMode") private var mode: DisplayMode = .wall

    let onHome: () -> Void
    let onOpenJourney: (String) -> Void

    private let gap: CGFloat = 12

    private var modeOptions: [DarkroomSegmentOption<DisplayMode>] {
        [
            DarkroomSegmentOption(value: .wall, title: "全部"),
            DarkroomSegmentOption(value: .grouped, title: "按旅程"),
        ]
    }

    private struct JourneyFavoriteGroup: Identifiable {
        let id: String
        let title: String
        let journeyID: String?
        let items: [PhotoContext]
    }

    private func groupedFavorites(_ photos: [PhotoContext]) -> [JourneyFavoriteGroup] {
        let photosByJourney = Dictionary(grouping: photos, by: \.journeyID)
        var groups = library.journeys.compactMap { journey -> JourneyFavoriteGroup? in
            guard let items = photosByJourney[journey.id] else { return nil }
            return JourneyFavoriteGroup(
                id: journey.id,
                title: library.title(for: journey),
                journeyID: journey.id,
                items: items
            )
        }
        if let pending = photosByJourney[nil] {
            let system = pending.filter { $0.photo.systemAssetID != nil }
            let local = pending.filter { $0.photo.systemAssetID == nil }
            if !system.isEmpty {
                groups.append(JourneyFavoriteGroup(id: "system", title: "系统照片", journeyID: nil, items: system))
            }
            if !local.isEmpty {
                groups.append(JourneyFavoriteGroup(id: "pending", title: "待归类", journeyID: nil, items: local))
            }
        }
        return groups
    }

    var body: some View {
        let photos = library.favoritePhotos

        GeometryReader { geometry in
            let isWide = geometry.size.width >= 780

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if photos.isEmpty {
                        #if os(macOS)
                        VStack(spacing: 15) {
                            Image(systemName: "heart").font(.system(size: 31, weight: .light))
                            Text("还没有收藏").font(.system(size: 20, weight: .medium))
                            Text("打开照片，点爱心或按 F 收藏。").font(EditionMetrics.label)
                                .foregroundStyle(EditionInk.soft)
                            Button("回到主页", action: onHome)
                                .buttonStyle(EditionButton(kind: .ink)).padding(.top, 5)
                        }
                        .frame(maxWidth: .infinity, minHeight: geometry.size.height * 0.8)
                        #else
                        ContentUnavailableView {
                            Label("还没有收藏", systemImage: "heart")
                        } description: {
                            Text("打开一张照片，点爱心或按 F，就能在这里重温。")
                        } actions: {
                            Button("回到主页", action: onHome)
                        }
                        .padding(.top, 52)
                        #endif
                    } else {
                        header(photoCount: photos.count)

                        if mode == .wall {
                            exhibitionWall(photos)
                        } else {
                            groupedList(groupedFavorites(photos), isWide: isWide)
                        }
                    }
                }
                .frame(maxWidth: Darkroom.LibraryPage.maximumWidth, alignment: .leading)
                .padding(.horizontal, Darkroom.LibraryPage.gutter(for: geometry.size.width))
                .padding(.top, Darkroom.LibraryPage.topInset)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.never, axes: .vertical)
        }
        .background {
            #if os(macOS)
            EditionInk.paper.ignoresSafeArea()
            #else
            JourneyAmbientBackdrop(
                accent: Radix.Mist.auraViolet,
                secondary: Radix.Mist.auraRose,
                strength: 0.22
            )
            #endif
        }
    }

    private func header(photoCount: Int) -> some View {
        HStack(spacing: 12) {
            Spacer(minLength: 0)
            DarkroomSegmentedControl(title: "收藏显示方式", options: modeOptions, selection: $mode)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("收藏共 \(photoCount) 张照片")
    }

    private struct ExhibitionRow: Identifiable {
        let id: String
        let items: [PhotoContext]
        let weights: [Double]
        let aspectRatio: Double
    }

    @ViewBuilder
    private func exhibitionWall(_ photos: [PhotoContext]) -> some View {
        if photos.count == 1, let only = photos.first {
            exhibitionCard(only)
                .aspectRatio(min(1.85, max(1.32, only.photo.aspectRatio)), contentMode: .fit)
                .frame(maxWidth: 820, alignment: .leading)
        } else {
            LazyVStack(spacing: gap) {
                ForEach(buildRows(from: photos)) { row in
                    GeometryReader { geometry in
                        let usableWidth = max(0, geometry.size.width - gap * CGFloat(row.items.count - 1))
                        let totalWeight = row.weights.reduce(0, +)
                        HStack(spacing: gap) {
                            ForEach(Array(row.items.enumerated()), id: \.element.id) { index, context in
                                exhibitionCard(context)
                                    .frame(width: usableWidth * CGFloat(row.weights[index] / totalWeight),
                                           height: geometry.size.height)
                            }
                        }
                    }
                    .aspectRatio(row.aspectRatio, contentMode: .fit)
                }
            }
        }
    }

    private func buildRows(from photos: [PhotoContext]) -> [ExhibitionRow] {
        stride(from: 0, to: photos.count, by: 2).map { index in
            let items = Array(photos[index..<min(index + 2, photos.count)])
            let weights = items.map { min(1.82, max(0.85, $0.photo.aspectRatio)) }
            let aspectRatio = items.count == 1
                ? min(2.35, max(1.75, photos[index].photo.aspectRatio * 1.18))
                : min(3.15, max(2.45, weights.reduce(0, +)))
            return ExhibitionRow(id: photos[index].id, items: items, weights: weights, aspectRatio: aspectRatio)
        }
    }

    private func exhibitionCard(_ context: PhotoContext) -> some View {
        photoPreview(context, limit: 1200, allowHDR: library.hdrEnabled && context.photo.isHDRCapable)
            .overlay(alignment: .topTrailing) {
                favoriteButton(context)
            }
    }

    private func photoPreview(_ context: PhotoContext, limit: Int, allowHDR: Bool = false) -> some View {
        Button {
            let photos = library.favoritePhotos
            guard let index = photos.firstIndex(where: { $0.id == context.id }) else { return }
            withAnimation(reduceMotion ? nil : .spring(duration: 0.30, bounce: 0.08)) {
                library.openViewer(PhotoSelection(sequence: photos, index: index))
            }
        } label: {
            JourneyImage(
                source: context.photo.imageSource(archiveFolder: library.archiveFolder),
                limit: limit,
                recipe: library.recipe(for: context.id),
                allowHDR: allowHDR,
                dynamicRange: .constrainedHigh
            )
            .clipShape(.rect(cornerRadius: Darkroom.Radius.medium))
            .overlay {
                RoundedRectangle(cornerRadius: Darkroom.Radius.medium, style: .continuous)
                    .strokeBorder(Darkroom.Luminous.specularRim, lineWidth: 0.55)
                    .allowsHitTesting(false)
            }
            .contentShape(.rect(cornerRadius: Darkroom.Radius.medium))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(context.photo.name)
        .accessibilityValue(context.journeyName)
    }

    private func favoriteButton(_ context: PhotoContext) -> some View {
        let inset: CGFloat = 7
        let radius = Darkroom.Radius.concentric(outer: Darkroom.Radius.medium, inset: inset)

        return Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.20)) {
                library.toggleFavorite(context.id)
            }
        } label: {
            Image(systemName: "heart.fill")
                .font(Darkroom.font(Darkroom.Typo.caption, .medium))
                .foregroundStyle(Radix.Red.s11.opacity(0.92))
                .frame(width: 24, height: 24)
                .background(Radix.blackA(8), in: .rect(cornerRadius: radius))
                .padding([.top, .trailing], inset)
                .frame(width: 44, height: 44, alignment: .topTrailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("取消收藏 \(context.photo.name)")
        .help("取消收藏")
    }

    private func groupedList(_ groups: [JourneyFavoriteGroup], isWide: Bool) -> some View {
        let groupsLayout = [GridItem(.adaptive(minimum: isWide ? 252 : 225), spacing: 20, alignment: .topLeading)]
        let photosLayout = [GridItem(.adaptive(minimum: 118), spacing: gap)]

        return LazyVGrid(columns: groupsLayout, alignment: .leading, spacing: 24) {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 8) {
                    groupHeader(group)

                    if group.items.count == 1, let photo = group.items.first {
                        photoPreview(photo, limit: 720)
                            .aspectRatio(1.46, contentMode: .fit)
                    } else {
                        LazyVGrid(columns: photosLayout, spacing: gap) {
                            ForEach(group.items) { context in
                                photoPreview(context, limit: 520)
                                    .aspectRatio(1.46, contentMode: .fit)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private func groupHeader(_ group: JourneyFavoriteGroup) -> some View {
        let label = HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(group.title)
                .font(Darkroom.cardTitleFont())
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text("\(group.items.count) 张")
                .font(Darkroom.font(Darkroom.Typo.caption, monospacedDigits: true))
                .foregroundStyle(.secondary)
                .fixedSize()
            if group.journeyID != nil {
                Image(systemName: "chevron.forward")
                    .font(Darkroom.font(Darkroom.Typo.caption, .medium))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .accessibilityAddTraits(.isHeader)

        if let journeyID = group.journeyID {
            Button {
                onOpenJourney(journeyID)
            } label: {
                label
            }
            .buttonStyle(.plain)
            .help("打开旅程")
        } else {
            label
        }
    }
}
