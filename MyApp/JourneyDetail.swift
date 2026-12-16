import SwiftUI

struct JourneyDetail: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(MemoryCenter.self) private var memory
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var activeDayFilterID: String?
    @State private var isPresentingSpace = false
    @State private var spaceAnchorPhotoID: String?
    @State private var noteDay: JourneyDay?
    @State private var showsRenameSheet = false
    @State private var showsGuidePopover = false

    let journey: Journey
    let isSpacePushed: Bool
    let onOpenMap: (String?, String?) -> Void
    let onOpenSpace: (String?, String?, SIMD2<Float>?) -> Void
    let onOpenImport: () -> Void

    init(
        journey: Journey,
        initialDay: String?,
        isSpacePushed: Bool,
        onOpenMap: @escaping (String?, String?) -> Void,
        onOpenSpace: @escaping (String?, String?, SIMD2<Float>?) -> Void,
        onOpenImport: @escaping () -> Void
    ) {
        self.journey = journey
        self.isSpacePushed = isSpacePushed
        self.onOpenMap = onOpenMap
        self.onOpenSpace = onOpenSpace
        self.onOpenImport = onOpenImport

        if let initialDay, journey.days.contains(where: { $0.id == initialDay }) {
            _activeDayFilterID = State(initialValue: initialDay)
        }
    }

    private var activeDayIndex: Int {
        guard let id = activeDayFilterID else { return 0 }
        return journey.days.firstIndex { $0.id == id } ?? 0
    }

    private var activeDay: JourneyDay? {
        guard journey.days.indices.contains(activeDayIndex) else { return journey.days.first }
        return journey.days[activeDayIndex]
    }

    private var mapPlaces: [MapPlaceGroup] {
        library.mapPlaces(for: journey)
    }

    var body: some View {
        Group {
            if journey.days.isEmpty {
                ContentUnavailableView("这趟旅程还没有照片", systemImage: "photo")
            } else {
                let allPhotos = library.photoContexts(for: journey)
                ZStack {
                    JourneyInfiniteGallery(
                        journey: journey,
                        photos: allPhotos,
                        mapCoordinates: mapPlaces.map(\.coordinate),
                        dayFilterID: activeDayFilterID,
                        // macOS keeps this canvas mounted underneath the spatial route.
                        isPausedForSpace: isPresentingSpace || isSpacePushed,
                        onSelectDay: { selected in
                            activeDayFilterID = selected
                            library.markRead(journeyID: journey.id, dayIndex: activeDayIndex)
                        },
                        onOpenPhoto: { context, panel in
                            openViewer(for: context.photo, initialPanel: panel)
                        },
                        onExplodeSpace: { photoID, point in
                            #if os(macOS)
                            onOpenSpace(photoID, activeDayFilterID, point)
                            #else
                            enterSpaceInPlace(anchorPhotoID: photoID)
                            #endif
                        }
                    )
                    .scaleEffect(isPresentingSpace && !reduceMotion ? 1.08 : 1.0)
                    .blur(radius: isPresentingSpace && !reduceMotion ? 10 : 0)
                    .opacity(isPresentingSpace ? 0 : 1)
                    .allowsHitTesting(!isPresentingSpace)

                    if isPresentingSpace {
                        JourneySpaceGallery(
                            journey: journey,
                            photos: allPhotos,
                            startingAt: spaceAnchorPhotoID,
                            onRequestDismiss: {
                                exitSpaceInPlace()
                            }
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        .zIndex(2)
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.34), value: isPresentingSpace)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Darkroom.void.ignoresSafeArea())
        .navigationBarBackButtonHidden(isPresentingSpace)
        .toolbar {
            if library.activeViewer == nil && !isPresentingSpace {
                journeyToolbar
            }
        }
        .onChange(of: journey.days.map(\.id)) { _, ids in
            if let activeDayFilterID, !ids.contains(activeDayFilterID) { self.activeDayFilterID = nil }
        }
        .sheet(isPresented: $showsRenameSheet) { JourneyRenameSheet(journey: journey) }
        .sheet(item: $noteDay) { day in
            JourneyDayNoteSheet(journey: journey, day: day)
        }
        .onAppear {
            if journey.days.indices.contains(activeDayIndex) {
                library.markRead(journeyID: journey.id, dayIndex: activeDayIndex)
            }
        }
    }

    @ToolbarContentBuilder
    private var journeyToolbar: some ToolbarContent {
        if journey.days.contains(where: { !$0.photos.isEmpty }) {
            #if !os(macOS)
            ToolbarItem(placement: .primaryAction) {
                Button("3D 空间", systemImage: "cube.transparent") {
                    let anchor = activeDay?.photos.first ?? library.coverPhoto(for: journey)
                    enterSpaceInPlace(anchorPhotoID: anchor?.id)
                }
                .help("进入照片的三维空间")
                .accessibilityIdentifier("journey-open-space")
            }
            #endif

            ToolbarItem(placement: .primaryAction) {
                Button("交互提示", systemImage: "info.circle") {
                    showsGuidePopover.toggle()
                }
                .help("画廊操作与快捷键")
                .popover(isPresented: $showsGuidePopover, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("点照片看原图，长按走进画面", systemImage: "photo")
                        #if os(macOS)
                        if !reduceMotion && !voiceOver {
                            Label("悬停 2.5 秒入画，移开取消", systemImage: "cursorarrow.rays")
                            Label("空格暂停或继续流动", systemImage: "keyboard")
                            Label("⇧⌘G 切换网格，逐张浏览", systemImage: "square.grid.2x2")
                        } else {
                            Label("选择照片，使用操作菜单中的「入画」", systemImage: "cube.transparent")
                        }
                        #else
                        Label("上下滑动调整画廊节奏", systemImage: "hand.draw")
                        #endif
                    }
                    .font(Darkroom.font(Darkroom.Typo.caption + 1, .medium))
                    .foregroundStyle(Darkroom.ink)
                    .padding(16)
                    .presentationCompactAdaptation(.popover)
                }
            }
        }

        ToolbarItem(placement: .primaryAction) {
            Menu("管理旅程", systemImage: "ellipsis.circle") {
                if let day = activeDay {
                    Button(library.note(for: journey, day: day).isEmpty ? "添加手记" : "编辑手记", systemImage: "pencil") {
                        noteDay = day
                    }
                }
                Button("重命名旅程", systemImage: "textformat") { showsRenameSheet = true }
                if !mapPlaces.isEmpty {
                    Button("在照片地图中查看", systemImage: "map", action: openCurrentLocation)
                }
                if DayFormat.date(journey.firstDay) != nil, library.personalJourneys.contains(where: { $0.id == journey.id }) {
                    let reminding = memory.hasReminder(journey.id)
                    Button(reminding ? "取消周年提醒" : "周年提醒", systemImage: reminding ? "bell.slash" : "bell") {
                        memory.toggleReminder(for: journey.id, library: library)
                    }
                }
                Divider()
                Button("导入照片", systemImage: "plus", action: onOpenImport)
            }
            .accessibilityIdentifier("journey-actions")
        }
    }

    private func enterSpaceInPlace(anchorPhotoID: String?) {
        spaceAnchorPhotoID = anchorPhotoID
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.34)) {
            isPresentingSpace = true
        }
    }

    private func exitSpaceInPlace() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.30)) {
            isPresentingSpace = false
        }
    }

    private func openCurrentLocation() {
        let dayID = activeDay?.id
        let place = mapPlaces.first { dayID == nil || $0.dayID == dayID }
        onOpenMap(activeDayFilterID ?? (journey.days.count == 1 ? dayID : nil), place?.name)
    }

    private func openViewer(
        for photo: JourneyPhoto,
        initialPanel: PhotoSelection.InitialPanel,
        initialSpatial: Bool = false
    ) {
        let sequence = library.photoContexts(for: journey, dayID: activeDayFilterID)
        guard let index = sequence.firstIndex(where: { $0.id == photo.id }) else { return }
        library.openViewer(PhotoSelection(
            sequence: sequence,
            index: index,
            initialPanel: initialPanel,
            initialSpatial: initialSpatial
        ))
    }
}

