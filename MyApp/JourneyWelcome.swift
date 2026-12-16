import Photos
import SwiftUI

/// One place to resolve the first screen. An import is usable while Photos is still scanning.
enum JourneyArrival: Equatable {
    case welcome, requesting, denied, restricted, limited, empty, noGroups, unreadable, scanning
    case pending(Int)

    static func resolve(access: PHAuthorizationStatus, pending: Int, indexing: Bool,
                        scanned: Int?, unreadable: Bool) -> Self {
        if pending > 0 { return .pending(pending) }
        if indexing { return .scanning }
        if unreadable { return .unreadable }
        switch access {
        case .notDetermined: return .welcome
        case .denied: return .denied
        case .restricted: return .restricted
        case .limited: return .limited
        case .authorized: return scanned == 0 ? .empty : .noGroups
        @unknown default: return .restricted
        }
    }

    var title: String {
        switch self {
        case .welcome: "回到照片里，再走一遍"
        case .requesting: "等待照片访问许可"
        case .denied, .restricted: "从几张照片开始"
        case .limited: "还没找到旅程"
        case .empty: "图库里还没有照片"
        case .noGroups: "还没找到成组的照片"
        case .unreadable: "部分照片暂时无法读取"
        case .scanning: "正在寻找旅程"
        case .pending: "把照片串成一趟旅程"
        }
    }

    var message: String {
        switch self {
        case .welcome: "通过 Mac「照片」在本机整理，不改动原图库。iCloud 照片可能需要下载。"
        case .requesting: "请在系统弹窗中选择允许访问的照片。授权后会自动开始整理。"
        case .denied: "图库访问已关闭。你可以单独导入几张照片。"
        case .restricted: "这台 Mac 限制了图库访问，可以从文件导入。"
        case .limited: "目前只能查看部分照片。可以增加授权范围，或自己选几张。"
        case .empty: "如果刚开启 iCloud 照片，请等「照片」同步后重新检查。也可以直接从文件导入。"
        case .noGroups: "点「导入照片」自己选片，再从「待归类」建立旅途。一张也可以。"
        case .unreadable: "请确认网络已连接，并在「照片」中打开所需的 iCloud 原件，然后重试。"
        case .scanning: "找到的旅程会陆续出现在这里。"
        case .pending(let count): "\(count) 张照片已保存在本机。挑出想一起回看的，给它们起个名字。"
        }
    }
}

/// Shared by the empty library and the optional guide for returning visitors.
struct JourneyLanding<Trailing: View, Actions: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entered = false
    @State private var hover: JourneyPostcard?
    let state: JourneyArrival
    let tour: (JourneyTourPage) -> Void
    var openAlbum: ((JourneyAlbum) -> Void)? = nil
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let compact = size.width < 610
            let short = size.height < 550
            let intro = state == .welcome
            let twoLines = intro && (!short || compact)
            let textSize = min(twoLines ? 90 : 61, max(28, min(size.width * (twoLines ? 0.115 : 0.071),
                                                                  size.height * (twoLines ? 0.095 : 0.091))))
            let show = entered || reduceMotion
            ZStack {
                Darkroom.theater
                JourneyContours()
                if size.width > 795 && size.height > 505 && intro {
                    let diameter = min(115, size.width * 0.082, size.height * 0.14)
                    JourneyCompass(bearing: hover.map { 180 - Double($0.rawValue + 1) * 39 } ?? 30)
                        .frame(width: diameter, height: diameter)
                        .position(x: size.width * 0.157, y: size.height * 0.242)
                }
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            JourneyWordmark()
                            Spacer(minLength: 0)
                            trailing()
                        }
                        .padding(.horizontal, compact ? 18 : min(size.width * 0.045, 68))
                        .padding(.top, short ? 12 : min(size.height * 0.039, 38))
                        .frame(maxWidth: 1620)

                        Spacer(minLength: short ? 14 : 25)
                        VStack(spacing: short ? 10 : 14) {
                            Text(twoLines ? "回到照片里\n再走一遍" : state.title)
                                .font(.system(size: textSize, weight: .regular))
                                .tracking(-textSize * 0.034)
                                .lineLimit(2)
                                .minimumScaleFactor(0.72)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityLabel(state.title)
                                .accessibilityAddTraits(.isHeader)
                                .offset(y: show ? 0 : 11)
                                .opacity(show ? 1 : 0)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.42), value: entered)
                            if !intro {
                                Text(state.message)
                                    .font(Darkroom.font(15))
                                    .foregroundStyle(.white.opacity(0.80))
                                    .lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: 520)
                            }
                        }
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)

                        actions()
                            .padding(.horizontal, compact ? 12 : 24)
                            .padding(.top, short ? 16 : min(32, size.height * 0.038))
                        Spacer(minLength: short ? 24 : 36)

                        if let openAlbum, state != .scanning {
                            JourneyAlbumCards(gap: 14, onOpen: openAlbum)
                                .frame(maxWidth: 430)
                                .frame(height: min(282, max(186, size.width * 0.55)))
                                .padding(.horizontal, 20)
                                .padding(.bottom, 28)
                        } else {
                            JourneyPostcards(hover: $hover, select: tour)
                                .frame(height: max(163, min(size.height * (intro ? 0.48 : 0.42),
                                                            size.width * (compact ? 0.50 : 0.45), 690)))
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.never)
            }
            .clipped()
            .foregroundStyle(.white)
        }
        .onAppear { entered = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journey-start")
    }
}

