import Photos
import SwiftUI

/// Decorative wallpaper. Each glyph is resolved once per canvas draw, regardless of the row count.
struct JourneyEmojiField: View {
    let album: JourneyAlbum
    var dense = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let food = album == .food
        let icons = food
            ? ["🍓","🥐","🍙","🍊","🍣","🥑","🍜","🍋","🍰","🥨","🍒","🥞","🥟","🍕","🥝","☕️","🍔"]
            : ["👩🏻‍🦱","🧑🏽‍🎨","👧","👨🏽‍🦱","👵🏻","🧔🏼","👩🏿‍🦱","🧑🏻‍🍳","👦🏼","🧓🏽","👱🏻‍♀️","👨🏻‍🎤","👩🏽","🧑🏻‍🚀","👨🏼‍🦰","👴🏽","🧑🏼‍🦱"]
        let tone = food ? Color(red: 0.67, green: 0.27, blue: 0.07) : Color(red: 0.38, green: 0.30, blue: 0.78)
        ZStack {
            RadialGradient(colors: [tone.opacity(0.53), tone.opacity(0.18), .clear],
                           center: .init(x: 0.68, y: 0.08), startRadius: 14, endRadius: dense ? 375 : 820)
            Canvas { context, size in
                let space: CGFloat = dense ? 52 : (size.width < 600 ? 54 : 72)
                let images = icons.map { context.resolve(Text($0).font(.system(size: space * 0.53))) }
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.rotate(by: .degrees(-8))
                let columns = Int(ceil(size.width / (2 * space))) + 2
                let rows = Int(ceil((size.height + size.width * 0.16) / (1.8 * space))) + 2
                for row in -rows...rows {
                    for col in -columns...columns {
                        let index = ((col + columns) * 7 + (row + rows) * 5) % images.count
                        let x = (CGFloat(col) + (row.isMultiple(of: 2) ? 0.47 : 0)) * space
                        context.opacity = [0.76, 0.43, 0.68, 0.85][index % 4]
                        context.draw(images[index], at: CGPoint(x: x, y: CGFloat(row) * space * 0.9))
                    }
                }
            }
            .opacity(reduceTransparency ? 0.22 : 0.76)
            .mask {
                if dense {
                    Color.white
                } else {
                    LinearGradient(stops: [.init(color: .clear, location: 0.02),
                                           .init(color: .white.opacity(0.1), location: 0.28),
                                           .init(color: .white, location: 0.83)], startPoint: .leading, endPoint: .trailing)
                }
            }
        }
        .mask(LinearGradient(stops: [.init(color: .white, location: 0),
                                    .init(color: .white.opacity(0.93), location: 0.27),
                                    .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        .clipped()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct JourneyAlbumsView: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(SystemPhotoLibrary.self) private var system
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var feed = JourneyAlbumFeed()
    @Binding var album: JourneyAlbum
    @State private var picker: JourneyAlbum?
    @State private var networkRetry: Int?
    @State private var retry = 0
    @Namespace private var selection
    let onImport: () -> Void
    let onOpenJourney: (String, String?) -> Void

    private struct Scan: Equatable {
        let revision: Int
        let ready: Bool
        let retry: Int
    }

    var body: some View {
        let scan = Scan(revision: library.albumRevision, ready: !system.isIndexing, retry: retry)
        let valid = feed.revision == scan.revision
        let sequence = valid ? feed.items(in: album) : []
        let busy = !valid || feed.scanning || library.isLoading || (system.isIndexing && feed.all.isEmpty)
        GeometryReader { proxy in
            let compact = proxy.size.width < 610
            let inset = Darkroom.LibraryPage.gutter(for: proxy.size.width)
            ZStack(alignment: .top) {
                Darkroom.theater.ignoresSafeArea()
                JourneyContours()
                    .frame(height: compact ? 195 : 267)
                    .opacity(0.5)
                    .mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom))
                JourneyEmojiField(album: album)
                    .frame(height: compact ? 218 : 300)
                    .id(album)
                    .transition(reduceMotion ? .identity : .opacity)
                VStack(spacing: compact ? 16 : 22) {
                    VStack(alignment: .leading, spacing: 14) {
                        header(compact: compact, valid: valid)
                        if busy || feed.unavailable > 0 {
                            status(busy: busy, valid: valid)
                        }
                    }
                    .padding(.horizontal, inset)
                    .padding(.top, compact ? 24 : 44)
                    .frame(maxWidth: Darkroom.LibraryPage.maximumWidth)
                    ScrollView {
                        VStack {
                            if !sequence.isEmpty {
                                photoGrid(sequence, width: min(proxy.size.width, Darkroom.LibraryPage.maximumWidth) - 2 * inset,
                                          height: proxy.size.height)
                            } else if !busy {
                                empty.frame(minHeight: max(180, proxy.size.height * 0.55))
                            }
                        }
                        .padding(.horizontal, inset)
                        .padding(.bottom, 32)
                        .frame(maxWidth: Darkroom.LibraryPage.maximumWidth)
                        .frame(maxWidth: .infinity)
                    }
                    .id(album)
                    .transition(reduceMotion ? .identity : .offset(x: album == .food ? -22 : 22).combined(with: .opacity))
                }
            }
        }
        .task(id: scan, priority: .utility) {
            let network = networkRetry == scan.revision
            await feed.refresh(library: library, network: network)
            if !Task.isCancelled { networkRetry = nil }
        }
        .sheet(item: $picker) { selectedAlbum in
            JourneyAlbumPicker(album: selectedAlbum, feed: feed)
        }
        .onChange(of: library.albumRevision) { picker = nil }
        #if os(macOS)
        .navigationSubtitle(library.showingExamples ? "示例照片" : "")
        #endif
        .accessibilityIdentifier("journey-albums")
    }

    private func header(compact: Bool, valid: Bool) -> some View {
        HStack(spacing: compact ? 14 : 30) {
            ForEach(JourneyAlbum.allCases) { item in
                let active = item == album
                let count = valid ? feed.items(in: item).count : 0
                Button {
                    withAnimation(reduceMotion ? nil : .journalGlide) { album = item }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.rawValue)
                            .font(Darkroom.font(compact ? 25 : 36, .semibold))
                        Text("\(count)")
                            .font(Darkroom.font(compact ? 13 : 16, .medium, monospacedDigits: true))
                            .foregroundStyle(active ? Darkroom.amberBright : Darkroom.inkSecondary)
                    }
                    .foregroundStyle(active ? Darkroom.ink : Darkroom.inkSecondary)
                    .padding(.vertical, 10)
                    .overlay(alignment: .bottomLeading) {
                        if active {
                            Capsule().fill(Darkroom.sunrise)
                                .frame(height: 3)
                                .matchedGeometryEffect(id: "selected", in: selection)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(DarkroomPressStyle())
                .accessibilityLabel("\(item.rawValue)专辑")
                .accessibilityValue("\(count) 张")
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("album-\(item == .food ? "food" : "people")")
            }
            Spacer(minLength: 2)
            if valid && !feed.all.isEmpty {
                Button { picker = album } label: {
                    Group {
                        if compact { Image(systemName: "plus") }
                        else { Label("添加照片", systemImage: "plus") }
                    }
                }
                .buttonStyle(JourneyWelcomeActionStyle())
                .accessibilityLabel("添加照片到\(album.rawValue)专辑")
                .accessibilityIdentifier("album-add")
                .help("从图库中补选照片")
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 5)
    }

    @ViewBuilder private func status(busy: Bool, valid: Bool) -> some View {
        if busy {
            HStack(spacing: 10) {
                if valid && !feed.all.isEmpty {
                    ProgressView(value: Double(feed.completed), total: Double(feed.all.count))
                        .tint(Darkroom.amberSolid)
                        .frame(maxWidth: 125)
                        .accessibilityLabel("正在整理专辑")
                    Text("\(feed.completed) / \(feed.all.count)").monospacedDigit()
                } else {
                    ProgressView().controlSize(.small)
                    Text("正在整理专辑")
                }
            }
            .font(.callout)
        } else {
            HStack {
                Text("\(feed.unavailable) 张暂未读取")
                Button("重试") { retry += 1 }
                if library.albumAssets.count > 0 {
                    Button("允许下载缩略图") {
                        networkRetry = library.albumRevision
                        retry += 1
                    }
                    .help("这次重试允许从 iCloud 下载尚未识别的照片缩略图")
                }
            }
            .font(.callout)
        }
    }

    @ViewBuilder private var empty: some View {
        if feed.all.isEmpty {
            ContentUnavailableView {
                Label("从几张照片开始", systemImage: "photo.stack")
            } actions: {
                if system.authorization == .notDetermined {
                    Button("连接照片图库") { Task { await system.connect(using: library) } }
                        .buttonStyle(JourneyWelcomeActionStyle())
                }
                Button("导入照片", action: onImport)
                    .buttonStyle(JourneyWelcomeActionStyle(secondary: true))
                if library.canShowExamples {
                    Button("先看示例") { library.setShowingExamples(true) }
                }
            }
        } else {
            ContentUnavailableView {
                Label(album == .food ? "还没找到美食照片" : "还没找到人物照片", systemImage: album.symbol)
            } actions: {
                Button("从图库挑选") { picker = album }
                    .buttonStyle(JourneyWelcomeActionStyle())
            }
        }
    }

    @ViewBuilder private func photoGrid(_ items: [PhotoContext], width: CGFloat, height: CGFloat) -> some View {
        if items.count == 1 && !feed.scanning {
            let aspect = max(0.4, min(2.4, items[0].photo.aspectRatio))
            let w = max(100, min(width, max(280, height - 186) * aspect))
            cell(items[0], at: 0, sequence: items, single: true)
                .frame(width: w, height: w / aspect)
                .frame(maxWidth: .infinity)
        } else {
            let gap: CGFloat = width < 610 ? 6 : 10
            let column = GridItem(.adaptive(minimum: width < 610 ? 128 : 204), spacing: gap)
            LazyVGrid(columns: [column], alignment: .leading, spacing: gap) {
                ForEach(items.enumerated(), id: \.element.id) { index, item in
                    cell(item, at: index, sequence: items, single: false)
                        .aspectRatio(1, contentMode: .fit)
                }
            }
        }
    }

    private func cell(_ context: PhotoContext, at index: Int, sequence: [PhotoContext], single: Bool) -> some View {
        let favorite = library.favorites.contains(context.id)
        return Button {
            library.openViewer(PhotoSelection(sequence: sequence, index: index))
        } label: {
            JourneyImage(source: context.photo.imageSource(archiveFolder: library.archiveFolder),
                         limit: single ? 1600 : 560, recipe: library.recipe(for: context.id),
                         allowHDR: library.hdrEnabled, fadeOnLoad: true)
                .modifier(JourneyPhotoHover())
                .overlay(alignment: .bottomLeading) {
                    if favorite {
                        Image(systemName: "heart.fill").foregroundStyle(.white).shadow(radius: 3).padding(12)
                    }
                }
                .clipShape(.rect(cornerRadius: single ? Darkroom.Radius.large : Darkroom.Radius.medium, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(DarkroomPressStyle())
        .accessibilityLabel(EditorialDate.join([context.photo.name, context.journeyName,
                                                 context.day.map(EditorialDate.fullChinese), favorite ? "已收藏" : nil]))
        .accessibilityIdentifier("album-photo-\(context.id)")
        .contextMenu {
            Button(favorite ? "取消收藏" : "收藏", systemImage: favorite ? "heart.slash" : "heart") {
                library.toggleFavorite(context.id)
            }
            if let id = context.journeyID {
                Button("查看所属旅程", systemImage: "book") { onOpenJourney(id, context.day) }
            }
            let other: JourneyAlbum = album == .food ? .people : .food
            Button("加入\(other.rawValue)专辑", systemImage: other.symbol) {
                library.setAlbumMembership(true, in: other, ids: [context.id])
            }
            Divider()
            Button("从\(album.rawValue)专辑移出", systemImage: "minus.circle") {
                library.setAlbumMembership(false, in: album, ids: [context.id])
            }
        }
        .accessibilityAction(named: "从当前专辑移出") {
            library.setAlbumMembership(false, in: album, ids: [context.id])
        }
    }
}

private struct JourneyAlbumPicker: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var chosen = Set<String>()
    let album: JourneyAlbum
    let feed: JourneyAlbumFeed

    var body: some View {
        let current = Set(feed.items(in: album).map(\.id))
        VStack(spacing: 0) {
            HStack {
                Text("添加到\(album.rawValue)专辑")
                    .font(Darkroom.sectionTitleFont())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("取消", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(chosen.isEmpty ? "添加" : "添加 \(chosen.count) 张") {
                    library.setAlbumMembership(true, in: album, ids: chosen)
                    dismiss()
                }
                .buttonStyle(JourneyWelcomeActionStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
            .padding(16)
            Divider()
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 6)], spacing: 6) {
                    ForEach(feed.all) { item in
                        let present = current.contains(item.id)
                        let active = chosen.contains(item.id) || present
                        Button {
                            if !chosen.insert(item.id).inserted { chosen.remove(item.id) }
                        } label: {
                            JourneyImage(source: item.photo.imageSource(archiveFolder: library.archiveFolder),
                                         limit: 320, recipe: library.recipe(for: item.id))
                                .aspectRatio(1, contentMode: .fit)
                                .clipShape(.rect(cornerRadius: Darkroom.Radius.small))
                                .overlay(alignment: .topTrailing) {
                                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                        .font(.title2).foregroundStyle(active ? Darkroom.amberSolid : .white, .black)
                                        .shadow(radius: 2).padding(6)
                                }
                        }
                        .disabled(present)
                        .opacity(present ? 0.45 : 1)
                        .buttonStyle(DarkroomPressStyle())
                        .accessibilityLabel(item.photo.name)
                        .accessibilityValue(present ? "已在专辑" : active ? "已选" : "未选")
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
                .padding(16)
            }
        }
        .background(Darkroom.void)
        #if os(macOS)
        .frame(minWidth: 390, idealWidth: 660, minHeight: 320, idealHeight: 510)
        #endif
    }
}