private struct JourneyDayNoteSheet: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""

    let journey: Journey
    let day: JourneyDay

    var body: some View {
        #if os(macOS)
        EditionWritingSheet(heading: "当天手记", note: true, save: {
            library.setNote(draft, for: journey, day: day)
            dismiss()
        }) {
            TextEditor(text: $draft)
                .font(.system(size: 16)).lineSpacing(4).scrollContentBackground(.hidden)
                .padding(11).frame(height: 155)
                .background(EditionInk.mount, in: .rect(cornerRadius: EditionMetrics.corner))
                .accessibilityLabel("当天手记")
        }
        .onAppear { draft = library.note(for: journey, day: day) }
        #else
        NavigationStack {
            TextEditor(text: $draft)
                .font(Darkroom.font(Darkroom.Typo.body))
                .padding(16)
                .accessibilityLabel("当天手记")
                .navigationTitle("当天手记")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消", role: .cancel) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            library.setNote(draft, for: journey, day: day)
                            dismiss()
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                }
        }
        .onAppear { draft = library.note(for: journey, day: day) }
        #endif
    }
}

// MARK: - Manage Journey Sheet

private struct JourneyTitlePicker: View {
    @Binding var title: String
    let names: [String]

    var body: some View {
        if !names.isEmpty {
            Button {
                let next = names.firstIndex(of: title).map { ($0 + 1) % names.count } ?? 0
                title = names[next]
                AccessibilityNotification.Announcement(title).post()
            } label: {
                Label("换个名字", systemImage: "arrow.triangle.2.circlepath")
                    .frame(minHeight: 30)
                    .contentShape(Rectangle())
            }
            .help("换一个建议名称，确认后保存")
            .accessibilityIdentifier("journey-another-name")
        }
    }
}