struct JourneyWelcome: View {
    let state: JourneyArrival
    let progress: JourneyScanProgress
    let canPreview: Bool
    let isImporting: Bool
    let connect: () -> Void
    let choose: () -> Void
    let review: () -> Void
    let settings: () -> Void
    let retry: () -> Void
    let preview: () -> Void
    let tour: (JourneyTourPage) -> Void
    let openAlbum: ((JourneyAlbum) -> Void)?

    var body: some View {
        JourneyLanding(state: state, tour: tour, openAlbum: openAlbum) {
            Button { tour(.journeys) } label: {
                ViewThatFits(in: .horizontal) {
                    Label("功能介绍", systemImage: "play.circle").fixedSize()
                    Image(systemName: "play.circle").font(.system(size: 20))
                }
                .frame(minWidth: 32, minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(DarkroomPressStyle())
            .help("看看旅程、入画、重逢和专辑")
            .accessibilityLabel("功能介绍")
            .accessibilityIdentifier("welcome-tour")
            if canPreview && (state == .welcome || state == .denied || state == .restricted) {
                Button(action: preview) {
                    HStack(spacing: 6) {
                        Text("先看示例")
                        Image(systemName: "arrow.up.right").font(.caption.bold()).accessibilityHidden(true)
                    }
                    .fixedSize()
                }
                .buttonStyle(JourneyWelcomeActionStyle(secondary: true))
                .disabled(isImporting)
                .accessibilityIdentifier("home-examples")
            }
        } actions: {
            VStack(spacing: 14) {
                if state == .welcome {
                    Text(state.message).foregroundStyle(.white.opacity(0.8)).font(.callout)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
                if state == .scanning {
                    if let fraction = progress.fraction {
                        ProgressView(value: fraction)
                            .frame(maxWidth: 310)
                            .tint(Darkroom.amberSolid)
                            .accessibilityLabel("正在识别旅程")
                            .accessibilityValue("已检查 \(progress.completed) 组，共 \(progress.total) 组")
                        Text("已检查 \(progress.completed) / \(progress.total) 组")
                            .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    } else {
                        ProgressView("正在读取照片信息").controlSize(.small)
                    }
                }
                if isImporting {
                    ProgressView("正在导入照片").controlSize(.small)
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { actions }.fixedSize()
                        VStack(spacing: 10) { actions }
                    }
                }
            }
        }
    }

    @ViewBuilder private var actions: some View {
        switch state {
        case .welcome:
            primary("连接照片图库", "photo.on.rectangle", connect)
                .help("授权后在本机识别旅程，iCloud 照片可能需要下载。不会改动系统图库。")
                .accessibilityHint(state.message)
                .accessibilityIdentifier("home-connect-photos")
            secondaryImport
        case .requesting:
            ProgressView().controlSize(.small)
        case .pending:
            primary("挑选照片", "rectangle.stack.badge.plus", review)
            secondaryImport
        case .unreadable:
            primary("重试", "arrow.clockwise", retry)
            secondaryImport
        default:
            primary("导入照片", "plus", choose)
            if state == .empty || state == .noGroups {
                Button("重新检查", systemImage: "arrow.clockwise", action: retry)
                    .buttonStyle(JourneyWelcomeActionStyle(secondary: true, prominent: true))
            }
            if state == .limited || state == .denied {
                Button("照片权限设置", systemImage: "gearshape", action: settings)
                    .buttonStyle(JourneyWelcomeActionStyle(secondary: true, prominent: true))
            }
        }
    }

    private var secondaryImport: some View {
        Button("导入照片", systemImage: "plus", action: choose)
            .buttonStyle(JourneyWelcomeActionStyle(secondary: true, prominent: true))
            .help("从文件或系统照片中选取，无需开放整个图库（⌘I）")
    }

    private func primary(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .buttonStyle(JourneyWelcomeActionStyle(prominent: true))
    }
}
