import SwiftUI

/// Timing and geometry of hold-to-reorder: the ring that fills during the press and the
/// lifted card. Drag surfaces must take their press threshold from here, or the ring does
/// not finish exactly when the card lifts.
nonisolated enum DPDragActivation {
    static let pressDuration: TimeInterval = 0.35

    /// Becomes the recognizer's `allowableMovement`.
    static let maximumPressMovement: CGFloat = 10

    /// Keeps a tap or the start of a scroll from flashing the ring. The fill still starts at
    /// touch down, so the arc is already part-way round when it appears.
    static let ringAppearDelay: TimeInterval = 0.1
    static let ringFadeDuration: TimeInterval = 0.12
    static let ringDiameter: CGFloat = 38
    static let ringLineWidth: CGFloat = 3
    static let ringRestingScale: CGFloat = 0.7

    static let liftScale: CGFloat = 1.05
    static let liftRingWidth: CGFloat = 2.5
    static let liftGlowRadius: CGFloat = 10
    static let liftGlowOpacity: Double = 0.3
    static let liftShadowRadius: CGFloat = 16
    static let liftShadowOpacity: Double = 0.22
    static let liftShadowOffsetY: CGFloat = 8

    static let sourceSlotFillOpacity: Double = 0.06
    static let sourceSlotStrokeOpacity: Double = 0.45
    static let sourceSlotStrokeWidth: CGFloat = 2
    static let sourceSlotDash: [CGFloat] = [6, 4]

    static var progressWhenRingAppears: Double {
        ringAppearDelay / pressDuration
    }
}

struct DPPressProgressRing: View {
    let progress: Double
    let tint: Color

    var body: some View {
        ZStack {
            Circle()
                .fill(DPColor.backgroundCard)
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)

            Circle()
                .strokeBorder(tint.opacity(0.2), lineWidth: DPDragActivation.ringLineWidth)

            Circle()
                .inset(by: DPDragActivation.ringLineWidth / 2)
                .trim(from: 0, to: progress)
                .stroke(
                    tint,
                    style: StrokeStyle(lineWidth: DPDragActivation.ringLineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
        .frame(width: DPDragActivation.ringDiameter, height: DPDragActivation.ringDiameter)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Has no gesture of its own: an extra `DragGesture` on the card competes with the enclosing
/// scroll view and breaks both scrolling and the reorder drag. The reorder recognizer
/// reports the press instead.
private struct DPPressProgressModifier: ViewModifier {
    let isPressing: Bool
    let isDragging: Bool
    let tint: Color

    @State private var progress: Double = 0
    @State private var ringOpacity: Double = 0
    @State private var isCountingDown = false

    func body(content: Content) -> some View {
        content
            .overlay {
                // Always in the tree: a ring inserted after the `progress` animation started
                // would snap straight to full.
                DPPressProgressRing(progress: progress, tint: tint)
                    .scaleEffect(
                        DPDragActivation.ringRestingScale
                            + (1 - DPDragActivation.ringRestingScale) * ringOpacity
                    )
                    .opacity(ringOpacity)
            }
            .onChange(of: isPressing) { _, isPressing in
                if isPressing { beginPress() } else { endPress() }
            }
            .onChange(of: isDragging) { _, isDragging in
                if isDragging { endPress() }
            }
    }

    private func beginPress() {
        guard !isDragging else { return }
        isCountingDown = true
        progress = 0
        ringOpacity = 0

        withAnimation(
            .easeOut(duration: DPDragActivation.ringFadeDuration)
                .delay(DPDragActivation.ringAppearDelay)
        ) {
            ringOpacity = 1
        }

        withAnimation(
            .linear(duration: DPDragActivation.pressDuration),
            completionCriteria: .logicallyComplete
        ) {
            progress = 1
        } completion: {
            // The card has lifted by now.
            endPress()
        }
    }

    private func endPress() {
        guard isCountingDown else { return }
        isCountingDown = false
        withAnimation(.easeOut(duration: DPDragActivation.ringFadeDuration)) {
            ringOpacity = 0
            progress = 0
        }
    }
}

extension View {
    /// Fills a ring over this item while a reorder press is held on it. `isPressing` must
    /// come from the surface's own reorder recognizer.
    func dpPressProgress(
        isPressing: Bool,
        isDragging: Bool,
        tint: Color
    ) -> some View {
        modifier(DPPressProgressModifier(isPressing: isPressing, isDragging: isDragging, tint: tint))
    }

    /// Highlights the card under the finger once the press has become a drag.
    func dpDragLift(tint: Color, cornerRadius: CGFloat) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(tint, lineWidth: DPDragActivation.liftRingWidth)
                .allowsHitTesting(false)
        }
        .shadow(
            color: tint.opacity(DPDragActivation.liftGlowOpacity),
            radius: DPDragActivation.liftGlowRadius
        )
        .shadow(
            color: .black.opacity(DPDragActivation.liftShadowOpacity),
            radius: DPDragActivation.liftShadowRadius,
            y: DPDragActivation.liftShadowOffsetY
        )
        .scaleEffect(DPDragActivation.liftScale)
    }

    /// The gap a lifted card leaves behind, drawn as a dashed slot.
    func dpDragSourceSlot(isLifted: Bool, tint: Color, cornerRadius: CGFloat) -> some View {
        opacity(isLifted ? 0 : 1)
            .overlay {
                if isLifted {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(tint.opacity(DPDragActivation.sourceSlotFillOpacity))
                        .overlay {
                            RoundedRectangle(cornerRadius: cornerRadius)
                                .stroke(
                                    tint.opacity(DPDragActivation.sourceSlotStrokeOpacity),
                                    style: StrokeStyle(
                                        lineWidth: DPDragActivation.sourceSlotStrokeWidth,
                                        dash: DPDragActivation.sourceSlotDash
                                    )
                                )
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
    }
}
