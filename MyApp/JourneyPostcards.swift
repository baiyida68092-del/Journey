import SwiftUI

extension Darkroom {
    static let theater = Color(red: 0.018, green: 0.019, blue: 0.024)
    static let sunrise = LinearGradient(
        stops: [.init(color: Color(red: 1, green: 0.46, blue: 0.23), location: 0),
                .init(color: Color(red: 1, green: 0.79, blue: 0.59), location: 0.46),
                .init(color: Color(red: 1, green: 0.98, blue: 0.94), location: 0.92)],
        startPoint: .bottomLeading, endPoint: .topTrailing
    )
}

/// Static contour lines. Only the photographs move, so an idle page needs no frame timer.
struct JourneyContours: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Canvas { context, size in
            guard !reduceTransparency else { return }
            let w = size.width, h = size.height
            let count = w < 610 ? 18 : 29
            for i in 0..<count {
                let t = CGFloat(i) / CGFloat(count - 1)
                var line = Path()
                line.move(to: CGPoint(x: -w * 0.06, y: h * (-0.32 + t * t * 0.71)))
                line.addCurve(to: CGPoint(x: w * 1.03, y: h * (0.045 + 0.31 * t)),
                              control1: CGPoint(x: w * (0.42 - 0.31 * t), y: h * (0.08 + 1.74 * t * t)),
                              control2: CGPoint(x: w * (0.74 - 0.23 * t), y: h * (-0.19 + 0.53 * t)))
                context.stroke(line, with: .color(.white.opacity(0.16)), lineWidth: 0.65)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct JourneyWordmark: View {
    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                ForEach(0..<3) { i in
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .fill(i == 2 ? AnyShapeStyle(Darkroom.sunrise) : AnyShapeStyle(Darkroom.theater))
                        .overlay(RoundedRectangle(cornerRadius: 3.5).strokeBorder(.white.opacity(0.88), lineWidth: 1.2))
                        .frame(width: 13, height: 19)
                        .rotationEffect(.degrees(Double(i - 1) * 16))
                        .offset(x: CGFloat(i - 1) * 5)
                }
            }
            .frame(width: 27, height: 24)
            .accessibilityHidden(true)
            Text("Journey").font(.system(size: 21, weight: .semibold)).tracking(-0.75)
        }
        .foregroundStyle(.white)
        .fixedSize()
    }
}

