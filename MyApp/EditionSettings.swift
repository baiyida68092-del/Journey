#if os(macOS)
import Photos
import SwiftUI
import UserNotifications

struct EditionSettings: View {
    @Binding var appearance: JourneyAppearance
    @Binding var reunion: Bool
    let notificationSettings: () -> Void
    @Environment(JourneyLibrary.self) private var library
    @Environment(MemoryCenter.self) private var memory
    @Environment(SystemPhotoLibrary.self) private var photos
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var connected: Bool { photos.authorization == .authorized || photos.authorization == .limited }
    private var status: String {
        if photos.requestingAccess { return "请在系统弹窗中选择访问范围。" }
        if photos.isIndexing { return "正在整理照片，关闭设置后会继续。" }
        switch photos.authorization {
        case .authorized:
            return photos.scannedCount.map { $0 == 0 ? "还没有读到照片。" : "已检查 \($0) 张照片" } ?? "已连接"
        case .limited: return "仅整理你允许访问的照片。"
        case .notDetermined: return "从 Mac「照片」读取 iCloud 照片，保留原图库。"
        case .restricted: return "这台 Mac 限制了图库访问。"
        case .denied: return "请在系统设置中允许 Journey 访问照片。"
        @unknown default: return "暂时无法访问图库。"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("设置").font(EditionMetrics.heading).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("完成") { dismiss() }
                    .buttonStyle(EditionButton(kind: .ink, small: true))
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("settings-done")
            }
            .padding(.horizontal, EditionMetrics.inset).padding(.top, 22).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    appearanceChoices.padding(.top, 10).padding(.bottom, 19)
                    EditionRule()
                    libraryAccess.padding(.vertical, 17)
                    if connected {
                        EditionRule()
                        archive.padding(.vertical, 16)
                    }
                    EditionRule()
                    VStack(spacing: 0) {
                        Toggle(isOn: $reunion) { line("重逢", symbol: "rectangle.split.2x1") }
                            .help("并排回看不同旅途中，在同一带拍下的两张照片")
                            .accessibilityIdentifier("home-reunion-enabled")
                        Toggle(isOn: Binding(get: { memory.isEnabled }, set: { memory.setEnabled($0, library: library) })) {
                            line("回忆提醒", symbol: "bell")
                        }
                        .accessibilityIdentifier("memory-notifications-toggle")
                    }
                    .toggleStyle(EditionSwitch()).padding(.top, 8)
                    if memory.isEnabled { reminder.padding(.top, 10) }
                }
                .padding(.horizontal, EditionMetrics.inset).padding(.bottom, 22)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.automatic)
        }
        .foregroundStyle(EditionInk.text)
        .frame(width: 484, height: connected ? 548 : (memory.isEnabled ? 504 : 395))
        .background(EditionInk.paper.ignoresSafeArea())
        .onExitCommand { dismiss() }
    }

    private func line(_ title: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 15, weight: .regular))
                .frame(width: 18).accessibilityHidden(true)
            Text(title).font(.system(size: 14, weight: .medium))
        }
    }

    private var appearanceChoices: some View {
        HStack(spacing: 12) {
            ForEach(JourneyAppearance.allCases, id: \.self) { mode in
                let current = appearance == mode
                Button { appearance = mode } label: {
                    VStack(spacing: 9) {
                        EditionProof(mode: mode)
                            .frame(height: 81)
                            .clipShape(.rect(cornerRadius: 9))
                            .padding(3)
                            .overlay {
                                RoundedRectangle(cornerRadius: EditionMetrics.corner)
                                    .strokeBorder(current ? EditionInk.vermilion : Color.clear, lineWidth: 1.6)
                            }
                            .accessibilityHidden(true)
                        HStack(spacing: 4) {
                            if current {
                                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                                    .accessibilityHidden(true)
                            }
                            Text(mode.rawValue).font(.system(size: 12.5, weight: current ? .semibold : .regular))
                        }
                        .foregroundStyle(current ? EditionInk.text : EditionInk.soft)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(DarkroomPressStyle(scale: 0.97))
                .accessibilityLabel(mode.rawValue)
                .accessibilityAddTraits(current ? .isSelected : [])
            }
        }
        .animation(reduced ? nil : .easeInOut(duration: 0.18), value: appearance)
        .accessibilityElement(children: .contain).accessibilityLabel("外观")
        .accessibilityIdentifier("library-appearance")
    }

    private var libraryAccess: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    line("照片图库", symbol: "photo.on.rectangle")
                    Text(status).font(.system(size: 12.5)).foregroundStyle(EditionInk.soft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                switch photos.authorization {
                case .notDetermined:
                    Button(photos.requestingAccess ? "等待授权" : "连接图库") { Task { await photos.connect(using: library) } }
                        .disabled(photos.requestingAccess).accessibilityIdentifier("settings-connect")
                case .limited, .denied:
                    Button("管理权限") { JourneyPhotoAccess.openSettings(openURL) }
                case .authorized:
                    if !photos.isIndexing && photos.progress.unavailable == 0 {
                        Button("重新检查") { Task { await photos.refresh(using: library) } }
                    }
                default: EmptyView()
                }
            }
            if photos.isIndexing {
                ProgressView(value: photos.progress.fraction).tint(EditionInk.vermilion)
                    .accessibilityLabel("整理照片")
            }
            if connected && photos.progress.unavailable > 0 && !photos.isIndexing {
                Button("重试读取 \(photos.progress.unavailable) 张照片", systemImage: "arrow.clockwise") {
                    Task { await photos.refresh(using: library) }
                }
            }
        }
        .buttonStyle(EditionButton(small: true))
    }

    private var archive: some View {
        let albumName = photos.archiveAlbums.first(where: { $0.id == photos.archiveAlbumID })?.title
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                line("自动归档", symbol: "tray.and.arrow.down")
                Spacer()
                Menu {
                    Button("关闭") { Task { await photos.selectArchiveAlbum("", using: library) } }
                    ForEach(photos.archiveAlbums) { album in
                        Button(album.title) { Task { await photos.selectArchiveAlbum(album.id, using: library) } }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(photos.archiveAlbumID.isEmpty ? "关闭" : (albumName ?? "相册不可用")).lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                    }
                    .font(EditionMetrics.label).padding(.horizontal, 12).frame(height: 30)
                    .background(EditionInk.mount, in: Capsule())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .frame(maxWidth: 217, alignment: .trailing)
                .accessibilityIdentifier("archive-source-album").accessibilityLabel("归档相册")
                .accessibilityValue(photos.archiveAlbumID.isEmpty ? "关闭" : (albumName ?? "相册不可用"))
            }
            Text("将所选相册中识别出的旅途原件存到这台 Mac，可能需要从 iCloud 下载。")
                .font(.system(size: 12.5)).foregroundStyle(EditionInk.soft).fixedSize(horizontal: false, vertical: true)
            if photos.isArchiving { ProgressView("正在归档原件") }
            if photos.archivedCount > 0 { Text("已归档 \(photos.archivedCount) 张").font(.callout) }
            if photos.unsupportedCount > 0 { Text("\(photos.unsupportedCount) 张无法归档").font(.callout) }
            if photos.retryCount > 0 || photos.archiveLoadFailed {
                Button("重试归档", systemImage: "arrow.clockwise") { Task { await photos.refresh(using: library) } }
                    .buttonStyle(EditionButton(small: true))
            }
        }
    }

    private var reminder: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                EditionChoices(title: "提醒频率", options: MemoryFrequency.allCases.map {
                    DarkroomSegmentOption(value: $0, title: $0.title)
                }, selection: Binding(get: { memory.frequency }, set: { memory.setFrequency($0, library: library) }),
                    compact: true)
                Spacer()
                DatePicker("时间", selection: Binding(get: { memory.deliveryDate },
                    set: { memory.setDeliveryDate($0, library: library) }), displayedComponents: .hourAndMinute)
                    .labelsHidden().datePickerStyle(.field).accessibilityLabel("提醒时间")
            }
            if memory.authorization == .denied {
                Button("打开通知设置", systemImage: "gearshape", action: notificationSettings)
                    .buttonStyle(EditionButton(small: true))
            } else if let next = memory.upcoming.first, let date = memory.fireDate(for: next) {
                LabeledContent("下次提醒") { Text(date, format: .dateTime.month().day().hour().minute()) }
                    .font(.callout).foregroundStyle(EditionInk.soft)
            }
        }
    }
}

