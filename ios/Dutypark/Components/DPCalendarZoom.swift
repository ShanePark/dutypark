import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

nonisolated enum DPCalendarZoomPolicy {
    static let maximumScale: CGFloat = 3

    static func scale(_ value: CGFloat) -> CGFloat {
        min(max(value, 1), maximumScale)
    }

    static func viewport(_ proposed: CGRect, size: CGSize) -> CGRect {
        let bounds = CGRect(origin: .zero, size: size)
        let visible = proposed.intersection(bounds)
        return visible.isEmpty || visible.isNull ? bounds : visible
    }

    static func offset(_ value: CGSize, scale: CGFloat, size: CGSize, visibleRect: CGRect) -> CGSize {
        guard scale > 1 else { return .zero }
        let visibleRect = viewport(visibleRect, size: size)
        return CGSize(
            width: min(max(value.width, visibleRect.maxX - size.width * scale), visibleRect.minX),
            height: min(max(value.height, visibleRect.maxY - size.height * scale), visibleRect.minY)
        )
    }

    static func pinchOffset(
        startScale: CGFloat, startOffset: CGSize, startLocation: CGPoint,
        location: CGPoint, scale: CGFloat, size: CGSize, visibleRect: CGRect
    ) -> CGSize {
        let contentPoint = CGPoint(
            x: (startLocation.x - startOffset.width) / startScale,
            y: (startLocation.y - startOffset.height) / startScale
        )
        return offset(
            CGSize(width: location.x - contentPoint.x * scale, height: location.y - contentPoint.y * scale),
            scale: scale, size: size, visibleRect: visibleRect
        )
    }
}

/// Keeps the original grid's layout and environment while UIKit tracks the pinch.
struct DPCalendarZoom<Content: View>: View {
    @Environment(\.scenePhase) private var scenePhase
    let resetID: AnyHashable
    @Binding var isActive: Bool
    /// True while a pinch or zoom pan owns the touches. The host applies it as
    /// `.scrollDisabled` on the enclosing ScrollView, because SwiftUI re-applies its own
    /// scroll setting in later updates and would otherwise re-enable the outer pan.
    @Binding var isScrollLocked: Bool
    /// True from a pinch's start until the next touch sequence begins. Hosts ignore day
    /// taps while it is set, because the finger lifted last after a pinch can still
    /// complete SwiftUI's tap.
    @Binding var ignoresTaps: Bool
    @ViewBuilder let content: () -> Content
    @State private var scale: CGFloat = 1
    @State private var offset = CGSize.zero
    @State private var size = CGSize.zero
    @State private var visibleRect = CGRect.zero
    @State private var pinchStartScale: CGFloat = 1
    @State private var pinchStartOffset = CGSize.zero
    @State private var pinchStartLocation = CGPoint.zero
    @State private var panStartOffset = CGSize.zero
    @State private var isPinching = false

