import SwiftUI
import UIKit

/// Attached directly to the content, unlike an overlaid representable view, so it stays in
/// the content's hit-test chain and can recognize alongside an enclosing scroll view.
@available(iOS 18.0, *)
struct DPLongPressGestureRecognizer: UIGestureRecognizerRepresentable {
    let isSceneActive: Bool
    let minimumDuration: TimeInterval
    let maximumMovement: CGFloat
    let coordinateSpaceName: String
    /// Touch down, before the press succeeds. The recognizer reports it because an extra
    /// `DragGesture` on the card competes with the enclosing scroll view and breaks both
    /// scrolling and the reorder.
    let onPressBegan: () -> Void
    /// The finger left, drifted too far, or the press turned into a drag.
    let onPressEnded: () -> Void
    let onBegan: (CGPoint) -> Void
    let onChanged: (CGPoint) -> Void
    let onEnded: () -> Void
    let onCancelled: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> DPPressReportingLongPressGestureRecognizer {
        let recognizer = DPPressReportingLongPressGestureRecognizer()
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = context.coordinator
        configure(recognizer, coordinator: context.coordinator)
        return recognizer
    }

    func updateUIGestureRecognizer(
        _ recognizer: DPPressReportingLongPressGestureRecognizer,
        context: Context
    ) {
        configure(recognizer, coordinator: context.coordinator)
    }

    func configure(_ recognizer: DPPressReportingLongPressGestureRecognizer, coordinator: Coordinator) {
        // The host cancels its drag on scene exit. A late .ended must not move it again.
        if !isSceneActive { coordinator.hasBegun = false }
        recognizer.minimumPressDuration = minimumDuration
        recognizer.allowableMovement = maximumMovement
        recognizer.onPressBegan = isSceneActive ? onPressBegan : nil
        recognizer.onPressEnded = isSceneActive ? onPressEnded : nil
    }

    func handleUIGestureRecognizerAction(
        _ recognizer: DPPressReportingLongPressGestureRecognizer,
        context: Context
    ) {
        handle(
            recognizer.state,
            location: context.converter.location(in: .named(coordinateSpaceName)),
            coordinator: context.coordinator
        )
    }

    func handle(_ state: UIGestureRecognizer.State, location: CGPoint, coordinator: Coordinator) {
        guard isSceneActive else { return }
        switch state {
        case .began:
            coordinator.hasBegun = true
            onBegan(location)
        case .changed:
            guard coordinator.hasBegun else { return }
            onChanged(location)
        case .ended:
            guard coordinator.hasBegun else { return }
            coordinator.hasBegun = false
            onChanged(location)
            onEnded()
        case .cancelled, .failed:
            guard coordinator.hasBegun else { return }
            coordinator.hasBegun = false
            onCancelled()
        case .possible:
            break
        @unknown default:
            if coordinator.hasBegun {
                coordinator.hasBegun = false
                onCancelled()
            }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var hasBegun = false

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

/// Also reports the time before the press succeeds, which the press progress ring counts
/// down. Target-action cannot: `.possible` never fires an action.
final class DPPressReportingLongPressGestureRecognizer: UILongPressGestureRecognizer {
    var onPressBegan: (() -> Void)?
    var onPressEnded: (() -> Void)?

    private var isReportingPress = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard !isReportingPress else { return }
        isReportingPress = true
        onPressBegan?()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        reportPressEnded()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        reportPressEnded()
    }

    /// Covers the endings the touch callbacks miss: drifting past `allowableMovement`,
    /// losing to another recognizer, and the successful press itself.
    override func reset() {
        super.reset()
        reportPressEnded()
    }

    private func reportPressEnded() {
        guard isReportingPress else { return }
        isReportingPress = false
        onPressEnded?()
    }
}
