#if os(macOS)
import SwiftUI

// The same ink, paper and spacing are used above the shelf and in its sheets.
// Keep the underlying Button / Toggle semantics for keyboard and VoiceOver.
enum EditionMetrics {
    static let inset: CGFloat = 26
    static let corner: CGFloat = 12
    static let rule: CGFloat = 0.65
    static let tool: CGFloat = 32
    static let label = Font.system(size: 13, weight: .medium)
    static let heading = Font.system(size: 24, weight: .semibold)
}

struct EditionRule: View {
    var body: some View {
        Rectangle().fill(EditionInk.line).frame(height: EditionMetrics.rule).accessibilityHidden(true)
    }
}

struct EditionButton: ButtonStyle {
    enum Kind { case ink, wash, quiet, tool }
    var kind: Kind = .wash
    var small = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var over = false

    private var fill: Color {
        switch kind {
        case .ink: EditionInk.text
        case .wash: EditionInk.text.opacity(over ? 0.115 : 0.065)
        case .quiet, .tool: EditionInk.text.opacity(over ? 0.075 : 0)
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let icon = kind == .tool
        let height = icon ? EditionMetrics.tool : (small ? 30.0 : 37.0)
        configuration.label
            .font(icon ? .system(size: 15, weight: .medium) : .system(size: small ? 12.5 : 13.5, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(kind == .ink ? EditionInk.paper : EditionInk.text)
            .padding(.horizontal, icon ? 0 : (small ? 12 : 17))
            .frame(width: icon ? height : nil, height: height)
            .background(fill, in: Capsule())
            .overlay {
                if contrast == .increased, kind == .wash {
                    Capsule().strokeBorder(EditionInk.soft, lineWidth: 1)
                }
            }
            .contentShape(Capsule())
            .scaleEffect(reduced ? 1 : (pressed ? 0.955 : over && kind == .ink ? 1.025 : 1))
            .opacity(enabled ? (pressed ? 0.72 : 1) : 0.45)
            .onHover { over = $0 && enabled }
            .animation(reduced ? nil : .easeOut(duration: 0.15), value: over)
            .animation(reduced ? nil : .journalSnap, value: pressed)
    }
}

struct EditionSwitch: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 14) {
                configuration.label
                Spacer(minLength: 12)
                Capsule()
                    .fill(configuration.isOn ? EditionInk.text : EditionInk.soft.opacity(0.32))
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? EditionInk.paper : .white)
                            .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
                            .padding(3)
                    }
                    .frame(width: 36, height: 21)
                    .animation(reduced ? nil : .journalSnap, value: configuration.isOn)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
    }
}

struct EditionChoices<Value: Hashable>: View {
    let title: String
    let options: [DarkroomSegmentOption<Value>]
    @Binding var selection: Value
    var compact = false
    @Namespace private var slider
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        HStack(spacing: 1) {
            ForEach(options) { option in
                let selected = option.value == selection
                Button {
                    withAnimation(reduced ? nil : .journalSnap) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(.system(size: compact ? 12 : 13, weight: .medium))
                        .foregroundStyle(selected ? EditionInk.paper : EditionInk.text)
                        .padding(.horizontal, compact ? 11 : 14)
                        .frame(height: compact ? 26 : 30)
                        .background {
                            if selected {
                                Capsule().fill(EditionInk.text).matchedGeometryEffect(id: "active", in: slider)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(DarkroomPressStyle())
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3).background(EditionInk.mount, in: Capsule())
        .fixedSize()
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

/// Optical surfaces are reserved for controls that actually float over an image.
struct EditionGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduced
    var interactive = false

    func body(content: Content) -> some View {
        if opaque || contrast == .increased {
            content.background(EditionInk.paper, in: Capsule())
                .overlay { Capsule().strokeBorder(EditionInk.soft, lineWidth: 0.8).allowsHitTesting(false) }
        } else {
            content.glassEffect(.regular.interactive(interactive && !reduced), in: .capsule)
        }
    }
}

private struct EditionTabStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed && !selected ? 0.76 : 1)
    }
}

struct EditionNavigation: View {
    @Binding var selection: LibrarySection
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hovered: LibrarySection?

    var body: some View {
        HStack(spacing: 3) {
            ForEach(LibrarySection.allCases) { tab in
                let active = selection == tab
                Button { if !active { selection = tab } } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 13.5, weight: active ? .semibold : .medium))
                        .foregroundStyle(active || hovered == tab ? EditionInk.text : EditionInk.soft)
                        .frame(width: 60, height: 34)
                        .overlay(alignment: .leading) {
                            if active {
                                Circle().fill(EditionInk.vermilion).frame(width: 5, height: 5)
                                    .padding(.leading, 5).accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(EditionTabStyle(selected: active))
                .onHover { if $0 { hovered = tab } else if hovered == tab { hovered = nil } }
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("library-tab-\(tab.shortcutKey.character)")
                .help("\(tab.rawValue) (⌘\(String(tab.shortcutKey.character)))")
            }
        }
        .fixedSize()
        .animation(reduced ? nil : .easeOut(duration: 0.15), value: hovered)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("资料库")
        .accessibilityIdentifier("library-tab-bar")
    }
}

struct EditionWritingSheet<Content: View>: View {
    let heading: String
    var enabled = true
    var note = false
    let save: () -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(heading).font(.system(size: 20, weight: .semibold)).accessibilityAddTraits(.isHeader)
            content().tint(EditionInk.vermilion)
            HStack(spacing: 4) {
                Spacer()
                Button("取消") { dismiss() }.buttonStyle(EditionButton(kind: .quiet)).keyboardShortcut(.cancelAction)
                Button("保存", action: save)
                    .buttonStyle(EditionButton(kind: .ink))
                    .keyboardShortcut(.return, modifiers: note ? .command : [])
                    .disabled(!enabled)
            }
        }
        .padding(EditionMetrics.inset).frame(width: 436)
        .foregroundStyle(EditionInk.text)
        .background(EditionInk.paper.ignoresSafeArea())
    }
}
#endif
