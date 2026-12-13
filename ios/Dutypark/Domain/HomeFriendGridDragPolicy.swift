import CoreGraphics

nonisolated enum HomeFriendGridAutoScrollDirection: Equatable, Sendable {
    case backward
    case forward
}

nonisolated enum HomeFriendGridDragPolicy {
    static let activationEdge: CGFloat = 56

    static func autoScrollDirection(
        location: CGPoint,
        initialLocation: CGPoint,
        viewport: CGRect,
        minimumMovement: CGFloat = 4
    ) -> HomeFriendGridAutoScrollDirection? {
        guard viewport.height > 0,
              viewport.minY...viewport.maxY ~= location.y else { return nil }

        let movement = location.y - initialLocation.y
        if location.y <= viewport.minY + activationEdge, movement <= -minimumMovement {
            return .backward
        }
        if location.y >= viewport.maxY - activationEdge, movement >= minimumMovement {
            return .forward
        }
        return nil
    }

    /// Scroll the next partially or fully hidden row into view, one row at a time.
    static func scrollTarget(
        order: [MemberID],
        direction: HomeFriendGridAutoScrollDirection,
        viewport: CGRect,
        grid: CGRect,
        cardHeight: CGFloat,
        columns: Int,
        spacing: CGFloat
    ) -> MemberID? {
        guard !order.isEmpty, columns > 0, cardHeight > 0 else { return nil }
        let stride = cardHeight + spacing
        let row: Int
        switch direction {
        case .forward:
            guard grid.maxY > viewport.maxY + 1 else { return nil }
            row = Int((viewport.maxY - grid.minY + spacing + 1) / stride)
        case .backward:
            guard grid.minY < viewport.minY - 1 else { return nil }
            row = Int((viewport.minY - grid.minY - 1) / stride)
        }
        let index = row * columns
        return order.indices.contains(index) ? order[index] : nil
    }

    /// Target fixed slots, not the moving cards. The grid origin follows the
    /// page during auto-scroll, while the lifted card stays under the finger.
    static func reordered(
        _ order: [MemberID],
        draggedID: MemberID,
        previewFrame: CGRect,
        grid: CGRect,
        columns: Int,
        spacing: CGFloat
    ) -> [MemberID] {
        guard let source = order.firstIndex(of: draggedID),
              !grid.isEmpty, !previewFrame.isEmpty, columns > 0 else { return order }
        let x = (previewFrame.midX - grid.minX + spacing / 2) / (previewFrame.width + spacing)
        let y = (previewFrame.midY - grid.minY + spacing / 2) / (previewFrame.height + spacing)
        let column = min(max(0, Int(x)), columns - 1)
        let destination = min(max(0, Int(y)) * columns + column, order.count - 1)
        guard destination != source else { return order }
        var moved = order
        moved.remove(at: source)
        moved.insert(draggedID, at: destination)
        return moved
    }
}
