import SwiftUI

/// 依次填入较短的一列，保持原来的帖子顺序和读屏顺序。
struct CommunityGrid: Layout {
    var singleColumn: Bool
    var spacing: CGFloat = 8

    func frames(width: CGFloat, count: Int, measure: (Int, CGFloat) -> CGFloat) -> [CGRect] {
        let columns = singleColumn || width < 320 ? 1 : 2
        let itemWidth = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        var bottoms = [CGFloat](repeating: 0, count: columns)
        return (0..<count).map { index in
            let column = columns == 2 && bottoms[1] < bottoms[0] ? 1 : 0
            let frame = CGRect(x: CGFloat(column) * (itemWidth + spacing), y: bottoms[column],
                               width: itemWidth, height: measure(index, itemWidth))
            bottoms[column] = frame.maxY + spacing
            return frame
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        frames(width: width, count: subviews.count) { index, itemWidth in
            subviews[index].sizeThatFits(.init(width: itemWidth, height: nil)).height
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 360
        let height = frames(width: width, subviews: subviews).map(\.maxY).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let positions = frames(width: bounds.width, subviews: subviews)
        for (subview, frame) in zip(subviews, positions) {
            subview.place(at: .init(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          anchor: .topLeading, proposal: .init(width: frame.width, height: nil))
        }
    }
}