    var body: some View {
        content()
            .scaleEffect(scale, anchor: .topLeading)
            .offset(offset)
            .clipped()
            .contentShape(.interaction, Rectangle())
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { updateSize(proxy.size) }
                        .onChange(of: proxy.size) { _, next in updateSize(next) }
                }
            }
            .background(DPCalendarZoomBridge(
                resetID: resetID,
                isZoomed: { scale > 1 },
                onPinch: handlePinch,
                onPan: handlePan,
                onScrollLockChange: updateScrollLock,
                onTapSuppressionChange: updateTapSuppression,
                onViewportChange: updateViewport
            ))
            .overlay(alignment: .topTrailing) {
                if scale > 1 {
                    Button {
                        reset()
                        DPHapticCenter.shared.emit(.selection)
                    } label: {
                        Label(CalendarLocalization.text("calendar.zoom.reset"), systemImage: "arrow.down.right.and.arrow.up.left")
                            .font(DPFont.bold(size: 12, relativeTo: .caption))
                            .padding(.horizontal, 12)
                            .frame(minHeight: DPSize.minimumTouchTarget)
                            .background(.regularMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("calendar.zoom.reset")
                    .padding(.top, max(visibleRect.minY, 0) + 6)
                    .padding(.trailing, 6)
                }
            }
            .onChange(of: resetID) { _, _ in reset() }
            .onChange(of: scenePhase) { previous, _ in
                guard previous == .active else { return }
                cancelPinch()
                updateScrollLock(false)
                updateTapSuppression(false)
            }
            .onDisappear { reset() }
    }

    private func reset() {
        scale = 1
        offset = .zero
        isPinching = false
        isActive = false
        updateScrollLock(false)
    }

    private func updateScrollLock(_ locked: Bool) {
        if isScrollLocked != locked { isScrollLocked = locked }
    }

    private func updateTapSuppression(_ ignored: Bool) {
        if ignoresTaps != ignored { ignoresTaps = ignored }
    }

    private func updateSize(_ next: CGSize) {
        guard next.width > 0, next.height > 0, next.width.isFinite, next.height.isFinite else { return }
        size = next
        // Lazy calendar cells can be remeasured during a pan without changing the month.
        updateViewport(visibleRect)
    }

    private func updateViewport(_ next: CGRect) {
        visibleRect = DPCalendarZoomPolicy.viewport(next, size: size)
        offset = DPCalendarZoomPolicy.offset(offset, scale: scale, size: size, visibleRect: visibleRect)
    }

    private func cancelPinch() {
        guard isPinching else { return }
        scale = pinchStartScale
        offset = DPCalendarZoomPolicy.offset(pinchStartOffset, scale: scale, size: size, visibleRect: visibleRect)
        isPinching = false
        isActive = scale > 1
    }

    private func handlePinch(_ phase: UIGestureRecognizer.State, _ magnification: CGFloat, _ location: CGPoint, _ viewport: CGRect) {
        updateViewport(viewport)
        if phase == .began {
            pinchStartScale = scale
            pinchStartOffset = offset
            pinchStartLocation = location
            isPinching = true
            isActive = true
        }
        if phase == .began || phase == .changed {
            scale = DPCalendarZoomPolicy.scale(pinchStartScale * magnification)
            offset = DPCalendarZoomPolicy.pinchOffset(
                startScale: pinchStartScale, startOffset: pinchStartOffset, startLocation: pinchStartLocation,
                location: location, scale: scale, size: size, visibleRect: visibleRect
            )
        }
        if phase == .cancelled || phase == .failed {
            cancelPinch()
        } else if phase == .ended {
            isPinching = false
            isActive = scale > 1
        }
    }

    private func handlePan(_ phase: UIGestureRecognizer.State, _ translation: CGPoint, _ viewport: CGRect) {
        guard !isPinching else { return }
        updateViewport(viewport)
        if phase == .began { panStartOffset = offset }
        if phase == .began || phase == .changed {
            offset = DPCalendarZoomPolicy.offset(
                CGSize(width: panStartOffset.width + translation.x, height: panStartOffset.height + translation.y),
                scale: scale, size: size, visibleRect: visibleRect
            )
        }
    }
}

private struct DPCalendarZoomBridge: UIViewRepresentable {
    let resetID: AnyHashable
    let isZoomed: () -> Bool
    let onPinch: (UIGestureRecognizer.State, CGFloat, CGPoint, CGRect) -> Void
    let onPan: (UIGestureRecognizer.State, CGPoint, CGRect) -> Void
    let onScrollLockChange: (Bool) -> Void
    let onTapSuppressionChange: (Bool) -> Void
    let onViewportChange: (CGRect) -> Void

    func makeUIView(context: Context) -> DPCalendarZoomAnchor {
        let anchor = DPCalendarZoomAnchor(coordinator: context.coordinator)
        anchor.isUserInteractionEnabled = false
        context.coordinator.anchor = anchor
        return anchor
    }

