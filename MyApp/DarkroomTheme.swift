import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Journey design tokens. Every color resolves to a Radix UI Colors step (see `Radix`),
/// and is named by its role in the Radix scale contract rather than by its hue.
enum Darkroom {
    // MARK: - Backgrounds (Radix 1–2)
    /// App background.
    static let void = Radix.Sand.s1
    /// Subtle background: cards, grouped regions, panels.
    static let surface = Radix.Sand.s2

    // MARK: - Component backgrounds (Radix 3–5)
    static let elevated = Radix.Sand.s3
    static let control = Radix.Sand.s4
    static let controlHover = Radix.Sand.s4
    static let selectedControl = Radix.Sand.s5
    static let panelFill = Radix.Sand.s2
    static let pillFill = Radix.Sand.s3
    /// Solid neutral tint for native controls.
    static let controlTint = Radix.Sand.s9

    // MARK: - Borders (Radix 6–8)
    static let hairline = Radix.Sand.s6
    static let hairlineStrong = Radix.Sand.s7
    static let specularTop = Radix.Sand.s7
    /// Every border and divider in the app is 0.5pt.
    static let hairlineWidth: CGFloat = 0.5

    // MARK: - Text (Radix 11–12)
    static let ink = Radix.Sand.s12
    static let inkSecondary = Radix.Sand.s11
    static let inkMuted = Radix.Sand.s11
    static let inkFaint = Radix.Sand.s11

    // MARK: - Accent (Radix amber)
    /// Accent text and glyphs (amber 11).
    static let amber = Radix.Amber.s11
    /// High-contrast accent text (amber 12).
    static let amberBright = Radix.Amber.s12
    /// Solid accent fill (amber 9). Pair with `amberInk`.
    static let amberSolid = Radix.Amber.s9
    /// Selected / tinted component background (amber 3).
    static let amberSoft = Radix.Amber.s3
    /// Accent border (amber 7).
    static let amberBorder = Radix.Amber.s7
    /// Foreground on amber 9; Radix amber requires dark text.
    static let amberInk = Radix.Sand.s1

    static let heartRed = Radix.Red.s9
    static let archiveGreen = Radix.Green.s11

    // MARK: - Cartography (sand ramp, amber for stops)
    static let atlasGround = Radix.Sand.s2
    static let atlasBuiltArea = Radix.Sand.s3
    static let atlasPark = Radix.Sand.s4
    static let atlasWater = Radix.Sand.s5
    static let atlasRoad = Radix.Sand.s8
    static let atlasAccent = Radix.Amber.s9