private struct JourneyRenameSheet: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    @State private var nameDraft = ""
    @State private var suggestions: [String] = []

    let journey: Journey

    private var title: String { nameDraft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        editor
        .onAppear {
            nameDraft = library.title(for: journey)
            nameFocused = true
        }
        .task(id: journey.id) {
            guard journey.latestDay.isEmpty else { return }
            let names = await JourneyNaming.draftNames(for: journey.photos, folder: library.archiveFolder)
            guard !Task.isCancelled else { return }
            suggestions = names
        }
    }

    private var editor: some View {
        #if os(macOS)
        EditionWritingSheet(heading: "重命名旅途", enabled: !title.isEmpty, save: saveTitle) {
            VStack(alignment: .leading, spacing: 11) {
                TextField("旅途名称", text: $nameDraft)
                    .textFieldStyle(.plain).font(.system(size: 17))
                    .focused($nameFocused).onSubmit(saveTitle)
                EditionRule()
                JourneyTitlePicker(title: $nameDraft, names: suggestions.isEmpty ? library.keepsakeNames(for: journey) : suggestions)
                    .buttonStyle(EditionButton(small: true))
            }
        }
        #else
        NavigationStack {
            Form {
                TextField("旅程名称", text: $nameDraft)
                    .focused($nameFocused)
                    .onSubmit(saveTitle)
                JourneyTitlePicker(title: $nameDraft, names: suggestions.isEmpty ? library.keepsakeNames(for: journey) : suggestions)
            }
            .formStyle(.grouped)
            .navigationTitle("重命名旅程")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: saveTitle)
                        .keyboardShortcut(.defaultAction)
                        .disabled(title.isEmpty)
                }
            }
        }
        #endif
    }

    private func saveTitle() {
        guard !title.isEmpty else { return }
        library.renameJourney(journey.id, to: title)
        dismiss()
    }
}

// MARK: - Actionable Pending Archive View ("待归类")

