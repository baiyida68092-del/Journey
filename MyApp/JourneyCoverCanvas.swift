#if os(macOS)
import CoreGraphics
import CoreText
import Foundation

/// Coordinates are in an 800 × 600 layout. Typeset at the final pixel size,
/// measuring the inked outlines rather than the font's ascender and descender.
nonisolated final class CoverCanvas {
    private var windows: [CGRect] = []
    private var lettering: [CoverLayer] = []
    private var darkHeadline = false
    let ctx: CGContext
    let words: CoverWords
    let sample: CoverSample
    let highContrast: Bool
    let page = CGRect(x: 0, y: 0, width: 800, height: 600)
    let rgb: CGColorSpace
    enum Align { case left, centre, right }
    enum Face: String {
        case song = "STSongti-SC-Bold", heavySong = "STSongti-SC-Black"
        case sans = "PingFangSC-Semibold", kai = "STKaitiSC-Bold"
        case italic = "Baskerville-Italic", caps = "AvenirNextCondensed-DemiBold"
        case roman = "BodoniSvtyTwoITCTT-Bold"
    }
    let ivory = CGColor(red: 1, green: 0.978, blue: 0.905, alpha: 1)
    let carbon = CGColor(red: 0.067, green: 0.066, blue: 0.05, alpha: 1)
    let cinnabar = CGColor(red: 0.92, green: 0.205, blue: 0.082, alpha: 1)
    var titleFace: Face { words.isWestern ? .roman : .heavySong }
    var pigment: CGColor {
        let color = sample.pigment * 0.39 + SIMD3(0.023, 0.033, 0.035)
        return CGColor(red: color.x, green: color.y, blue: color.z, alpha: 1)
    }
    var paper: CGColor {
        let color = sample.pigment * 0.147 + SIMD3(0.832, 0.822, 0.805)
        return CGColor(red: color.x, green: color.y, blue: color.z, alpha: 1)
    }

    init?(width: Int, words: CoverWords, sample: CoverSample, highContrast: Bool) {
        guard width > 0, width <= 4096, width.isMultiple(of: 4),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: width * 3 / 4,
                 bitsPerComponent: 8, bytesPerRow: 0, space: space,
                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx = context; rgb = space; self.words = words; self.sample = sample; self.highContrast = highContrast
        ctx.translateBy(x: 0, y: CGFloat(ctx.height))
        ctx.scaleBy(x: CGFloat(width) / 800, y: -CGFloat(width) / 800)
        ctx.interpolationQuality = .high
        ctx.setShouldAntialias(true)
    }

    func fill(_ frame: CGRect, _ ink: CGColor) {
        ctx.setFillColor(ink)
        ctx.fill(frame)
    }

    func photo(_ image: CGImage, _ frame: CGRect, main: Bool = true) {
        windows.append(frame)
        let fitted: CGRect
        if main { fitted = sample.fitted(in: frame) }
        else {
            let ratio = CGFloat(image.width) / CGFloat(max(1, image.height))
            let w = max(frame.width, frame.height * ratio)
            fitted = CGRect(x: frame.midX - w/2, y: frame.midY - w/ratio/2, width: w, height: w/ratio)
        }
        ctx.saveGState()
        ctx.clip(to: frame)
        ctx.translateBy(x: fitted.minX, y: fitted.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: fitted.size))
        ctx.restoreGState()
    }

    /// Local optical burn or dodge. No permanent gradient band across the photograph.
    func shade(_ area: CGRect, zone: CoverSample.Zone, forceLight: Bool = false) -> CGColor {
        let darkInk = !forceLight && zone.mean > 0.70 && zone.deviation < 0.20
        let background = darkInk ? ivory : carbon
        let mean = darkInk ? 1 - zone.mean : zone.mean
        let opacity = min(0.89, max(0.18, (mean - 0.20) * 0.93 + zone.deviation * 1.45
                                              + zone.edge * 0.44 + (highContrast ? 0.30 : 0)))
        if let first = background.copy(alpha: opacity), let second = background.copy(alpha: opacity * 0.82),
           let last = background.copy(alpha: 0),
           let gradient = CGGradient(colorsSpace: rgb, colors: [first,second,last] as CFArray, locations: [0,0.51,1]) {
            ctx.saveGState()
            ctx.translateBy(x: area.midX, y: area.midY)
            ctx.scaleBy(x: area.width * 0.67 + 190, y: area.height * 0.68 + 166)
            ctx.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
            ctx.restoreGState()
        }
        return darkInk ? carbon : ivory
    }

    private func inkLayer(_ rect: CGRect, role: CoverLayer.Role, draw: (CGContext) -> Void) {
        let scale = CGFloat(ctx.width) / 800
        let bounds = rect.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        guard bounds.width > 0, bounds.height > 0, bounds.width <= 2 * CGFloat(ctx.width),
              bounds.height <= 2 * CGFloat(ctx.height),
              let context = CGContext(data: nil, width: Int(bounds.width), height: Int(bounds.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.translateBy(x: -bounds.minX, y: bounds.maxY)
        context.scaleBy(x: scale, y: -scale)
        draw(context)
        if let layer = context.makeImage() {
            let frame = bounds.applying(CGAffineTransform(scaleX: 1/scale, y: 1/scale))
            lettering.append(CoverLayer(role: role, image: layer, frame: frame))
        }
    }

    func text(_ lines: [String], in rect: CGRect, face: Face, color: CGColor,
              align: Align = .left, tracking: Double = 0, leading: Double = 0.125,
              shadow: Bool = false, role: CoverLayer.Role = .headline) {
        if role == .headline { darkHeadline = color == carbon }
        let font = CTFontCreateWithName(face.rawValue as CFString, 100, nil)
        let attributes: [NSAttributedString.Key:Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            NSAttributedString.Key(kCTKernAttributeName as String): tracking
        ]
        let runs: [(CTLine, CGRect)] = lines.compactMap { part in
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: part, attributes: attributes))
            var box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            if box.isEmpty { box = CTLineGetBoundsWithOptions(line, .useOpticalBounds) }
            return box.isEmpty || !box.width.isFinite || !box.height.isFinite ? nil : (line,box)
        }
        guard let maximum = runs.map({ $0.1.width }).max(), let cap = runs.map({ $0.1.height }).max() else { return }
        let lineHeight = rect.height / (Double(runs.count) + leading * Double(runs.count - 1))
        let common = min(lineHeight / cap, rect.width / maximum)
        let step = common * cap * (1 + leading)
        for (i, run) in runs.enumerated() {
            let (line, box) = run
            let scale = common
            let inkWidth = box.width * scale
            let dx: Double = switch align {
            case .left: rect.minX
            case .centre: rect.midX - inkWidth / 2
            case .right: rect.maxX - inkWidth
            }
            let y = rect.midY + (Double(i) - Double(runs.count - 1)/2) * step
            let outline = CGRect(x: dx, y: y - box.height * scale / 2, width: inkWidth, height: box.height * scale)
            let pad: CGFloat = shadow ? 16 : 5
            inkLayer(outline.insetBy(dx: -pad, dy: -pad), role: role) { layer in
                if shadow {
                    layer.setShadow(offset: CGSize(width: 0, height: 1.8), blur: 8, color: CGColor(gray: 0, alpha: 0.29))
                }
                layer.translateBy(x: dx, y: outline.maxY)
                layer.scaleBy(x: scale, y: -scale)
                layer.textMatrix = .identity
                layer.textPosition = CGPoint(x: -box.minX, y: -box.minY)
                CTLineDraw(line, layer)
            }
        }
    }

    func subtitle(_ area: CGRect, ink: CGColor, align: Align = .left, italic: Bool = false) {
        guard !words.line.isEmpty else { return }
        let roman = words.line.allSatisfy { CoverWords.isWestern($0) || $0.isWhitespace || $0.isPunctuation }
        let script = italic && roman && words.line.count < 16 && !words.line.contains(where: \.isNumber)
        let line = roman && !script ? words.line.uppercased() : words.line
        text([line], in: area, face: script ? .italic : (roman ? .caps : .sans),
             color: ink, align: align, tracking: script ? 1 : (roman ? 17 : 14), role: .imprint)
    }

    /// Prefer the quieter candidate. A face has priority over texture and colour.
    func pick(_ zones: [CGRect], on frame: CGRect) -> (CGRect, CoverSample.Zone) {
        let image = sample.fitted(in: frame)
        let choices = zones.map { ($0, sample.zone($0, image: image)) }
        return choices.min { $0.1.score < $1.1.score }!
    }

    func render(hero: CGImage?, index: Int?, companions: [(index: Int, image: CGImage)], layout: CoverLayout) -> PrintedCover? {
        windows.removeAll()
        lettering.removeAll()
        fill(page, pigment)
        var actual = layout
        if let hero {
            if !sample.fills(page), layout != .placard, layout != .spine {
                actual = sample.fitted(in: page).height < page.height - 0.01 ? .placard : .spine
            }
            switch actual {
            case .horizon: actual = horizon(hero)
            case .columns: actual = columns(hero)
            case .contact: actual = contact(hero, companions.map(\.image))
            case .placard: placard(hero)
            case .diagonal: actual = diagonal(hero)
            case .centre: actual = centre(hero)
            case .spine: spine(hero)
            }
        } else {
            // Unavailable or deliberately excluded assets still get a legible book.
            let colors = [pigment, CGColor(red: 0.14, green: 0.23, blue: 0.22, alpha: 1),
                          CGColor(red: 0.39, green: 0.17, blue: 0.12, alpha: 1)]
            fill(page, colors[Int(words.seed % UInt64(colors.count))])
            text(words.lines(max(1, (words.title.count + 5)/6)), in: page.insetBy(dx: 68, dy: 114),
                 face: titleFace, color: ivory, align: .centre)
            subtitle(CGRect(x: 52, y: 516, width: 696, height: 29), ink: ivory, align: .centre)
        }
        guard let image = ctx.makeImage() else { return nil }
        let order = [index].compactMap { $0 } + companions.map(\.index)
        return PrintedCover(image, windows: windows, order: order, lettering: lettering, darkHeadline: darkHeadline, layout: actual,
                            index: index, protectsFaces: !sample.faces.isEmpty)
    }

    private func horizon(_ hero: CGImage) -> CoverLayout {
        let count = words.title.count
        let target = words.isWestern ? max(1, (count + 10) / 11) : (count <= 5 ? 1 : max(2, (count + 6) / 7))
        let lines = words.lines(min(6, target))
        let rows = lines.count
        let height: Double = rows == 1 ? 223 : min(492, 282 + 78 * Double(rows - 2))
        let (zone, stats) = pick([CGRect(x: 45, y: 556 - height, width: 710, height: height),
                                  CGRect(x: 45, y: 44, width: 710, height: height)], on: page)
        if stats.blocked {
            if sample.aspect < 1.08 { spine(hero); return .spine }
            placard(hero)
            return .placard
        }
        photo(hero, page)
        let ink = shade(zone, zone: stats)
        let upper = zone.midY < 300
        let align: Align = rows == 1 ? .centre : .left
        let mark = words.line.isEmpty ? 0.0 : 50.0
        let frame = CGRect(x: zone.minX, y: zone.minY + (upper ? 0 : mark),
                           width: zone.width, height: height - mark)
        text(lines, in: frame, face: titleFace, color: ink, align: align,
             tracking: rows == 1 ? 2 : (words.isWestern ? 0 : -3), leading: 0.07, shadow: true)
        subtitle(CGRect(x: 49, y: upper ? zone.maxY - 33 : zone.minY, width: 702, height: 30),
                 ink: ink, align: align)
        return .horizon
    }

    private func columns(_ hero: CGImage) -> CoverLayout {
        guard words.canSetVertically else { return horizon(hero) }
        let split = words.title.count == 2 ? 2 : (words.title.count+1)/2
        let first = words.title.prefix(split).map(String.init)
        let last = words.title.dropFirst(split).map(String.init)
        let w: Double = first.count == 3 ? 148 : 196
        let h: Double = first.count == 3 && words.line.isEmpty ? 476 : 422
        let left = CGRect(x: 47, y: 42, width: w, height: h)
        let right = CGRect(x: 753-w, y: 558-h, width: w, height: h)
        let area = sample.fitted(in: page)
        let a = sample.zone(left, image: area), b = sample.zone(right, image: area)
        if a.blocked || (!last.isEmpty && b.blocked) { return horizon(hero) }
        photo(hero, page)
        let ink = shade(left, zone: a, forceLight: true)
        if !last.isEmpty { _ = shade(right, zone: b, forceLight: true) }
        text(first, in: left, face: .song, color: ink, align: .centre, tracking: 0, leading: 0.04, shadow: true)
        if !last.isEmpty {
            text(last, in: right, face: .song, color: ink, align: .centre, leading: 0.04, shadow: true)
        }
        let imprint = CGRect(x: 52, y: 511, width: 354, height: 50)
        if !sample.hitsFace(imprint, image: area), !words.line.isEmpty {
            _ = shade(imprint, zone: sample.zone(imprint, image: area), forceLight: true)
            let seal = CGRect(x: 54, y: 521, width: 29, height: 29)
            inkLayer(seal.insetBy(dx: -2, dy: -2), role: .imprint) { layer in
                layer.setFillColor(cinnabar)
                layer.fillEllipse(in: seal)
            }
            subtitle(CGRect(x: 100, y: 511, width: 306, height: 50), ink: ink, italic: true)
        }
        return .columns
    }

    private func contact(_ hero: CGImage, _ others: [CGImage]) -> CoverLayout {
        guard !others.isEmpty else { placard(hero); return .placard }
        let wide = sample.aspect > 1.32 && others.count == 1
        let main = CGRect(x: 0, y: 0, width: wide ? 547 : 523, height: 600)
        let height: CGFloat = words.title.count > 7 ? 424 : 305
        let (type, stats) = pick([CGRect(x: 36, y: 561-height, width: main.width-72, height: height),
                                  CGRect(x: 36, y: 39, width: main.width-72, height: height)], on: main)
        if stats.blocked || !sample.fills(main) { return horizon(hero) }
        photo(hero, main)
        let side = 800 - main.width
        for (i, img) in others.prefix(2).enumerated() {
            let frameHeight: CGFloat = others.count == 1 ? 600 : 300
            photo(img, CGRect(x: main.maxX, y: frameHeight * CGFloat(i), width: side, height: frameHeight), main: false)
        }
        ctx.saveGState()
        ctx.clip(to: main)
        let ink = shade(type, zone: stats, forceLight: true)
        let mark = words.line.isEmpty ? 0.0 : 50.0
        let box = CGRect(x: type.minX, y: type.minY + mark, width: type.width, height: type.height-mark)
        text(words.lines(max(1, (words.title.count + 3)/4)), in: box, face: titleFace, color: ink,
             tracking: 0, leading: 0.06, shadow: true)
        subtitle(CGRect(x: type.minX+3, y: type.minY, width: type.width-6, height: 27), ink: ink)
        ctx.restoreGState()
        return .contact
    }

    /// A flat, two-colour typographic signature occupies the quiet part of the sheet.
    private func placard(_ hero: CGImage) {
        let nominal: CGFloat = words.title.count > 8 ? 289 : 211
        let h = max(nominal, 600 - sample.fitted(in: page).height)
        let paperFirst = words.seed % 2 == 0
        let baseY: CGFloat = paperFirst ? 0 : 600-h
        let frame = CGRect(x: 0, y: paperFirst ? h : 0, width: 800, height: 600-h)
        let bar = CGRect(x: 0, y: baseY, width: 800, height: h)
        let warm = sample.warmth > 0.025
        let ink = warm ? carbon : ivory
        fill(bar, warm ? paper : pigment)
        photo(hero, frame)
        let headline = words.isWestern ? max(1, (words.title.count + 13)/14) : (words.title.count <= 6 ? 1 : max(2, (words.title.count+8)/9))
        let box = CGRect(x: 33, y: baseY+28, width: 732, height: h-56)
        text(words.lines(headline), in: box, face: words.isWestern ? .roman : .sans,
             color: ink, tracking: words.isWestern ? 0 : -5.5, leading: 0.115)
        let y = paperFirst ? h + 20 : frame.maxY - 66
        let tag = CGRect(x: 34,y: y,width: 340,height: 45)
        let full = sample.fitted(in: frame)
        if !words.line.isEmpty && !sample.hitsFace(tag, image: full) {
            ctx.saveGState()
            ctx.clip(to: frame)
            _ = shade(tag, zone: sample.zone(tag, image: full), forceLight: true)
            subtitle(CGRect(x: 37, y: y+7, width: 324, height: 28), ink: ivory)
            ctx.restoreGState()
        }
    }

    private func diagonal(_ hero: CGImage) -> CoverLayout {
        guard words.canSetVertically && words.title.count == 4 else { return horizon(hero) }
        let first = CGRect(x: 43, y: 48, width: 366, height: 177)
        let last = CGRect(x: 391, y: 375, width: 366, height: 177)
        let frame = sample.fitted(in: page)
        let a = sample.zone(first, image: frame), b = sample.zone(last, image: frame)
        if a.blocked || b.blocked { return horizon(hero) }
        photo(hero, page)
        let ink = shade(first, zone: a, forceLight: true)
        _ = shade(last, zone: b, forceLight: true)
        text([String(words.title.prefix(2))], in: first, face: .song, color: ink, shadow: true)
        text([String(words.title.suffix(2))], in: last, face: .song, color: ink, align: .right, shadow: true)
        let tag = CGRect(x: 51, y: 255, width: 257, height: 29)
        if !sample.hitsFace(tag,image: frame) { subtitle(tag, ink: ink) }
        return .diagonal
    }

    private func centre(_ hero: CGImage) -> CoverLayout {
        let total = words.title.count
        let height: CGFloat = total > 7 ? 440 : (total > 5 ? 345 : 250)
        let box = CGRect(x: 58, y: 300-height/2, width: 684, height: height)
        let zone = sample.zone(box, image: sample.fitted(in: page))
        if zone.blocked { return horizon(hero) }
        photo(hero, page)
        let ink = shade(box, zone: zone, forceLight: true)
        let caption = words.line.isEmpty ? 0.0 : 70.0
        let head = CGRect(x: box.minX, y: box.minY, width: box.width, height: height-caption)
        text(words.lines(total <= 5 ? 1 : max(2, (total + 6)/7)), in: head,
             face: words.canSetVertically ? .kai : titleFace, color: ink, align: .centre, tracking: -3, shadow: true)
        subtitle(CGRect(x: 116, y: head.maxY + 20, width: 568, height: 48), ink: ink, align: .centre, italic: true)
        return .centre
    }

    private func spine(_ hero: CGImage) {
        let stripe = max(words.canSetVertically ? 202.0 : 357.0, 800 - sample.fitted(in: page).width)
        let left = words.seed % 2 == 0
        let frame = CGRect(x: left ? stripe : 0, y: 0, width: 800-stripe, height: 600)
        let band = CGRect(x: left ? 0 : frame.maxX, y: 0, width: stripe, height: 600)
        let pale = sample.pigment.max() > 0.53
        let ink = pale ? carbon : ivory
        fill(band, pale ? paper : pigment)
        photo(hero, frame)
        let vertical = words.canSetVertically
        let perRow = max(3, Int(stripe / (words.isWestern ? 44 : 93)))
        let title = vertical ? words.title.map(String.init) : words.lines(min(8, (words.title.count + perRow - 1) / perRow))
        text(title, in: band.insetBy(dx: 22,dy: 42), face: titleFace, color: ink,
             align: .centre, leading: vertical ? 0.10 : 0.14)
        let box = CGRect(x: frame.minX+38, y: 470, width: frame.width-76, height: 87)
        let stats = sample.zone(box, image: sample.fitted(in: frame))
        if !stats.blocked && !words.line.isEmpty {
            ctx.saveGState()
            ctx.clip(to: frame)
            _ = shade(box, zone: stats, forceLight: true)
            subtitle(box, ink: ivory, align: .left, italic: true)
            ctx.restoreGState()
        }
    }
}
#endif
