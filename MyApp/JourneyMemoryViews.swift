import Photos
import SwiftUI
import UserNotifications
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum JourneyPhotoAccess {
    static func openSettings(_ openURL: OpenURLAction) {
        #if os(macOS)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
            openURL(url)
        }
        #else
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        #endif
    }
}

struct JourneySettingsView: View {
    #if os(macOS)
    @AppStorage(JourneyAppearance.key) private var appearance: JourneyAppearance = .light
    #endif
    @AppStorage("journey.home.reunionEnabled") private var reunionEnabled = true
    @Environment(JourneyLibrary.self) private var library
    @Environment(MemoryCenter.self) private var memory
    @Environment(SystemPhotoLibrary.self) private var photos
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    #if os(macOS)
    var body: some View {
        EditionSettings(appearance: $appearance, reunion: $reunionEnabled,
                        notificationSettings: openNotificationSettings)
    }
    #else
    var body: some View {
        NavigationStack {
            Form {
                Section("照片图库") {
                    switch photos.authorization {
                    case .authorized:
                        if photos.isIndexing {
                            ProgressView(value: photos.progress.fraction) { Text("正在整理照片") }
                            Text("可以点「完成」返回，整理会继续。").font(.callout).foregroundStyle(.secondary)
                        } else {
                            LabeledContent("系统照片", value: "已连接")
                            if let count = photos.scannedCount {
                                LabeledContent("已检查", value: "\(count) 张照片")
                            }
                        }
                    case .limited:
                        Text("仅能整理你已允许访问的照片。可在系统设置中调整范围。").font(.callout)
                        Button("管理照片权限", systemImage: "photo.on.rectangle") {
                            JourneyPhotoAccess.openSettings(openURL)
                        }
                    case .notDetermined:
                        Button("连接照片图库", systemImage: "photo.on.rectangle") {
                            Task { await photos.connect(using: library) }
                        }
                        .disabled(photos.requestingAccess)
                        Text(photos.requestingAccess ? "请在系统弹窗中选择允许访问的范围。" : "通过系统「照片」读取 iCloud 照片，原图库保持不变。")
                            .font(.callout).foregroundStyle(.secondary)
                    case .restricted:
                        Text("这台设备限制了图库访问")
                    case .denied:
                        Button("打开照片权限设置", systemImage: "gearshape") { JourneyPhotoAccess.openSettings(openURL) }
                    @unknown default:
                        Text("照片图库不可用")
                    }
                }

                if photos.progress.unavailable > 0 && !photos.isIndexing {
                    Button("重试读取 \(photos.progress.unavailable) 张照片", systemImage: "arrow.clockwise") {
                        Task { await photos.refresh(using: library) }
                    }
                }

                if photos.authorization == .authorized || photos.authorization == .limited {
                    Section("自动归档") {
                        Text("可选。开启后会将指定相册中识别出的旅途原件保存到这台 Mac，可能需要从 iCloud 下载。")
                            .font(.callout).foregroundStyle(.secondary)
                        Picker("归档相册", selection: Binding(
                            get: { photos.archiveAlbumID },
                            set: { id in Task { await photos.selectArchiveAlbum(id, using: library) } }
                        )) {
                            Text("关闭").tag("")
                            if !photos.archiveAlbumID.isEmpty,
                               !photos.archiveAlbums.contains(where: { $0.id == photos.archiveAlbumID }) {
                                Text("相册不可用").tag(photos.archiveAlbumID)
                            }
                            ForEach(photos.archiveAlbums) { album in
                                Text(album.title).tag(album.id)
                            }
                        }
                        .accessibilityIdentifier("archive-source-album")

                        if photos.isArchiving {
                            ProgressView("正在归档原件")
                        }
                        if photos.archivedCount > 0 {
                            LabeledContent("已归档原件", value: "\(photos.archivedCount) 张")
                        }
                        if photos.retryCount > 0 || photos.archiveLoadFailed {
                            Button("重试归档", systemImage: "arrow.clockwise") {
                                Task { await photos.refresh(using: library) }
                            }
                        }
                        if photos.unsupportedCount > 0 {
                            LabeledContent("无法归档", value: "\(photos.unsupportedCount) 张")
                        }
                    }
                }

                Section("主页") {
                    Toggle("显示重逢", isOn: $reunionEnabled)
                        .help("对照不同旅程里，在同一带拍下的两张照片")
                        .accessibilityIdentifier("home-reunion-enabled")
                }

                Section("回忆提醒") {
                    Toggle("发送通知", isOn: Binding(
                        get: { memory.isEnabled },
                        set: { memory.setEnabled($0, library: library) }
                    ))
                    .accessibilityIdentifier("memory-notifications-toggle")

                    if memory.isEnabled {
                        Picker("频率", selection: Binding(
                            get: { memory.frequency },
                            set: { memory.setFrequency($0, library: library) }
                        )) {
                            ForEach(MemoryFrequency.allCases) { frequency in
                                Text(frequency.title).tag(frequency)
                            }
                        }
                        DatePicker("时间", selection: Binding(
                            get: { memory.deliveryDate },
                            set: { memory.setDeliveryDate($0, library: library) }
                        ), displayedComponents: .hourAndMinute)

                        if memory.authorization == .denied {
                            Button("打开通知设置", systemImage: "gearshape") { openNotificationSettings() }
                        } else if let next = memory.upcoming.first, let date = memory.fireDate(for: next) {
                            LabeledContent("下次提醒") {
                                Text(date, format: .dateTime.month().day().hour().minute())
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("设置")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    #endif

    private func openNotificationSettings() {
        #if os(macOS)
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            openURL(url)
        }
        #else
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
        #endif
    }
}

struct JourneyMemoryCard: View {
    @Environment(JourneyLibrary.self) private var library

    let memory: MemoryItem
    let compact: Bool
    let onOpen: () -> Void

    var body: some View {
        let journey = library.journey(for: memory.journeyID)
        let photo = journey.flatMap {
            $0.photos.first { $0.id == memory.photoID } ?? library.coverPhoto(for: $0)
        }

        Button(action: onOpen) {
            MemoryCardSurface(
                title: memory.title,
                subtitle: journey.map { library.title(for: $0) },
                source: photo?.imageSource(archiveFolder: library.archiveFolder),
                recipe: photo.map { library.recipe(for: $0.id) } ?? .default,
                inset: compact ? 12 : 16
            )
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(DarkroomPressStyle(scale: 0.985))
        .accessibilityIdentifier("memory-feature")
    }
}

private struct MemoryCardSurface: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var lightOrigin = UnitPoint.center
    @State private var isReflecting = false

    let title: String
    let subtitle: String?
    let source: JourneyImageSource?
    let recipe: PhotoRecipe
    let inset: CGFloat

    private let outline = RoundedRectangle(cornerRadius: Darkroom.Radius.medium)
    private var supportsReflection: Bool { source != nil && !reduceMotion && !reduceTransparency }
    private var showsReflection: Bool { supportsReflection && isReflecting }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomLeading) {
                Darkroom.elevated
                if let source {
                    JourneyImage(source: source, limit: 760, recipe: recipe)
                        .scaleEffect(showsReflection ? 1.025 : 1)
                        .offset(
                            x: showsReflection ? (0.5 - lightOrigin.x) * 3 : 0,
                            y: showsReflection ? (0.5 - lightOrigin.y) * 3 : 0
                        )
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black.opacity(0.16), location: 0.22),
                        .init(color: .black.opacity(0.65), location: 0.62),
                        .init(color: .black.opacity(0.86), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                    .frame(height: min(120, geometry.size.height))
                }
                caption
            }
            .clipShape(outline)
            .overlay {
                if supportsReflection {
                    outline.strokeBorder(
                        RadialGradient(
                            colors: [Radix.whiteA(9), Radix.whiteA(3), .clear],
                            center: lightOrigin, startRadius: 4, endRadius: 110
                        ),
                        lineWidth: Darkroom.hairlineWidth
                    )
                    .opacity(showsReflection ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .contentShape(outline)
            .onContinuousHover { phase in
                updateReflection(phase, size: geometry.size)
            }
            .onChange(of: supportsReflection) {
                if !supportsReflection { isReflecting = false }
            }
        }
    }

    private var caption: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                if subtitle != nil {
                    Text(title)
                        .font(Darkroom.font(Darkroom.Typo.caption, .medium))
                        .foregroundStyle(Radix.whiteA(10))
                        .lineLimit(1)
                }
                Text(subtitle ?? title)
                    .font(Darkroom.sectionTitleFont())
                    .foregroundStyle(Darkroom.ink)
                    .lineLimit(2)
            }
            Spacer(minLength: 2)
            Image(systemName: "chevron.forward")
                .font(Darkroom.font(Darkroom.Typo.caption, .semibold))
                .foregroundStyle(Darkroom.ink)
                .accessibilityHidden(true)
        }
        .padding(inset)
    }

    private func updateReflection(_ phase: HoverPhase, size: CGSize) {
        guard supportsReflection, size.width > 0, size.height > 0 else { return }
        switch phase {
        case .active(let point):
            lightOrigin = UnitPoint(
                x: min(1, max(0, point.x / size.width)),
                y: min(1, max(0, point.y / size.height))
            )
            if !isReflecting {
                withAnimation(.easeOut(duration: 0.16)) { isReflecting = true }
            }
        case .ended:
            withAnimation(.journalGlide) { isReflecting = false }
        }
    }
}