struct PendingArchiveView: View {
    @Environment(JourneyLibrary.self) private var library
    @State private var selectedIDs: Set<String> = []
    @State private var showsCreateJourneySheet = false
    @State private var newJourneyTitle = ""
    @FocusState private var titleFocused: Bool
    @State private var draftIDs: Set<String> = []
    @State private var titleChoices: [String] = []
    @State private var didEditTitle = false
    @State private var hasSelectedImport = false
    @State private var saving = false
    @State private var saveFailed = false
    @State private var assignmentFailed = false
    @State private var createdID: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let photos: [PhotoContext]
    var importPhotos: (() -> Void)?
    var onOpenJourney: ((String) -> Void)?

    var body: some View {
        ZStack(alignment: .top) {
            Darkroom.theater.ignoresSafeArea()
            JourneyContours()
                .frame(height: 255)
                .mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom))

            if library.isLoading {
                ProgressView("正在读取本机归档")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if photos.isEmpty {
                ContentUnavailableView {
                    Label("暂无待归类照片", systemImage: "tray")
                } actions: {
                    if let importPhotos {
                        Button("导入照片", systemImage: "plus", action: importPhotos)
                            .buttonStyle(JourneyWelcomeActionStyle())
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { proxy in
                    VStack(alignment: .leading, spacing: 16) {
                        archiveHeader(width: proxy.size.width)
                            .padding(.horizontal, 20)
                            .padding(.top, 22)
                        ScrollView {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 185, maximum: 320), spacing: 16)], alignment: .leading, spacing: 20) {
                                ForEach(photos.enumerated(), id: \.element.id) { index, context in
                                    let isSelected = selectedIDs.contains(context.id)
                                    ZStack(alignment: .topTrailing) {
                                        Button {
                                            withAnimation(reduceMotion ? nil : .spring(duration: 0.30, bounce: 0.08)) {
                                                library.openViewer(PhotoSelection(sequence: photos, index: index))
                                            }
                                        } label: {
                                            VStack(alignment: .leading, spacing: 6) {
                                                JourneyImage(
                                                    source: context.photo.imageSource(archiveFolder: library.archiveFolder),
                                                    recipe: library.recipe(for: context.id)
                                                )
                                                .modifier(JourneyPhotoHover())
                                                .aspectRatio(1.38, contentMode: .fit)
                                                .clipShape(RoundedRectangle(cornerRadius: Darkroom.Radius.medium, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: Darkroom.Radius.medium, style: .continuous)
                                                        .strokeBorder(isSelected ? AnyShapeStyle(Darkroom.sunrise) : AnyShapeStyle(Darkroom.hairline),
                                                                      lineWidth: isSelected ? 2 : Darkroom.hairlineWidth)
                                                )

                                                Text(context.photo.name)
                                                    .font(.system(size: Darkroom.Typo.caption, weight: .medium))
                                                    .foregroundStyle(Darkroom.ink)
                                                    .lineLimit(1)
                                                if let day = context.day {
                                                    Text(EditorialDate.fullChinese(day))
                                                        .font(.system(size: Darkroom.Typo.caption).monospacedDigit())
                                                        .foregroundStyle(Darkroom.inkSecondary)
                                                }
                                            }
                                        }
                                        .buttonStyle(DarkroomPressStyle(scale: 0.985))

                                        Toggle(isOn: selection(for: context.id)) {
                                            Label(
                                                "选择\(context.photo.name)",
                                                systemImage: isSelected ? "checkmark.circle.fill" : "circle"
                                            )
                                        }
                                        .labelStyle(.iconOnly)
                                        .toggleStyle(.button)
                                        .buttonStyle(DarkroomPressStyle())
                                        .font(.system(size: 20, weight: .medium))
                                        .foregroundStyle(isSelected ? Darkroom.amberBright : .white)
                                        .frame(width: 32, height: 32)
                                        .background(.black.opacity(0.68), in: Circle())
                                        .accessibilityLabel("选择\(context.photo.name)")
                                        .help(isSelected ? "取消选择" : "选择这张照片")
                                        .padding(8)
                                    }
                                    .contextMenu {
                                        Button("以此照片新建旅程…") {
                                            beginCreation([context.id])
                                        }
                                        assignmentMenu([context.id])
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 4)
                            .padding(.bottom, 24)
                        }
                    }
                    .frame(maxWidth: 1440, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .onAppear {
            guard !hasSelectedImport else { return }
            hasSelectedImport = true
            selectedIDs = library.lastPendingImport.intersection(photos.map(\.id))
        }
        .alert("无法归入这趟旅程", isPresented: $assignmentFailed) {
            Button("好", role: .cancel) {}
        } message: {
            Text("请检查选择的照片是否仍然待归类，以及本机存储空间是否充足。")
        }
        .onChange(of: photos.map(\.id)) { _, ids in
            selectedIDs.formIntersection(ids)
        }
        .sheet(isPresented: $showsCreateJourneySheet, onDismiss: {
            if let createdID { self.createdID = nil; onOpenJourney?(createdID) }
        }) {
            creationSheet
        }
    }

    private var creationSheet: some View {
        let preview = Array(photos.lazy.filter { draftIDs.contains($0.id) }.prefix(3))
        return VStack(spacing: 16) {
            JourneyDraftPrints(photos: preview)
                .frame(height: 130)
            Text("给旅程起个名字")
                .font(.system(size: 24, weight: .medium))
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                TextField("旅程名称", text: Binding(
                    get: { newJourneyTitle },
                    set: { value in
                        // AppKit echoes the initial value when focus moves to the field.
                        guard newJourneyTitle != value else { return }
                        didEditTitle = true
                        newJourneyTitle = value
                    }
                ), prompt: Text("留空自动命名"))
                    #if os(macOS)
                    .textFieldStyle(.plain).font(.system(size: 16)).padding(.horizontal, 14).frame(height: 40)
                    .background(EditionInk.mount, in: .rect(cornerRadius: EditionMetrics.corner))
                    #else
                    .textFieldStyle(.roundedBorder)
                    #endif
                    .labelsHidden()
                    .controlSize(.large)
                    .focused($titleFocused)
                    .accessibilityLabel("旅程名称")
                JourneyTitlePicker(title: $newJourneyTitle, names: titleChoices)
                    .buttonStyle(DarkroomPressStyle())
                    .foregroundStyle(Darkroom.amberBright)
                    .fixedSize()
            }
            .disabled(saving)
            if !draftIsCurrent || saveFailed {
                Text(saveFailed ? "写入失败，请检查本机可用空间后重试。" : "所选照片已发生变化，请取消后重新选择。")
                    .foregroundStyle(Darkroom.amberBright)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("取消", role: .cancel) { showsCreateJourneySheet = false }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(JourneyWelcomeActionStyle(secondary: true))
                    .disabled(saving)
                Spacer()
                Button(saving ? "正在创建…" : "用 \(draftIDs.count) 张照片创建", action: createJourney)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(JourneyWelcomeActionStyle())
                    .disabled(saving || !draftIsCurrent)
            }
            .padding(.top, 4)
        }
        .foregroundStyle(.white)
        .padding(24)
        .background { JourneyContours().background(Darkroom.theater).ignoresSafeArea() }
        .interactiveDismissDisabled(saving)
        #if os(macOS)
        .frame(minWidth: 355, idealWidth: 460, maxWidth: 510)
        .fixedSize(horizontal: false, vertical: true)
        #endif
        .onAppear { titleFocused = true }
        .task(id: draftIDs) {
            let selected = photos.filter { draftIDs.contains($0.id) }.map(\.photo)
            let names = await JourneyNaming.draftNames(for: selected, folder: library.archiveFolder)
            guard !Task.isCancelled, !saving, draftIsCurrent, titleChoices.isEmpty else { return }
            titleChoices = names
            if !didEditTitle, let first = library.suggestedKeepsakeName(from: names) { newJourneyTitle = first }
        }
    }

    private func archiveHeader(width: CGFloat) -> some View {
        let narrow = width < 590
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                selectionSummary
                Spacer()
                if !narrow { archiveActions }
            }
            if narrow { archiveActions }
        }
        .disabled(saving)
    }

