import SwiftUI

nonisolated enum DPModalDismissSource: Equatable, Sendable {
    case backdrop
    case accessibilityEscape
    case content
}

nonisolated enum DPModalDismissAction: Equatable, Sendable {
    case ignore
    case request(DPModalDismissSource)
    case dismissImmediately
}

/// Only an immediate dismissal plays feedback: the presentation owner can still reject a
/// request.
nonisolated enum DPModalDismissFeedback {
    static func kind(
        for action: DPModalDismissAction,
        configured: DPHapticKind?
    ) -> DPHapticKind? {
        guard configured != nil else { return nil }
        guard case .dismissImmediately = action else { return nil }
        return configured
    }
}

nonisolated struct DPModalDismissPolicy: Sendable {
    let closeOnBackdrop: Bool
    let canDismiss: Bool
    let isDismissing: Bool

    func action(
        for source: DPModalDismissSource,
        hasRequestHandler: Bool
    ) -> DPModalDismissAction {
        guard allows(source) else { return .ignore }

        switch source {
        case .backdrop:
            return hasRequestHandler ? .request(source) : .dismissImmediately
        case .accessibilityEscape:
            return hasRequestHandler ? .request(source) : .dismissImmediately
        case .content:
            return .dismissImmediately
        }
    }

    func allows(_ source: DPModalDismissSource) -> Bool {
        guard canDismiss, !isDismissing else { return false }
        switch source {
        case .backdrop:
            return closeOnBackdrop
        case .accessibilityEscape, .content:
            return true
        }
    }
}