/// The three proofs share the exact same print, so only the paper changes.
private struct EditionProof: View {
    let mode: JourneyAppearance
    var body: some View {
        ZStack {
            if mode != .dark { proof(dark: false) }
            if mode != .light {
                proof(dark: true).mask {
                    HStack(spacing: 0) {
                        if mode == .system { Color.clear }
                        Color.black
                    }
                }
            }
        }
    }

    private func proof(dark: Bool) -> some View {
        let ink = Color(white: dark ? 0.93 : 0.1)
        return VStack(spacing: 5) {
            HStack(spacing: 2) {
                ForEach(0..<3) { _ in Circle().fill(ink.opacity(0.35)).frame(width: 3, height: 3) }
                Spacer()
                SunImprint().fill(EditionInk.vermilion).frame(width: 9, height: 9)
            }
            HStack(alignment: .center, spacing: 9) {
                ForEach(JourneyPostcard.allCases) { card in
                    JourneyImage(source: JourneyPhoto.exampleURL(card.photo).map(JourneyImageSource.file), limit: 112)
                        .frame(height: 37)
                        .clipShape(.rect(cornerRadius: 2))
                        .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
                }
            }
            HStack(spacing: 9) {
                ForEach(0..<3) { _ in
                    Capsule().fill(ink.opacity(0.52)).frame(height: 2).padding(.trailing, 8)
                }
            }
        }
        .padding(.horizontal, 11).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: dark ? 0.16 : 0.935))
    }
}
#endif
