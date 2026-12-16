#if os(macOS)
import SwiftUI

/// Each physical print keeps its identity while the other prints move around it.
private struct BookPrints: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduced
    let edition: JourneyEdition?
    let compact: Bool
    let marked: Bool
    let expanded: Bool
    @Binding var selected: Int

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let moving = expanded && !reduced
            let coverH = min(h * (compact ? 0.82 : 0.717), w * 0.72)
            let coverW = coverH * 0.775
            let plates = edition?.frames ?? []
            ZStack {
                if plates.isEmpty {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(EditionInk.line.opacity(0.54))
                        .frame(width: coverW, height: coverH)
                        .overlay {
                            if edition != nil {
                                Image(systemName: "book.closed").font(.title2).foregroundStyle(EditionInk.soft)
                            }
                        }
                }
                ForEach(Array(plates.enumerated()), id: \.element.id) { offset, frame in
                    let front = offset == selected
                    let slot = front ? 0 : (offset == 0 ? selected : offset)
                    let direction: CGFloat = slot == 0 ? 0 : (slot == 1 ? -1 : 1)
                    let spread = min((w * 0.91 - coverW * 1.10) / 2, coverW * (moving ? 0.47 : 0.335))
                    printFace(frame.photo, front: front)
                        .frame(width: coverW, height: coverH)
                        .shadow(color: .black.opacity(front ? 0.16 : 0.09), radius: h * 0.022, x: 0, y: h * 0.018)
                        .shadow(color: .black.opacity(front ? 0.085 : 0.04), radius: h * 0.039, x: 0, y: h * 0.04)
                        .scaleEffect(front ? (moving ? 1.045 : 1) : 0.86)
                        .rotationEffect(.degrees(direction * (moving ? 15 : 10)))
                        .offset(x: spread * direction, y: front ? (moving ? -h * 0.037 : 0) : h * 0.022)
                        .zIndex(front ? 2 : 0)
                }
                if marked && !compact {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: min(23, w * 0.087)))
                        .foregroundStyle(EditionInk.vermilion)
                        .shadow(color: .black.opacity(0.18), radius: 1, y: 1)
                        .offset(x: coverW * 0.30, y: -coverH * (moving ? 0.498 : 0.433))
                        .zIndex(3)
                }
            }
            .frame(width: w, height: h)
            .animation(reduced ? nil : .spring(duration: 0.38, bounce: 0.12), value: expanded)
            .animation(reduced ? nil : .smooth(duration: 0.24), value: selected)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                guard !compact, plates.count > 1 else { return }
                var next = 0
                if case let .active(point) = phase, !reduced {
                    if point.x < w * 0.34 { next = 1 }
                    if point.x > w * 0.66 { next = plates.count - 1 }
                }
                if selected != next { selected = next }
            }
        }
        .accessibilityHidden(true)
    }

    private func printFace(_ photo: JourneyPhoto, front: Bool) -> some View {
        let radius: CGFloat = compact ? 2 : 4
        return JourneyImage(source: photo.imageSource(archiveFolder: library.archiveFolder),
                            limit: compact ? 280 : 640, recipe: library.recipe(for: photo.id),
                            allowHDR: library.hdrEnabled, dynamicRange: .constrainedHigh, fadeOnLoad: true)
            .padding(front ? 0 : (compact ? 1 : 2))
            .background(.white)
            .overlay {
                if front {
                    LinearGradient(stops: [
                        .init(color: .black.opacity(0.26), location: 0),
                        .init(color: .white.opacity(0.20), location: 0.018),
                        .init(color: .clear, location: 0.043),
                        .init(color: .black.opacity(0.25), location: 0.060),
                        .init(color: .white.opacity(0.15), location: 0.075),
                        .init(color: .clear, location: 0.095)
                    ], startPoint: .leading, endPoint: .trailing)
                }
            }
            .clipShape(.rect(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(.black.opacity(0.09), lineWidth: 0.55) }
    }
}

/// A system tooltip over visible type would cover the subject on long hovers.
private struct CoverTitleHelp: ViewModifier {
    let title: String
    let enabled: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if enabled { content.help(title) } else { content }
    }
}