    func updateUIView(_ uiView: DPCalendarZoomAnchor, context: Context) {
        context.coordinator.isZoomed = isZoomed
        context.coordinator.onPinch = onPinch
        context.coordinator.onPan = onPan
        context.coordinator.onScrollLockChange = onScrollLockChange
        context.coordinator.onTapSuppressionChange = onTapSuppressionChange
        context.coordinator.onViewportChange = onViewportChange
        context.coordinator.resetIfNeeded(for: resetID)
        uiView.attach()
        context.coordinator.updateScenePhase(context.environment.scenePhase)
    }

    func makeCoordinator() -> DPCalendarZoomCoordinator { DPCalendarZoomCoordinator() }
}

private final class DPCalendarZoomAnchor: UIView {
    private let coordinator: DPCalendarZoomCoordinator

    init(coordinator: DPCalendarZoomCoordinator) {
        self.coordinator = coordinator
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { coordinator.detach() }
        else { attach() }
    }

    func attach() {
        var candidate = superview
        while let view = candidate {
            if let scrollView = view as? UIScrollView {
                coordinator.attach(to: scrollView)
                return
            }
            candidate = view.superview
        }
    }
}

@MainActor
final class DPCalendarZoomCoordinator: NSObject, UIGestureRecognizerDelegate {
    weak var anchor: UIView?
    private weak var scrollView: UIScrollView?
    private var scrollObservation: NSKeyValueObservation?
    private var restoresScrollPan = false
    private var isPinching = false
    private var isPanning = false
    private var isResetting = false
    private var resetID: AnyHashable?
    private var scenePhase: ScenePhase?
    var isZoomed: () -> Bool = { false }
    var onPinch: (UIGestureRecognizer.State, CGFloat, CGPoint, CGRect) -> Void = { _, _, _, _ in }
    var onPan: (UIGestureRecognizer.State, CGPoint, CGRect) -> Void = { _, _, _ in }
    var onScrollLockChange: (Bool) -> Void = { _ in }
    var onTapSuppressionChange: (Bool) -> Void = { _ in }
    var onViewportChange: (CGRect) -> Void = { _ in }

    lazy var pinch: UIPinchGestureRecognizer = {
        let gesture = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        gesture.delegate = self
        return gesture
    }()

    lazy var pan: UIPanGestureRecognizer = {
        let gesture = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        gesture.maximumNumberOfTouches = 1
        gesture.delegate = self
        return gesture
    }()

    lazy var touchSequence = DPTouchSequenceObserver { [weak self] in self?.touchSequenceBegan() }