/// Web-style centered modal presentation used instead of the native bottom sheet.
struct DPModalOverlay<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false
    @State private var isDismissing = false

    let onDismiss: () -> Void
    let maximumContentWidth: CGFloat
    let closeOnBackdrop: Bool
    let canDismiss: Bool
    /// `true` when placed with `.overlay` instead of `.fullScreenCover`. In a cover only
    /// `.presentationBackground` can frost the app behind it; a material in the ZStack reads as
    /// flat grey. Inline, `.presentationBackground` is inert and the material must be in the ZStack.
    let isHostedInline: Bool
    /// Intercepts backdrop and VoiceOver escape requests without closing immediately.
    /// `closeOnBackdrop == false` suppresses backdrop requests; `canDismiss == false` suppresses all requests.
    let onDismissRequest: ((DPModalDismissSource) -> Void)?
    /// Played when a backdrop tap or VoiceOver escape closes the modal immediately. Content
    /// controls play their own.
    let dismissHaptic: DPHapticKind?
    /// Receives an authorized immediate-dismiss closure that bypasses `onDismissRequest`.
    private let content: (CGSize, @escaping () -> Void) -> Content

    init(
        maximumContentWidth: CGFloat = 512,
        onDismiss: @escaping () -> Void,
        closeOnBackdrop: Bool = true,
        canDismiss: Bool = true,
        isHostedInline: Bool = false,
        onDismissRequest: ((DPModalDismissSource) -> Void)? = nil,
        dismissHaptic: DPHapticKind? = .routine,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.onDismiss = onDismiss
        self.maximumContentWidth = maximumContentWidth
        self.closeOnBackdrop = closeOnBackdrop
        self.canDismiss = canDismiss
        self.isHostedInline = isHostedInline
        self.onDismissRequest = onDismissRequest
        self.dismissHaptic = dismissHaptic
        self.content = { _, _ in content() }
    }

    init(
        maximumContentWidth: CGFloat = 512,
        onDismiss: @escaping () -> Void,
        closeOnBackdrop: Bool = true,
        canDismiss: Bool = true,
        isHostedInline: Bool = false,
        onDismissRequest: ((DPModalDismissSource) -> Void)? = nil,
        dismissHaptic: DPHapticKind? = .routine,
        @ViewBuilder content: @escaping (CGSize) -> Content
    ) {
        self.onDismiss = onDismiss
        self.maximumContentWidth = maximumContentWidth
        self.closeOnBackdrop = closeOnBackdrop
        self.canDismiss = canDismiss
        self.isHostedInline = isHostedInline
        self.onDismissRequest = onDismissRequest
        self.dismissHaptic = dismissHaptic
        self.content = { size, _ in content(size) }
    }

    init(
        maximumContentWidth: CGFloat = 512,
        onDismiss: @escaping () -> Void,
        closeOnBackdrop: Bool = true,
        canDismiss: Bool = true,
        isHostedInline: Bool = false,
        onDismissRequest: ((DPModalDismissSource) -> Void)? = nil,
        dismissHaptic: DPHapticKind? = .routine,
        @ViewBuilder content: @escaping (CGSize, @escaping () -> Void) -> Content
    ) {
        self.onDismiss = onDismiss
        self.maximumContentWidth = maximumContentWidth
        self.closeOnBackdrop = closeOnBackdrop
        self.canDismiss = canDismiss
        self.isHostedInline = isHostedInline
        self.onDismissRequest = onDismissRequest
        self.dismissHaptic = dismissHaptic
        self.content = content
    }

    var body: some View {
        GeometryReader { proxy in
            let panelWidth = min(
                max(proxy.size.width - 32, 0),
                max(maximumContentWidth, 0)
            )
            let panelHeight = max(proxy.size.height - 32, 0)

            ZStack {
                DPColor.overlayScrim
                    .background {
                        if isHostedInline {
                            Rectangle()
                                .fill(DPChrome.overlayMaterial)
                                .opacity(DPChrome.overlayMaterialOpacity)
                        }
                    }
                    .opacity(isVisible ? 1 : 0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        dismiss(source: .backdrop)
                    }
                    .accessibilityHidden(true)

                content(CGSize(width: panelWidth, height: panelHeight)) {
                    dismiss(source: .content)
                }
                .frame(width: panelWidth)
                .background(DPColor.backgroundModal)
                .clipShape(RoundedRectangle(cornerRadius: DPRadius.extraLarge))
                .overlay {
                    RoundedRectangle(cornerRadius: DPRadius.extraLarge)
                        .stroke(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
                }
                .shadow(color: .black.opacity(0.24), radius: 24, y: 12)
                .padding(.vertical, DPSpacing.medium)
                .opacity(isVisible ? 1 : 0)
                .scaleEffect(reduceMotion || isVisible ? 1 : 0.97)
                .allowsHitTesting(!isDismissing)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .presentationBackground { presentationBackdrop }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) {
            dismiss(source: .accessibilityEscape)
        }
        .onAppear {
            withAnimation(presentationAnimation) {
                isVisible = true
            }
        }
    }

    @ViewBuilder
    private var presentationBackdrop: some View {
        if isHostedInline {
            Color.clear
        } else {
            Rectangle()
                .fill(DPChrome.overlayMaterial)
                .opacity(DPChrome.overlayMaterialOpacity)
        }
    }

    private var presentationAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: 0.18)
    }

    private func dismiss(source: DPModalDismissSource) {
        let policy = DPModalDismissPolicy(
            closeOnBackdrop: closeOnBackdrop,
            canDismiss: canDismiss,
            isDismissing: isDismissing
        )
        switch policy.action(
            for: source,
            hasRequestHandler: onDismissRequest != nil
        ) {
        case .ignore:
            return
        case let .request(source):
            onDismissRequest?(source)
            return
        case .dismissImmediately:
            // Content controls already play their own press haptic; a second one here would
            // double it.
            let configuredFeedback = source == .content ? nil : dismissHaptic
            dismissImmediately(
                feedback: DPModalDismissFeedback.kind(
                    for: .dismissImmediately,
                    configured: configuredFeedback
                )
            )
        }
    }

    private func dismissImmediately(feedback: DPHapticKind?) {
        if let feedback {
            DPHapticCenter.shared.emit(feedback)
        }

        isDismissing = true

        withAnimation(presentationAnimation) {
            isVisible = false
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 120 : 180))
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                onDismiss()
            }
        }
    }
}

@MainActor
func withoutPresentationAnimation(_ updates: () -> Void) {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction, updates)
}