/// A small compass rose sets the bearing as the photographs open.
struct JourneyCompass: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let bearing: Double
    @State private var ready = false

    var body: some View {
        GeometryReader { proxy in
            let d = proxy.size.width
            ZStack {
                Circle().fill(Darkroom.theater.opacity(0.74))
                Canvas { context, _ in
                    context.translateBy(x: d / 2, y: d / 2)
                    for i in 0..<56 {
                        if i != 0 && i != 1 && i != 55 {
                            let long = i.isMultiple(of: 7)
                            var tick = Path()
                            tick.move(to: CGPoint(x: 0, y: -d * 0.484))
                            tick.addLine(to: CGPoint(x: 0, y: -d * (long ? 0.393 : 0.446)))
                            context.stroke(tick, with: .color(.white.opacity(long ? 0.86 : 0.49)), lineWidth: long ? 1.3 : 0.8)
                        }
                        context.rotate(by: .degrees(360 / 56))
                    }
                    context.draw(Text("N").font(.system(size: d * 0.13, weight: .medium)), at: CGPoint(x: 0, y: -d * 0.445))
                }
                Canvas { context, _ in
                    context.translateBy(x: d / 2, y: d / 2)
                    for c in [Color(red: 1, green: 0.49, blue: 0.24), Color.white] {
                        var needle = Path()
                        needle.move(to: CGPoint(x: 0, y: -d * 0.35))
                        needle.addLine(to: CGPoint(x: -d * 0.064, y: 0))
                        needle.addLine(to: CGPoint(x: d * 0.064, y: 0))
                        needle.closeSubpath()
                        context.fill(needle, with: .color(c))
                        context.rotate(by: .degrees(180))
                    }
                    context.fill(Path(ellipseIn: CGRect(x: -2, y: -2, width: 4, height: 4)), with: .color(.black))
                }
                .rotationEffect(.degrees(reduceMotion ? 31 : (ready ? bearing : -74)))
                .animation(reduceMotion ? nil : .spring(duration: 0.8, bounce: 0.26), value: ready)
                .animation(reduceMotion ? nil : .spring(duration: 0.48, bounce: 0.2), value: bearing)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .onAppear { ready = true }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

enum JourneyPostcard: Int, Identifiable, CaseIterable {
    case ridge = -1, road, evening
    var id: Self { self }
    var page: JourneyTourPage {
        switch self {
        case .ridge: .space
        case .road: .journeys
        case .evening: .reunion
        }
    }
    var name: String {
        switch self {
        case .ridge: "入画"
        case .road: "旅程"
        case .evening: "重逢"
        }
    }
    var photo: String {
        switch self {
        case .ridge: "27586826"
        case .road: "34456842"
        case .evening: "6547831"
        }
    }
    var sky: [Color] {
        switch self {
        case .ridge: [Color(red: 0.77, green: 0.98, blue: 1), Color(red: 0.21, green: 0.78, blue: 1)]
        case .road: [Color(red: 1, green: 0.99, blue: 0.95), Color(red: 1, green: 0.54, blue: 0.26)]
        case .evening: [Color(red: 0.21, green: 0.44, blue: 1), Color(red: 0.88, green: 0.44, blue: 0.78)]
        }
    }
}

/// A full-bleed print with a tinted sky. No baked-in text or extra thumbnail decodes.
struct JourneyColorPrint: View {
    let photo: String
    let sky: [Color]
    var lifted = false
    var alignment: Alignment = .center

    var body: some View {
        ZStack {
            LinearGradient(colors: sky, startPoint: .topLeading, endPoint: .trailing)
            JourneyImage(source: JourneyPhoto.exampleURL(photo).map(JourneyImageSource.file), limit: 1080, alignment: alignment)
                .scaleEffect(lifted ? 1.045 : 1)
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0.12),
                                           .init(color: .white.opacity(0.58), location: 0.29),
                                           .init(color: .white, location: 0.50)],
                                   startPoint: .top, endPoint: .bottom)
                }
        }
    }
}