struct JourneyBookView: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var edition: JourneyEdition?
    @State private var printed: PrintedCover?
    private struct Peek: Equatable {
        let index: Int
        let source: JourneyImageSource
        let recipe: PhotoRecipe
        let hdr: Bool
    }
    @State private var preview: (key: Peek, image: CoverPreview)?
    @State private var selected = 0
    @State private var hovered = false
    @FocusState private var focused: Bool

    let trip: Journey
    let height: CGFloat
    let list: Bool
    let posters: Bool
    let soloWidth: CGFloat?
    let open: (String, String?) -> Void
    let space: ((String, String?) -> Void)?
    let write: () -> Void
    let rename: () -> Void

    private struct Request: Equatable {
        let id: String
        let cover: String?
        let revision: Int
        let filter: Int
    }

    private var marked: Bool { library.bookmarkedJourneys.contains(trip.id) }
    private var title: String { library.title(for: trip) }
    private var peek: Peek? {
        guard posters, !reduced, selected > 0, let frames = edition?.frames, frames.indices.contains(selected),
              let source = frames[selected].photo.imageSource(archiveFolder: library.archiveFolder) else { return nil }
        return Peek(index: selected, source: source, recipe: library.recipe(for: frames[selected].id), hdr: library.hdrEnabled)
    }
    private var visibleIndex: Int {
        guard posters else { return selected }
        return preview?.key == peek && preview != nil ? selected : 0
    }
    private var frame: JourneyEdition.Frame? {
        let index = posters && visibleIndex == 0 ? (printed?.photoIndex ?? 0) : visibleIndex
        guard let frames = edition?.frames, frames.indices.contains(index) else { return nil }
        return frames[index]
    }
    private var bookmarkLabel: String { marked ? "移除书签" : "添加书签" }
    private var caption: String {
        let label = JourneyEdition.caption(for: trip, title: title, frame: frame, inscription: library.inscriptions[trip.id],
                                           notes: library.customNotes)
        if posters && label == title && soloWidth == nil { return length }
        if posters && visibleIndex == 0, let stamp = request?.words.line, !stamp.isEmpty,
           !trip.dotDateCaption.isEmpty, label == stamp + "  ·  " + trip.dotDateCaption {
            return trip.dotDateCaption
        }
        return label
    }
    private var request: CoverRequest? {
        guard posters, let edition else { return nil }
        return .make(trip: trip, edition: edition, library: library,
                     large: soloWidth != nil, highContrast: contrast == .increased)
    }
    private var length: String { "\(edition?.count ?? trip.photoCount) 张" }
    private var active: Bool { hovered || focused }

    var body: some View {
        let key = Request(id: trip.id, cover: library.customCovers[trip.id],
                          revision: library.photoIndexRevision, filter: library.filterRevision)
        Group {
            if !list, let soloWidth {
                openBook(width: soloWidth)
            } else if list {
                HStack(spacing: 12) {
                    Button(action: resume) {
                        HStack(spacing: 18) {
                            art.frame(width: 88, height: 74)
                            VStack(alignment: .leading, spacing: 5) {
                                name
                                annotation
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            count
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focused($focused)
                    bookmark
                }
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { Divider() }
            } else {
                VStack(alignment: .leading, spacing: posters ? 5 : 13) {
                    Button(action: resume) {
                        if posters {
                            poster
                        } else {
                            art.frame(height: height)
                                .background(EditionInk.mount, in: .rect(cornerRadius: 8))
                                .contentShape(Rectangle())
                        }
                    }
                    .buttonStyle(.plain)
                    .focused($focused)
                    .accessibilityLabel(title)
                    .modifier(CoverTitleHelp(title: title, enabled: !posters || title.count > 52))
                    .accessibilityValue(caption == length ? length : "\(caption)，\(length)")
                    .accessibilityHint("打开旅途")
                    .accessibilityIdentifier("book-\(trip.id)")
                    .overlay(alignment: .topTrailing) {
                        if !posters, let space, let frame, active {
                            Button { space(trip.id, frame.id) } label: {
                                Image(systemName: "cube.transparent")
                                    .font(.system(size: 14, weight: .medium))
                                    .frame(width: 30, height: 30)
                                    .foregroundStyle(Color.primary)
                                    .modifier(EditionGlass(interactive: true))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("入画")
                            .help("进入这趟旅途的三维画廊")
                            .padding(7)
                            .transition(.opacity)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 2) {
                            Button(action: resume) {
                                Group {
                                    if posters { annotation } else { name }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .focusable(false)
                            .accessibilityHidden(true)
                            if posters, active, let space, let frame {
                                Button { space(trip.id, frame.id) } label: {
                                    Image(systemName: "cube.transparent")
                                        .font(.system(size: 15, weight: .medium))
                                        .frame(width: 28, height: 28).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(EditionInk.text)
                                .accessibilityLabel("入画")
                                .help("进入这张照片的三维空间")
                                .transition(.opacity)
                            }
                            if active && height >= 150 {
                                Button(action: write) {
                                    Image(systemName: "pencil").font(.system(size: 14))
                                        .frame(width: 28, height: 28).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).foregroundStyle(EditionInk.soft)
                                .help("编辑题记").accessibilityLabel("编辑题记")
                                .transition(.opacity)
                            }
                            bookmark.padding(.trailing, -6)
                        }
                        .frame(height: posters ? 30 : 21)
                        if !posters { annotation }
                    }
                    .padding(.horizontal, 2)
                }
            }
        }
        .foregroundStyle(EditionInk.text)
        .contentShape(Rectangle())
        .onHover { value in
            withAnimation(reduced ? nil : .easeOut(duration: 0.16)) { hovered = value }
            if !value { selected = 0 }
        }
        .contextMenu {
            Button("从头翻阅", systemImage: "book") { open(trip.id, nil) }
            if let frame {
                if let space {
                    Button("入画", systemImage: "cube.transparent") { space(trip.id, frame.id) }
                }
                if frame.id != (library.customCovers[trip.id] ?? trip.cover) {
                    Button("用这张做封面", systemImage: "photo") { library.setCoverPhoto(frame.id, for: trip.id) }
                }
            }
            if posters, let request, let printed, printed.photoIndex != nil {
                let next = printed.nextLayout(for: request)
                Button("换个版式", systemImage: "rectangle.2.swap") {
                    library.setCoverLayout(next, for: trip.id)
                }
                .accessibilityHint("换成\(next.label)版式")
                if request.preferred != nil {
                    Button("恢复自动排版", systemImage: "arrow.uturn.backward") {
                        library.setCoverLayout(nil, for: trip.id)
                    }
                }
            }
            Divider()
            Button("换个名字…", systemImage: "textformat", action: rename)
            Button(library.inscriptions[trip.id] == nil ? "写题记…" : "编辑题记…", systemImage: "pencil", action: write)
            Button(bookmarkLabel, systemImage: marked ? "bookmark.slash" : "bookmark") {
                library.toggleBookmark(for: trip.id)
            }
        }
        .accessibilityAction(named: "换个名字", rename)
        .accessibilityAction(named: "编辑题记", write)
        .onDisappear {
            hovered = false
            selected = 0
            preview = nil
            printed = nil
        }
        .task(id: key) {
            let result = await JourneyEdition.prepare(trip, override: key.cover, favorites: library.favorites,
                                                      reviews: library.photoReviews)
            guard !Task.isCancelled else { return }
            selected = 0
            edition = result
        }
        .task(id: request) {
            guard let request else { printed = nil; return }
            let cover = await JourneyCoverStudio.shared.printCover(request)
            guard !Task.isCancelled else { return }
            selected = 0
            withAnimation(reduced ? nil : .easeOut(duration: 0.24)) { printed = cover }
        }
    }

    /// A new library can begin with one print. Give it a reading spread of its own.
    private func openBook(width: CGFloat) -> some View {
        HStack(spacing: width * 0.047) {
            Button(action: resume) {
                poster.frame(width: width * 0.52)
            }
            .buttonStyle(.plain)
            .focused($focused)
            .accessibilityLabel("翻阅《\(title)》")
            .modifier(CoverTitleHelp(title: title, enabled: title.count > 52))
            .accessibilityIdentifier("book-\(trip.id)")
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    Text(caption).font(.system(size: min(25, width * 0.026), weight: .medium, design: .serif))
                        .lineSpacing(4).lineLimit(5).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    bookmark
                }
                HStack(spacing: 16) {
                    count
                    Button(library.inscriptions[trip.id] == nil ? "写题记" : "编辑题记", systemImage: "pencil", action: write)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("book-write")
                }.foregroundStyle(EditionInk.soft)
                HStack(spacing: 10) {
                    Button("翻阅旅途", systemImage: "book", action: resume)
                        .buttonStyle(EditionButton(kind: .ink))
                    if let space, let frame {
                        Button("入画", systemImage: "cube.transparent") { space(trip.id, frame.id) }
                    }
                }
                .buttonStyle(EditionButton())
                .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Edge previews replace only the lead photograph. Type is always visible.
    private var poster: some View {
        let shape = RoundedRectangle(cornerRadius: soloWidth == nil ? 6 : 9, style: .continuous)
        let frames = edition?.frames ?? []
        let alternate = frames.indices.filter { $0 > (printed?.photoIndex ?? 0) }
        let slots = alternate.count == 2 ? [alternate[0], 0, alternate[1]] : [0] + alternate
        let peek = self.peek
        return Rectangle().fill(EditionInk.mount)
            .aspectRatio(4.0/3.0, contentMode: .fit)
            .overlay {
                if let printed {
                    JourneyLiveCover(cover: printed, preview: preview?.key == peek ? preview?.image : nil,
                                     slots: slots, selected: $selected)
                } else {
                    Text(title).font(.custom("STSongti-SC-Bold", size: 28))
                        .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.65)
                        .foregroundStyle(EditionInk.soft).padding(20)
                }
            }
            .overlay(alignment: .bottom) {
                if active, slots.count > 1, !reduced, printed?.layout != .contact {
                    HStack(spacing: 4) {
                        ForEach(slots, id: \.self) { index in
                            Capsule().fill(.white.opacity(index == visibleIndex ? 1 : 0.45))
                                .frame(width: index == visibleIndex ? 19 : 9, height: 2.5)
                        }
                    }
                    .shadow(color: .black.opacity(0.52), radius: 1.5, y: 0.5)
                    .padding(.bottom, 9).allowsHitTesting(false).transition(.opacity)
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.55).allowsHitTesting(false) }
            .contentShape(shape)
            .animation(reduced ? nil : .easeOut(duration: 0.18), value: selected)
            .task(id: peek) {
                guard let peek, let printed else { preview = nil; return }
                // Don't start an iCloud request just because the pointer crossed a row.
                try? await Task.sleep(for: .milliseconds(205))
                guard !Task.isCancelled else { return }
                let fresh = await JourneyCoverStudio.shared.preview(peek.source, recipe: peek.recipe,
                                                                    hdr: peek.hdr, cover: printed)
                guard !Task.isCancelled, let fresh else { return }
                withAnimation(reduced ? nil : .smooth(duration: 0.36)) {
                    preview = (peek, fresh)
                }
            }
            .onChange(of: reduced) { if reduced { selected = 0 } }
            .accessibilityHidden(true)
    }

    private var art: some View {
        BookPrints(edition: edition, compact: list, marked: marked, expanded: active,
                   selected: $selected)
    }

    private var name: some View {
        Text(title).font(.system(size: 16, weight: .semibold)).lineLimit(1).help(title)
    }
    private var count: some View {
        Text(length).font(.system(size: 12).monospacedDigit())
            .foregroundStyle(EditionInk.soft).fixedSize()
    }
    private var annotation: some View {
        Text(caption)
            .font(.system(size: 12.5))
            .foregroundStyle(contrast == .increased ? EditionInk.text : EditionInk.soft)
            .lineLimit(1)
            .minimumScaleFactor(0.91)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(caption)
    }
    private var bookmark: some View {
        Button { library.toggleBookmark(for: trip.id) } label: {
            Image(systemName: marked ? "bookmark.fill" : "bookmark")
                .font(.system(size: 14, weight: marked ? .semibold : .regular))
                .foregroundStyle(marked ? EditionInk.vermilion : EditionInk.soft)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
                .contentTransition(reduced ? .identity : .symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .help(bookmarkLabel + " · " + title)
        .accessibilityLabel(bookmarkLabel + "，" + title)
        .accessibilityIdentifier("bookmark-\(trip.id)")
    }

    private func resume() {
        let index = library.lastReadDayIndex(for: trip)
        open(trip.id, index > 0 && trip.days.indices.contains(index) ? trip.days[index].id : nil)
    }
}
#endif
