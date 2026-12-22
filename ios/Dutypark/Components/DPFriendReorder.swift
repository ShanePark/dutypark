import SwiftUI

/// The press thresholds come from `DPDragActivation` so the press progress ring
/// finishes exactly when the card lifts.
enum DPFriendDragLayout {
    static let minimumPressDuration: TimeInterval = DPDragActivation.pressDuration
    static let maximumPressDistance: CGFloat = DPDragActivation.maximumPressMovement
    static let activationDistance: CGFloat = 4
}

/// A friend row's live frame, published in its screen's drag coordinate space.
struct DPFriendDropTarget: Equatable {
    let memberID: MemberID
    let frame: CGRect
}

struct DPFriendDropTargetPreferenceKey: PreferenceKey {
    static let defaultValue: [DPFriendDropTarget] = []

    static func reduce(
        value: inout [DPFriendDropTarget],
        nextValue: () -> [DPFriendDropTarget]
    ) {
        value.append(contentsOf: nextValue())
    }
}

/// Adapts the published drop targets to the pure reorder math in `FriendReorder`.
enum DPFriendLiveOrder {
    static func cancel(_ memberID: MemberID, draggedID: MemberID?, inlineOrder: inout [MemberID]?) -> Bool {
        guard draggedID == memberID else { return false }
        inlineOrder = nil
        return true
    }

    static func reordered(
        _ originalOrder: [MemberID],
        draggedID: MemberID,
        previewFrame: CGRect,
        axis: FriendReorderAxis = .vertical,
        targets: [DPFriendDropTarget]
    ) -> [MemberID] {
        FriendReorder.reordered(
            originalOrder,
            draggedID: draggedID,
            previewFrame: previewFrame,
            axis: axis,
            framesByID: FriendReorder.framesByID(
                targets,
                memberID: \.memberID,
                frame: \.frame
            )
        )
    }
}

/// Long-press-then-drag reorder for the friend lists. iOS 17 has no
/// `UIGestureRecognizerRepresentable`, so it uses a SwiftUI fallback, and the two
/// paths report different events:
/// - `onBegan` fires only on iOS 18; the fallback reports its first movement
///   through `onChanged`.
/// - `onEnded` receives the final location from the fallback and `nil` on iOS 18.
struct DPFriendReorderGesture: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    let isEnabled: Bool
    let coordinateSpaceName: String
    /// Touch down and its end, which drive the press progress ring.
    let onPressBegan: () -> Void
    let onPressEnded: () -> Void
    let onBegan: (CGPoint) -> Void
    let onChanged: (CGPoint) -> Void
    let onEnded: (CGPoint?) -> Void
    let onCancelled: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if !isEnabled {
            content
        } else if #available(iOS 18.0, *) {
            content.gesture(modernFriendReorderGesture)
        } else {
            content.simultaneousGesture(legacyFriendReorderGesture, including: scenePhase == .active ? .all : .subviews)
        }
    }

    @available(iOS 18.0, *)
    private var modernFriendReorderGesture: DPLongPressGestureRecognizer {
        DPLongPressGestureRecognizer(
            isSceneActive: scenePhase == .active,
            minimumDuration: DPFriendDragLayout.minimumPressDuration,
            maximumMovement: DPFriendDragLayout.maximumPressDistance,
            coordinateSpaceName: coordinateSpaceName,
            onPressBegan: onPressBegan,
            onPressEnded: onPressEnded,
            onBegan: onBegan,
            onChanged: onChanged,
            onEnded: { self.onEnded(nil) },
            onCancelled: onCancelled
        )
    }

    private var legacyFriendReorderGesture: some Gesture {
        LongPressGesture(
            minimumDuration: DPFriendDragLayout.minimumPressDuration,
            maximumDistance: DPFriendDragLayout.maximumPressDistance
        )
        .sequenced(
            before: DragGesture(
                minimumDistance: DPFriendDragLayout.activationDistance,
                coordinateSpace: .named(coordinateSpaceName)
            )
        )
        .onChanged { value in
            if case .first(true) = value {
                onPressBegan()
                return
            }
            guard case .second(true, let dragValue) = value,
                  let dragValue else { return }
            onChanged(dragValue.location)
        }
        .onEnded { value in
            onPressEnded()
            guard case .second(true, let dragValue) = value,
                  let dragValue else {
                onCancelled()
                return
            }
            onEnded(dragValue.location)
        }
    }
}
