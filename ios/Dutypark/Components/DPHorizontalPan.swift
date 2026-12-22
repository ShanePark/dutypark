import SwiftUI
import UIKit

/// Which drags a sideways pager may take from the page it sits on.
nonisolated enum DPHorizontalPanPolicy {
    enum Axis {
        case undecided, horizontal, vertical
    }

    /// UIKit may begin before there is enough travel to determine an axis. Keep that
    /// touch alive; rejecting it in shouldBegin cannot be undone later in the swipe.
    static let minimumDirectionalTravel: CGFloat = 8

    static func axis(for translation: CGPoint) -> Axis {
        let horizontalTravel = abs(translation.x)
        let verticalTravel = abs(translation.y)
        guard max(horizontalTravel, verticalTravel) >= minimumDirectionalTravel else {
            return .undecided
        }
        return horizontalTravel > verticalTravel ? .horizontal : .vertical
    }

    static func shouldBegin(velocity _: CGPoint, translation: CGPoint) -> Bool {
        axis(for: translation) != .vertical
    }

    static func shouldSendChange(for state: UIGestureRecognizer.State) -> Bool {
        state == .began || state == .changed
    }

    static func shouldSendEnd(for state: UIGestureRecognizer.State) -> Bool {
        state == .ended
    }

    static func shouldSendCancel(for state: UIGestureRecognizer.State) -> Bool {
        state == .cancelled || state == .failed
    }
}

extension View {
    /// Reports sideways drags without blocking the scroll view underneath.
    ///
    /// SwiftUI's `DragGesture` claims a drag in any direction once it passes its minimum
    /// distance, and the scroll view then receives nothing. A simultaneous UIKit
    /// recogniser leaves the scroll free to move.
    func dpHorizontalPan(
        isEnabled: Bool = true,
        onChanged: @escaping (CGSize) -> Void,
        onEnded: @escaping (CGSize, CGSize) -> Void,
        onCancelled: @escaping (CGSize) -> Void
    ) -> some View {
        // A background on a Group attaches to its current branch, so a pager replacing
        // that branch mid-swipe would remove the in-flight recognizer. The stack keeps
        // the anchor across content replacements.
        ZStack(alignment: .topLeading) { self }
            .background(DPHorizontalPanBridge(isEnabled: isEnabled, onChanged: onChanged, onEnded: onEnded, onCancelled: onCancelled))
    }
}

private struct DPHorizontalPanBridge: UIViewRepresentable {
    let isEnabled: Bool
    let onChanged: (CGSize) -> Void
    let onEnded: (CGSize, CGSize) -> Void
    let onCancelled: (CGSize) -> Void

    func makeUIView(context: Context) -> DPHorizontalPanAnchorView {
        let view = DPHorizontalPanAnchorView(gesture: context.coordinator.gesture)
        view.isUserInteractionEnabled = false
        context.coordinator.anchor = view
        return view
    }

    func updateUIView(_ uiView: DPHorizontalPanAnchorView, context: Context) {
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
        context.coordinator.onCancelled = onCancelled
        context.coordinator.setEnabled(isEnabled, scenePhase: context.environment.scenePhase, defersCancellation: true)
        uiView.attachGestureIfPossible()
    }

    func makeCoordinator() -> DPHorizontalPanCoordinator {
        DPHorizontalPanCoordinator()
    }
}

/// Marks out the bounds of the decorated view. The recogniser itself is on the
/// scrolling ancestor, which sees every touch the page receives.
private final class DPHorizontalPanAnchorView: UIView {
    private let gesture: UIPanGestureRecognizer

    init(gesture: UIPanGestureRecognizer) {
        self.gesture = gesture
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            gesture.view?.removeGestureRecognizer(gesture)
        } else {
            attachGestureIfPossible()
        }
    }

    func attachGestureIfPossible() {
        guard let host = enclosingScrollView(), gesture.view !== host else { return }
        gesture.view?.removeGestureRecognizer(gesture)
        host.addGestureRecognizer(gesture)
    }

    private func enclosingScrollView() -> UIScrollView? {
        var candidate = superview
        while let view = candidate {
            if let scrollView = view as? UIScrollView { return scrollView }
            candidate = view.superview
        }
        return nil
    }
}

@MainActor
final class DPHorizontalPanCoordinator: NSObject, UIGestureRecognizerDelegate {
    /// Weak: the scrolling ancestor owns the recogniser, which must not keep the
    /// measured view alive.
    weak var anchor: UIView?
    var onChanged: (CGSize) -> Void = { _ in }
    var onEnded: (CGSize, CGSize) -> Void = { _, _ in }
    var onCancelled: (CGSize) -> Void = { _ in }
    // nil means no touch is in flight. Only a fresh begin may start another swipe.
    private var axis: DPHorizontalPanPolicy.Axis?
    private var scenePhase: ScenePhase?
    private var isEnabled = true
    private var lastTranslation = CGSize.zero

    lazy var gesture: UIPanGestureRecognizer = {
        let gesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        gesture.delegate = self
        // The decorated view keeps its own taps; the caller ignores a tap that turned
        // out to be a swipe.
        gesture.cancelsTouchesInView = false
        gesture.maximumNumberOfTouches = 1
        return gesture
    }()

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let translation = gesture.translation(in: gesture.view)
        let velocity = gesture.velocity(in: gesture.view)
        handlePan(state: gesture.state, translation: translation, velocity: velocity)
    }

    func handlePan(state: UIGestureRecognizer.State, translation: CGPoint, velocity: CGPoint) {
        guard isEnabled else { return }
        if state == .began { axis = .undecided }
        guard axis != nil else { return }
        lastTranslation = CGSize(width: translation.x, height: translation.y)
        if axis == .undecided { axis = DPHorizontalPanPolicy.axis(for: translation) }
        let isTerminal = DPHorizontalPanPolicy.shouldSendEnd(for: state)
            || DPHorizontalPanPolicy.shouldSendCancel(for: state)
        defer { if isTerminal { axis = nil } }
        guard axis == .horizontal else { return }

        let size = CGSize(width: translation.x, height: translation.y)
        if DPHorizontalPanPolicy.shouldSendChange(for: state) {
            onChanged(size)
        } else if DPHorizontalPanPolicy.shouldSendEnd(for: state) {
            // A fast flick can go straight from an unresolved begin to its end.
            // Prepare the month track before asking the caller to commit it.
            onChanged(size)
            onEnded(size, CGSize(width: velocity.x, height: velocity.y))
        } else if DPHorizontalPanPolicy.shouldSendCancel(for: state) {
            onCancelled(size)
        }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard isEnabled, let pan = gestureRecognizer as? UIPanGestureRecognizer, let anchor else { return false }
        guard DPHorizontalPanPolicy.shouldBegin(
            velocity: pan.velocity(in: pan.view),
            translation: pan.translation(in: pan.view)
        ) else { return false }
        return anchor.bounds.contains(pan.location(in: anchor))
    }

    func setEnabled(_ enabled: Bool, scenePhase: ScenePhase = .active, defersCancellation: Bool = false) {
        let interrupted = self.scenePhase == .active && scenePhase != .active
        self.scenePhase = scenePhase
        guard isEnabled != enabled || interrupted else { return }
        let cancelsHorizontalPan = axis == .horizontal
        axis = nil
        isEnabled = enabled
        if interrupted { gesture.isEnabled = false }
        gesture.isEnabled = enabled
        if cancelsHorizontalPan {
            let translation = lastTranslation
            if defersCancellation {
                DispatchQueue.main.async { [weak self] in self?.onCancelled(translation) }
            } else {
                onCancelled(translation)
            }
        }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
