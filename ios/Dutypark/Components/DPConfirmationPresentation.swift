import SwiftUI

/// Dismiss closure from `DPModalOverlay`. It plays the dismissal animation before the
/// presentation state is reset.
typealias DPConfirmationDismiss = () -> Void

nonisolated struct DPConfirmationCopy: Equatable, Sendable {
    let title: String
    let message: String
    let confirmTitle: String
    let cancelTitle: String
    let isDestructive: Bool

    init(
        title: String,
        message: String,
        confirmTitle: String,
        cancelTitle: String,
        isDestructive: Bool = false
    ) {
        self.title = title
        self.message = message
        self.confirmTitle = confirmTitle
        self.cancelTitle = cancelTitle
        self.isDestructive = isDestructive
    }
}

private struct DPConfirmationCover: View {
    let copy: DPConfirmationCopy
    let isWorking: Bool
    let closeOnBackdrop: Bool
    let canDismiss: Bool
    let finishDismissal: () -> Void
    let cancel: ((@escaping DPConfirmationDismiss) -> Void)?
    let confirm: (@escaping DPConfirmationDismiss) -> Void

    var body: some View {
        DPModalOverlay(
            maximumContentWidth: DPConfirmationPanel.maximumWidth,
            onDismiss: finishDismissal,
            closeOnBackdrop: closeOnBackdrop,
            canDismiss: canDismiss,
            // A backdrop tap or VoiceOver escape cancels the confirmation, so it stays
            // silent; the buttons already play their own press haptic.
            dismissHaptic: nil
        ) { availableSize, dismiss in
            DPConfirmationPanel(
                title: copy.title,
                message: copy.message,
                confirmTitle: copy.confirmTitle,
                cancelTitle: copy.cancelTitle,
                isDestructive: copy.isDestructive,
                isWorking: isWorking,
                maximumHeight: availableSize.height,
                cancel: {
                    if let cancel {
                        cancel(dismiss)
                    } else {
                        dismiss()
                    }
                },
                confirm: { confirm(dismiss) }
            )
        }
        .interactiveDismissDisabled(!canDismiss)
    }
}

extension View {
    /// - Parameters:
    ///   - isWorking: Shows a spinner in the confirm button and disables both buttons.
    ///     System dialogs cannot do this, which is why the app has its own panel.
    ///   - finishDismissal: Runs after the dismissal animation. Defaults to clearing
    ///     `isPresented`.
    ///   - cancel: Defaults to dismissing.
    ///   - confirm: Must call the dismiss closure to close the panel.
    func dpConfirmation(
        isPresented: Binding<Bool>,
        copy: DPConfirmationCopy,
        isWorking: Bool = false,
        closeOnBackdrop: Bool = true,
        canDismiss: Bool = true,
        finishDismissal: (() -> Void)? = nil,
        cancel: ((@escaping DPConfirmationDismiss) -> Void)? = nil,
        confirm: @escaping (@escaping DPConfirmationDismiss) -> Void
    ) -> some View {
        fullScreenCover(isPresented: isPresented) {
            DPConfirmationCover(
                copy: copy,
                isWorking: isWorking,
                closeOnBackdrop: closeOnBackdrop,
                canDismiss: canDismiss,
                finishDismissal: {
                    if let finishDismissal {
                        finishDismissal()
                    } else {
                        isPresented.wrappedValue = false
                    }
                },
                cancel: cancel,
                confirm: confirm
            )
        }
    }

    func dpConfirmation<Item: Identifiable>(
        item: Binding<Item?>,
        copy: @escaping (Item) -> DPConfirmationCopy,
        isWorking: Bool = false,
        closeOnBackdrop: Bool = true,
        canDismiss: Bool = true,
        finishDismissal: (() -> Void)? = nil,
        cancel: ((@escaping DPConfirmationDismiss) -> Void)? = nil,
        confirm: @escaping (Item, @escaping DPConfirmationDismiss) -> Void
    ) -> some View {
        fullScreenCover(item: item) { value in
            DPConfirmationCover(
                copy: copy(value),
                isWorking: isWorking,
                closeOnBackdrop: closeOnBackdrop,
                canDismiss: canDismiss,
                finishDismissal: {
                    if let finishDismissal {
                        finishDismissal()
                    } else {
                        item.wrappedValue = nil
                    }
                },
                cancel: cancel,
                confirm: { dismiss in confirm(value, dismiss) }
            )
        }
    }
}