struct JourneyPostcards: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var open = false
    @Binding var hover: JourneyPostcard?
    let select: ((JourneyTourPage) -> Void)?

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let compact = size.width < 610
            let w = max(1, min(size.width * (compact ? 0.364 : 0.331), size.height * 1.18, 525))
            let h = max(1, min(size.height * 1.20, w * 1.42))
            let top = max(0, size.height - h)
            let fan: CGFloat = open || reduceMotion ? 1 : 0
            ZStack {
                if !reduceTransparency {
                    ZStack {
                        ForEach(JourneyPostcard.allCases) { item in
                            let center = 0.5 + CGFloat(item.rawValue) * 0.26
                            RadialGradient(colors: [item.sky[1].opacity(hover == item ? 0.43 : 0.19), .clear],
                                           center: UnitPoint(x: center, y: 0.60), startRadius: 1, endRadius: w * 0.83)
                        }
                    }
                    .frame(height: max(1, 2.3 * w))
                    .position(x: size.width / 2, y: size.height * 0.49)
                    .allowsHitTesting(false)
                    .animation(reduceMotion ? nil : .journalGlide, value: hover)
                }
                ForEach(JourneyPostcard.allCases) { item in
                    let side = CGFloat(item.rawValue)
                    let offset = abs(side) * w * (compact ? 0.22 : 0.27)
                    let lift = hover == item
                    let spread = w * (compact ? 0.74 : 0.78)
                    let show = select != nil
                    let scale: CGFloat = lift && !reduceMotion ? 1.028 : 1
                    let tilt = Double(side) * (compact ? 11 : 16)
                    Button {
                        select?(item.page)
                    } label: {
                        card(item, width: w, height: h, interactive: show, lifted: lift)
                    }
                    .buttonStyle(DarkroomPressStyle(scale: 0.98))
                    .disabled(!show)
                    .accessibilityLabel("了解\(item.name)")
                    .accessibilityHint(item.page.title)
                    .accessibilityIdentifier("postcard-\(item.rawValue)")
                    .scaleEffect(scale)
                    .rotationEffect(.degrees(tilt * fan * (lift && !reduceMotion ? 0.87 : 1)))
                    .position(x: size.width / 2 + side * spread * fan,
                              y: top + h / 2 + offset * fan + (1 - fan) * h * 0.48
                                 - (lift && !reduceMotion ? min(17, w * 0.05) : 0))
                    .opacity(Double(fan))
                    .animation(reduceMotion ? nil : .spring(duration: 0.72, bounce: 0.12)
                        .delay(0.075 * (side + 1)), value: open)
                    .animation(reduceMotion ? nil : .journalGlide, value: lift)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .onAppear { open = true }
        .accessibilityHidden(select == nil)
        .allowsHitTesting(select != nil)
    }

    private func card(_ item: JourneyPostcard, width: CGFloat, height: CGFloat,
                      interactive: Bool, lifted: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: width * 0.115, style: .continuous)
        let ink: Color = item == .evening ? .white : Darkroom.theater
        let type = max(16, min(36, width * 0.086))
        return JourneyColorPrint(photo: item.photo, sky: item.sky, lifted: lifted && !reduceMotion,
                                 alignment: item == .evening ? .bottom : .center)
            .frame(width: width, height: height)
            .overlay(alignment: .topLeading) {
                HStack(spacing: 6) {
                    Text(item.name).font(.system(size: type, weight: .semibold))
                    if interactive {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: max(11, type * 0.51), weight: .medium))
                            .offset(x: lifted && !reduceMotion ? 2 : 0, y: lifted && !reduceMotion ? -2 : 0)
                    }
                }
                .foregroundStyle(ink)
                .padding(.leading, width * 0.086)
                .padding(.top, width * 0.065)
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(lifted ? 1 : 0.65), lineWidth: lifted ? 1.8 : 1) }
            .shadow(color: .black.opacity(0.40), radius: width * 0.052, y: 10)
            .contentShape(shape)
            .onHover { inside in
                if inside { hover = item } else if hover == item { hover = nil }
            }
            .help(item.page.title)
    }
}

/// Keep the primary action legible when an inactive window loses the system accent tint.
struct JourneyWelcomeActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var secondary = false
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Darkroom.font(prominent ? 15 : 14, .semibold))
            .foregroundStyle(secondary ? Color.white : Darkroom.theater)
            .padding(.horizontal, prominent ? 21 : 17)
            .frame(minHeight: prominent ? 46 : 38)
            .background {
                if secondary {
                    Capsule().fill(Darkroom.void)
                } else {
                    Capsule().fill(Darkroom.sunrise)
                }
            }
            .overlay(Capsule(style: .circular).strokeBorder(.white.opacity(secondary ? 0.28 : 0.55), lineWidth: 1))
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.58)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.965 : 1)
            .animation(reduceMotion ? nil : .journalSnap, value: configuration.isPressed)
    }
}

struct JourneyCloseButton: View {
    @Environment(\.dismiss) private var dismiss
    let label: String

    var body: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 32, height: 32)
                .foregroundStyle(.white)
                .background(.black.opacity(0.64), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.7))
        }
        .buttonStyle(DarkroomPressStyle())
        .keyboardShortcut(.cancelAction)
        .help(label)
        .accessibilityLabel(label)
    }
}
