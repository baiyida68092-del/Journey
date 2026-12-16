import SwiftUI

nonisolated enum JourneyMasonryPlan {
    static func positions(for heights: [CGFloat], columns: Int, spacing: CGFloat) -> [(column: Int, offset: CGFloat)] {
        var ends = Array(repeating: CGFloat.zero, count: max(1, columns))
        return heights.map { height in
            let column = ends.indices.min { ends[$0] < ends[$1] } ?? 0
            let offset = ends[column]
            ends[column] += height + spacing
            return (column, offset)
        }
    }
}

nonisolated enum JourneySpreadPlan {
    static func ranges(for aspects: [Double], allowsPairs: Bool) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var start = 0
        while start < aspects.count {
            let next = start + 1
            let canPair = allowsPairs && !result.count.isMultiple(of: 3) && aspects.indices.contains(next)
                && (0.58...2.0).contains(aspects[start]) && (0.58...2.0).contains(aspects[next])
                && abs(aspects[start] - aspects[next]) < 0.66
            let end = canPair ? next + 1 : next
            result.append(start..<end)
            start = end
        }
        return result
    }
}

/// Used in small, lazy batches so scrolling a large system library doesn't instantiate every card.
struct JourneyMasonryLayout: Layout {
    let spacing: CGFloat
    let minimumCardWidth: CGFloat
    var maximumColumns = 3

    private func arrangement(for width: CGFloat, subviews: Subviews) -> (width: CGFloat, rects: [CGRect]) {
        let capacity = Int((width + spacing) / (minimumCardWidth + spacing))
        let columns = max(1, min(maximumColumns, capacity, subviews.count))
        let columnWidth = max(0, (width - CGFloat(columns - 1) * spacing) / CGFloat(columns))
        let proposal = ProposedViewSize(width: columnWidth, height: nil)
        let heights = subviews.map { $0.sizeThatFits(proposal).height }
        let positions = JourneyMasonryPlan.positions(for: heights, columns: columns, spacing: spacing)
        let rects = zip(positions, heights).map { position, height in
            CGRect(x: CGFloat(position.column) * (columnWidth + spacing),
                   y: position.offset, width: columnWidth, height: height)
        }
        return (columnWidth, rects)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let fallbackWidth = minimumCardWidth * 3 + spacing * 2
        let width = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? fallbackWidth
        let layout = arrangement(for: width, subviews: subviews)
        return CGSize(width: width, height: layout.rects.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = arrangement(for: bounds.width, subviews: subviews)
        for (view, rect) in zip(subviews, layout.rects) {
            view.place(
                at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: layout.width, height: rect.height)
            )
        }
    }
}

extension Journey {
    /// Keep a real locality only when it adds something to the card's title.
    func cardLocation(cover: JourneyPhoto?, title: String) -> String? {
        let day = cover.flatMap { photo in days.first { $0.photos.contains { $0.id == photo.id } } }
        let stop = cover.flatMap { photo in
            day?.spots?.first { $0.photoIDs.contains(photo.id) }.flatMap { Self.displayPlace($0.name) }
        }
        let place = stop ?? day.flatMap { Self.displayPlace($0.place) }
            ?? days.lazy.compactMap { Self.displayPlace($0.place) }.first ?? Self.displayPlace(displayRegion)
        return place.flatMap { title.contains($0) ? nil : $0 }
    }
}
