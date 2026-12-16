import CoreLocation
import SwiftUI

struct JourneyEditorialHero: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let title: String
    let region: String
    let date: String
    let openingLine: String?
    let coordinates: [CLLocationCoordinate2D]
    let inset: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !date.isEmpty || !region.isEmpty {
                metadata
            }
            Text(title)
                .font(Darkroom.pageTitleFont())
                .tracking(-0.35)
                .lineSpacing(3)
                .foregroundStyle(Radix.SandLight.s12)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let openingLine {
                Text(openingLine)
                    .font(.system(size: Darkroom.Typo.body, design: .serif))
                    .foregroundStyle(Radix.SandLight.s11)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, inset)
        .padding(.top, 29)
        .padding(.bottom, 25)
        .background {
            if !reduceTransparency && !coordinates.isEmpty {
                GeometryReader { geometry in
                    JourneyAtlasTexture(coordinates: coordinates, style: .hero)
                        .frame(width: geometry.size.width * 0.60, height: geometry.size.height)
                        .opacity(0.17)
                        .mask {
                            LinearGradient(stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .white, location: 0.65),
                                .init(color: .white, location: 1),
                            ], startPoint: .leading, endPoint: .trailing)
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .accessibilityHidden(true)
            }
        }
        .background(alignment: .bottom) {
            Rectangle()
                .fill(Radix.SandLight.s6)
                .frame(height: Darkroom.hairlineWidth)
                .padding(.horizontal, inset)
        }
        .background(Radix.SandLight.s2)
        .accessibilityIdentifier("journey-album-heading")
    }

    private var metadata: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                if !date.isEmpty { dateLabel.fixedSize() }
                if !region.isEmpty { regionLabel.fixedSize() }
            }
            VStack(alignment: .leading, spacing: 4) {
                if !date.isEmpty { dateLabel }
                if !region.isEmpty { regionLabel }
            }
        }
        .foregroundStyle(Radix.SandLight.s11)
    }

    private var dateLabel: some View {
        Text(date)
            .font(Darkroom.font(Darkroom.Typo.caption, .medium, monospacedDigits: true))
    }

    private var regionLabel: some View {
        Label(region, systemImage: "mappin")
            .font(Darkroom.font(Darkroom.Typo.caption))
    }
}