    // MARK: - Type scale
    /// Four sizes for page titles, section titles, body copy, and metadata.
    enum Typo {
        static let display: CGFloat = 34
        static let title: CGFloat = 17
        static let body: CGFloat = 15
        static let caption: CGFloat = 12
    }

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular, monospacedDigits: Bool = false) -> Font {
        let base = Font.system(size: size, weight: weight)
        return monospacedDigits ? base.monospacedDigit() : base
    }

    static func pageTitleFont() -> Font {
        .system(size: Typo.display, weight: .semibold)
    }

    static func sectionTitleFont() -> Font {
        .system(size: Typo.title, weight: .semibold)
    }

    static func cardTitleFont() -> Font {
        .system(size: Typo.body, weight: .semibold)
    }

    enum LibraryPage {
        static let maximumWidth: CGFloat = 1440
        static let topInset: CGFloat = 20

        static func gutter(for width: CGFloat) -> CGFloat {
            width >= 780 ? 36 : 20
        }
    }

    // MARK: - Radius
    /// Nested shapes stay concentric: inner radius = outer radius − inset.
    enum Radius {
        static let small: CGFloat = 8
        static let medium: CGFloat = 14
        static let large: CGFloat = 22
        static let showcase: CGFloat = 28

        static func concentric(outer: CGFloat, inset: CGFloat) -> CGFloat {
            max(0, outer - inset)
        }
    }

    // MARK: - Luminous Gemini + Liquid Glass Tokens
    /// Restrained optical tokens inspired by Gemini AI visual design & Apple Liquid Glass.
    /// Keeps photography as the hero while lending calm, non-stiff chromatic depth to surfaces and controls.
    enum Luminous {
        /// Subtle directional specular rim for elevated glass/dark surfaces.
        static var specularRim: LinearGradient {
            LinearGradient(
                colors: [
                    Radix.whiteA(5),
                    Radix.Mist.auraBlue.opacity(0.18),
                    Radix.whiteA(1),
                    Radix.Mist.auraViolet.opacity(0.14),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }

        /// Active pill / highlight rim with restrained iridescent shimmer.
        static var activePillRim: LinearGradient {
            LinearGradient(
                colors: [
                    Radix.Mist.auraWarm.opacity(0.75),
                    Radix.Mist.auraViolet.opacity(0.65),
                    Radix.Mist.auraBlue.opacity(0.68),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }

        /// Soft luminous active fill (used on selected filter pills / primary spatial action, never garish).
        static var activePillFill: LinearGradient {
            LinearGradient(
                colors: [
                    Radix.Mist.auraWarm.opacity(0.32),
                    Radix.Mist.auraViolet.opacity(0.28),
                    Radix.Mist.auraBlue.opacity(0.26),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }

        /// Calm cosmic sparkle gradient for spatial explosion / universe affordances.
        static var spatialSpectrum: LinearGradient {
            LinearGradient(
                colors: [
                    Radix.Mist.auraBlue,
                    Radix.Mist.auraViolet,
                    Radix.Mist.auraTeal,
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }

        /// Frosted dark vessel fill when native Liquid Glass is unavailable or needs extra contrast.
        static let vesselFill = Color(.sRGB, red: 0.115, green: 0.118, blue: 0.132, opacity: 0.72)
        static let softHairline = Radix.whiteA(2)
    }

    static let surfaceRadius: CGFloat = Radius.medium

    // MARK: - Photo color data

    /// Swatches extracted from a photo are content, not chrome, so they keep their own value.
    static func color(hex: String) -> Color {
        guard let rgb = parseHexRGB(hex) else { return inkSecondary }
        return Color(red: rgb.0 / 255.0, green: rgb.1 / 255.0, blue: rgb.2 / 255.0)
    }

    nonisolated static func parseHexRGB(_ hex: String) -> (Double, Double, Double)? {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF)
        let g = Double((value >> 8) & 0xFF)
        let b = Double(value & 0xFF)
        return (r, g, b)
    }

    static func copyToPasteboard(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}

// MARK: - Press feedback

struct DarkroomPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1.0)
            .animation(
                reduceMotion ? nil : (configuration.isPressed ? .easeOut(duration: 0.08) : .journalSnap),
                value: configuration.isPressed
            )
    }
}

// MARK: - System Controls

struct DarkroomCapsuleButton: View {
    enum Prominence {
        case subtle
        case standard
        case amberTint
        case amberSolid
    }

    let title: String
    var symbol: String? = nil
    var trailingSymbol: String? = nil
    var prominence: Prominence = .standard
    var isCompact = false
    let action: () -> Void

    var body: some View {
        #if os(macOS)
        button.buttonStyle(EditionButton(kind: prominence == .subtle ? .quiet : (prominence == .amberSolid ? .ink : .wash),
                                         small: isCompact))
        #else
        Group {
            switch prominence {
            case .subtle:
                button.buttonStyle(.borderless)
            case .standard:
                button.buttonStyle(.bordered)
            case .amberTint:
                button.buttonStyle(.bordered).tint(Darkroom.amber)
            case .amberSolid:
                button.buttonStyle(.borderedProminent)
                    .tint(Darkroom.amberSolid)
                    .foregroundStyle(Darkroom.amberInk)
            }
        }
        .controlSize(isCompact ? .small : .regular)
        #if os(iOS)
        .buttonBorderShape(.capsule)
        #endif
        #endif
    }

    private var button: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol {
                    Label(title, systemImage: symbol)
                } else {
                    Text(title)
                }
                if let trailingSymbol {
                    Image(systemName: trailingSymbol)
                        .imageScale(.small)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

struct DarkroomCircleButton: View {
    let symbol: String
    var label: String
    var isActive = false
    var activeTint: Color = Darkroom.amber
    var size: CGFloat = 32
    let action: () -> Void

    var body: some View {
        Button(label, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            #if os(macOS)
            .font(.system(size: size * 0.42, weight: .medium))
            .frame(width: size, height: size)
            .foregroundStyle(isActive ? activeTint : Color.primary)
            .buttonStyle(DarkroomPressStyle())
            .modifier(EditionGlass(interactive: true))
            #elseif os(iOS)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            #else
            .buttonStyle(.bordered)
            #endif
            .controlSize(size >= 36 ? .large : .regular)
            .tint(isActive ? activeTint : nil)
            .accessibilityAddTraits(isActive ? .isSelected : [])
            .help(label)
    }
}

struct DarkroomSegmentOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String

    var id: Value { value }
}

struct DarkroomSegmentedControl<Value: Hashable>: View {
    let title: String
    let options: [DarkroomSegmentOption<Value>]
    @Binding var selection: Value
    var compact = false

    var body: some View {
        #if os(macOS)
        EditionChoices(title: title, options: options, selection: $selection, compact: compact)
        #else
        Picker(title, selection: $selection) {
            ForEach(options) { option in
                Text(option.title).tag(option.value)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(compact ? .small : .regular)
        .fixedSize(horizontal: true, vertical: false)
        #endif
    }
}

// MARK: - Badges & Toasts

/// Photo overlay tag. Sits on photography, so it uses the Radix blackA scrim scale.
struct PhotoOverlayTag<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .font(Darkroom.font(Darkroom.Typo.caption, .medium, monospacedDigits: true))
            .foregroundStyle(Radix.whiteA(12))
            .padding(.horizontal, 6)
            .frame(height: 20)
            .background(Radix.blackA(8), in: .capsule)
    }
}

struct HDRStateTag: View {
    var text: String = "HDR"
    var isActive: Bool = true

    var body: some View {
        PhotoOverlayTag {
            Text(text)
                .foregroundStyle(isActive ? Darkroom.amber : Radix.whiteA(11))
        }
    }
}

struct SpatialCoverBadge: View {
    var body: some View {
        PhotoOverlayTag {
            Image(systemName: "cube.transparent")
                .accessibilityLabel("空间照片")
        }
    }
}

struct DarkroomToastOverlay: View {
    let message: String?

    var body: some View {
        if let message, !message.isEmpty {
            Text(message)
                .font(Darkroom.font(Darkroom.Typo.body, .medium))
                .foregroundStyle(Color.primary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .frame(minHeight: 40)
                #if os(macOS)
                .modifier(EditionGlass())
                #else
                .background(.regularMaterial, in: .capsule)
                #endif
                .padding(.horizontal)
                .transition(.opacity)
                .task(id: message) {
                    AccessibilityNotification.Announcement(message).post()
                }
        }
    }
}

/// Editorial date formatting helpers (immune to localized integer comma formatting like "2,026").
nonisolated enum EditorialDate {
    static func monthDay(_ iso: String) -> String {
        if iso == JourneyDay.undatedID { return JourneyDay.keepsakes }
        let parts = iso.split(separator: "-")
        guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]) else { return iso }
        return "\(m)月\(d)日"
    }

    static func yearMonth(year: Int, month: Int) -> String {
        "\(String(year))年\(month)月"
    }

    static func fullChinese(_ iso: String) -> String {
        if iso == JourneyDay.undatedID { return JourneyDay.keepsakes }
        let parts = iso.split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return iso }
        return "\(String(y))年\(m)月\(d)日"
    }

    static func weekdayShort(_ iso: String) -> String {
        guard let date = DayFormat.date(iso) else { return "" }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][calendar.component(.weekday, from: date) - 1]
    }

    static func fullWithWeekday(_ iso: String) -> String {
        let base = fullChinese(iso)
        let week = weekdayShort(iso)
        return week.isEmpty ? base : "\(base) \(week)"
    }

    static func outingRange(start: String, end: String) -> String {
        if start == end { return monthDay(start) }
        if start.prefix(7) == end.prefix(7), let endDay = Int(end.suffix(2)) {
            return "\(monthDay(start))–\(endDay)日"
        }
        return "\(monthDay(start))–\(monthDay(end))"
    }

    static func dotRange(start: String, end: String) -> String {
        func dotted(_ s: String) -> String { s.replacingOccurrences(of: "-", with: ".") }
        if start == end { return dotted(start) }
        if start.prefix(7) == end.prefix(7) {
            return "\(dotted(start))–\(end.suffix(2))"
        }
        if start.prefix(4) == end.prefix(4) {
            return "\(dotted(start))–\(dotted(end).dropFirst(5))"
        }
        return "\(dotted(start))–\(dotted(end))"
    }

    static func calendarMD(_ mmdd: String) -> String {
        let parts = mmdd.split(separator: "-")
        guard parts.count == 2, let m = Int(parts[0]), let d = Int(parts[1]) else { return mmdd }
        return "\(m)月\(d)日"
    }

    /// Day of month and month label used on photo cards: ("26", "12月").
    static func dayAndMonth(_ iso: String) -> (day: String, month: String) {
        let parts = iso.split(separator: "-")
        guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]) else { return (iso, "") }
        return ("\(d)", "\(m)月")
    }

    /// Joins non-empty fragments with a full-width comma instead of a middle dot.
    static func join(_ parts: [String?]) -> String {
        parts.compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "，")
    }
}

extension Journey {
    /// Region without the data-level " · " separator.
    var displayRegion: String {
        isSystemPhotoDay || region == "本地归档" ? "" : region.replacingOccurrences(of: " · ", with: " ")
    }

    /// Meaningful place name for a day, or nil for archive placeholders.
    nonisolated static func displayPlace(_ place: String) -> String? {
        let trimmed = place.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != "本机归档", trimmed != "本地归档",
              trimmed != "多个拍摄地点", trimmed != "拍摄地点", !trimmed.hasPrefix("拍摄地点 ") else { return nil }
        return trimmed
    }
}