    func attach(to scrollView: UIScrollView) {
        guard self.scrollView !== scrollView else { return }
        detach()
        self.scrollView = scrollView
        scrollView.addGestureRecognizer(pinch)
        scrollView.addGestureRecognizer(pan)
        scrollView.addGestureRecognizer(touchSequence)
        scrollView.panGestureRecognizer.require(toFail: pan)
        scrollObservation = scrollView.observe(\.contentOffset) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self, self.isZoomed() else { return }
                self.onViewportChange(self.viewport)
            }
        }
    }

    func detach() {
        isPinching = false
        isPanning = false
        restoreScrollPan()
        scrollObservation = nil
        pinch.view?.removeGestureRecognizer(pinch)
        pan.view?.removeGestureRecognizer(pan)
        touchSequence.view?.removeGestureRecognizer(touchSequence)
        scrollView = nil
    }

    func resetIfNeeded(for id: AnyHashable) {
        defer { resetID = id }
        guard let resetID, resetID != id else { return }
        resetGestures()
    }

    func updateScenePhase(_ phase: ScenePhase) {
        defer { scenePhase = phase }
        guard let scenePhase, scenePhase != phase else { return }
        if scenePhase == .active { resetGestures() }
        if phase == .active { settleIdleOverscroll() }
    }

    private func resetGestures() {
        isResetting = true
        pinch.isEnabled = false
        pan.isEnabled = false
        isPinching = false
        isPanning = false
        restoreScrollPan()
        pinch.isEnabled = true
        pan.isEnabled = true
        isResetting = false
    }

    private var viewport: CGRect {
        guard let anchor, let scrollView else { return .zero }
        let visible = anchor.bounds.intersection(anchor.convert(scrollView.bounds, from: scrollView))
        return visible.isNull ? anchor.bounds : visible
    }

    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        handlePinch(state: gesture.state, scale: gesture.scale, location: gesture.location(in: anchor))
    }

    func handlePinch(state: UIGestureRecognizer.State, scale: CGFloat, location: CGPoint) {
        guard !isResetting, state == .began || isPinching else { return }
        if state == .began {
            isPinching = true
            suppressScrollPan()
            onTapSuppressionChange(true)
        }
        onPinch(state, scale, location, viewport)
        if state == .ended || state == .cancelled || state == .failed {
            isPinching = false
            restoreScrollPan()
        }
        onScrollLockChange(isPinching || isPanning)
    }

    func touchSequenceBegan() {
        onTapSuppressionChange(false)
    }

    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        handlePan(state: gesture.state, translation: gesture.translation(in: gesture.view))
    }

    func handlePan(state: UIGestureRecognizer.State, translation: CGPoint) {
        guard !isResetting, state == .began || isPanning else { return }
        if state == .began {
            isPanning = true
            suppressScrollPan()
        }
        if !isPinching { onPan(state, translation, viewport) }
        if state == .ended || state == .cancelled || state == .failed {
            isPanning = false
            restoreScrollPan()
        }
        onScrollLockChange(isPinching || isPanning)
    }

    // SwiftUI applies `.scrollDisabled` only on its next update, so the outer pan is
    // also switched off here to stop a scroll that began in this same touch sequence.
    private func suppressScrollPan() {
        guard let scrollView, scrollView.panGestureRecognizer.isEnabled else { return }
        restoresScrollPan = true
        scrollView.panGestureRecognizer.isEnabled = false
    }

    private func restoreScrollPan() {
        guard !isPinching, !isPanning, restoresScrollPan else { return }
        restoresScrollPan = false
        scrollView?.panGestureRecognizer.isEnabled = true
        settleIdleOverscroll()
    }

    // Taking over a drag can interrupt UIKit's bounce at either edge of the calendar.
    private func settleIdleOverscroll() {
        guard let scrollView, !scrollView.isTracking, !scrollView.isDragging, !scrollView.isDecelerating,
              scrollView.refreshControl?.isRefreshing != true,
              scrollView.bounds.height > 0, scrollView.contentSize.height > 0 else { return }
        let insets = scrollView.adjustedContentInset
        let top = -insets.top
        let bottom = max(top, scrollView.contentSize.height - scrollView.bounds.height + insets.bottom)
        let y = scrollView.contentOffset.y
        guard y < top || y > bottom else { return }
        scrollView.contentOffset.y = min(max(y, top), bottom)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let anchor, anchor.bounds.contains(gestureRecognizer.location(in: anchor)) else { return false }
        return gestureRecognizer === pinch || (isZoomed() && !isPinching)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // SwiftUI buttons and the enclosing scroll view may claim their touches
        // before the two-finger pinch begins. The pinch takes over scrolling in .began.
        gestureRecognizer === pinch || otherGestureRecognizer === pinch
    }
}

/// Reports the first touch of each new touch sequence without ever recognizing, so it
/// never delays, cancels or excludes the scroll view's own gestures and SwiftUI taps.
final class DPTouchSequenceObserver: UIGestureRecognizer {
    private let onSequenceBegan: () -> Void

    init(onSequenceBegan: @escaping () -> Void) {
        self.onSequenceBegan = onSequenceBegan
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        if (event.allTouches ?? touches).allSatisfy({ $0.phase == .began }) { onSequenceBegan() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        failWhenAllTouchesLift(event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        failWhenAllTouchesLift(event)
    }

    private func failWhenAllTouchesLift(_ event: UIEvent) {
        let lifted = (event.allTouches ?? []).allSatisfy { $0.phase == .ended || $0.phase == .cancelled }
        if lifted { state = .failed }
    }
}