    private var selectionSummary: some View {
        Text(selectedIDs.isEmpty ? "待归类 \(photos.count) 张" : "已选 \(selectedIDs.count) / \(photos.count) 张")
            .font(Darkroom.font(21, .medium, monospacedDigits: true))
            .foregroundStyle(Darkroom.ink)
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : .journalSnap, value: selectedIDs.count)
            .fixedSize()
    }

    private var archiveActions: some View {
        HStack(spacing: 12) {
            Button(selectedIDs.count == photos.count ? "取消全选" : "全选") {
                selectedIDs = selectedIDs.count == photos.count ? [] : Set(photos.map(\.id))
            }
            .buttonStyle(DarkroomPressStyle())
            .accessibilityIdentifier("pending-selection")
            assignmentMenu(selectedIDs)
            Button("新建旅程", systemImage: "folder.badge.plus") { beginCreation(selectedIDs) }
                .buttonStyle(JourneyWelcomeActionStyle())
                .disabled(selectedIDs.isEmpty)
                .accessibilityIdentifier("pending-create")
                .help(selectedIDs.isEmpty ? "请先勾选照片" : "用所选的 \(selectedIDs.count) 张照片创建旅程")
        }
        .fixedSize()
    }

    @ViewBuilder private func assignmentMenu(_ ids: Set<String>) -> some View {
        if !library.localJourneys.isEmpty {
            Menu("归入已有旅程") {
                ForEach(library.localJourneys) { trip in
                    Button(library.title(for: trip)) {
                        guard !saving else { return }
                        saving = true
                        Task {
                            let ok = await library.assignPendingPhotos(ids, toJourneyID: trip.id)
                            saving = false
                            if !ok { assignmentFailed = true }
                            else if library.pending.isEmpty { onOpenJourney?(trip.id) }
                        }
                    }
                }
            }
            .disabled(ids.isEmpty || saving)
        }
    }

    private func selection(for id: String) -> Binding<Bool> {
        Binding(
            get: { selectedIDs.contains(id) },
            set: { selected in
                if selected { selectedIDs.insert(id) } else { selectedIDs.remove(id) }
            }
        )
    }

    private var draftIsCurrent: Bool {
        !draftIDs.isEmpty && draftIDs.isSubset(of: Set(photos.map(\.id)))
    }

    private func beginCreation(_ ids: Set<String>) {
        guard !ids.isEmpty, !saving else { return }
        draftIDs = ids
        newJourneyTitle = ""
        titleChoices = []
        didEditTitle = false
        saveFailed = false
        showsCreateJourneySheet = true
    }

    private func createJourney() {
        guard draftIsCurrent, !saving else { return }
        saving = true
        Task {
            let id = await library.createJourneyFromPending(title: newJourneyTitle, photoIDs: draftIDs)
            saving = false
            guard let id else { saveFailed = true; return }
            createdID = id
            selectedIDs.subtract(draftIDs)
            showsCreateJourneySheet = false
        }
    }
}

private struct JourneyDraftPrints: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spread = false
    let photos: [PhotoContext]

    var body: some View {
        let open = reduceMotion || spread
        let count = photos.count
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        ZStack {
            ForEach(photos.enumerated(), id: \.element.id) { index, context in
                let side = Double(index) - Double(count - 1) * 0.5
                JourneyImage(source: context.photo.imageSource(archiveFolder: library.archiveFolder),
                             limit: 360, recipe: library.recipe(for: context.id))
                    .frame(width: count == 1 ? 160 : 104, height: 116)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(.white.opacity(0.72), lineWidth: 1))
                    .shadow(color: .black.opacity(0.56), radius: 8, y: 3)
                    .rotationEffect(.degrees(open ? side * 13 : 0))
                    .offset(x: open ? side * 80 : 0, y: open ? abs(side) * 10 : 0)
                    .zIndex(side == 0 ? 1 : 0)
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.58, bounce: 0.12), value: spread)
        .onAppear { spread = true }
        .accessibilityHidden(true)
    }
}
