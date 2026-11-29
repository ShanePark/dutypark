import SwiftUI

/// Which header controls are shown and tappable.
///
/// While `isWorking`, a progress indicator replaces the X and the back button is
/// locked as well, so an in-flight save cannot be abandoned from the header.
nonisolated struct DPModalHeaderControlState: Equatable, Sendable {
    let showsBack: Bool
    let isBackEnabled: Bool
    let showsProgress: Bool
    let isCloseEnabled: Bool

    init(hasBack: Bool, isBackDisabled: Bool, isCloseDisabled: Bool, isWorking: Bool) {
        showsBack = hasBack
        isBackEnabled = hasBack && !isBackDisabled && !isWorking
        showsProgress = isWorking
        isCloseEnabled = !isCloseDisabled && !isWorking
    }
}

/// Shared header for custom modals presented with `DPModalOverlay` + `DPModalPanel`.
///
/// The X only reports the tap through `onClose`; the presenting view keeps its own
/// discard checks, dismissal guards and haptics.
struct DPModalHeader<Title: View, Accessory: View>: View {
    private let onBack: (() -> Void)?
    private let controls: DPModalHeaderControlState
    private let onClose: () -> Void
    private let title: Title
    private let accessory: Accessory
    private let hasAccessory: Bool

    init(
        onBack: (() -> Void)? = nil,
        isBackDisabled: Bool = false,
        isCloseDisabled: Bool = false,
        isWorking: Bool = false,
        onClose: @escaping () -> Void,
        @ViewBuilder title: () -> Title,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.onBack = onBack
        self.controls = DPModalHeaderControlState(
            hasBack: onBack != nil,
            isBackDisabled: isBackDisabled,
            isCloseDisabled: isCloseDisabled,
            isWorking: isWorking
        )
        self.onClose = onClose
        self.title = title()
        self.accessory = accessory()
        self.hasAccessory = Accessory.self != EmptyView.self
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            HStack(spacing: DPSpacing.extraSmall) {
                if controls.showsBack {
                    backButton
                }

                title
                    .font(DPTypography.heading)
                    .foregroundStyle(DPColor.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)

                trailingControl
            }

            if hasAccessory {
                accessory
            }
        }
        // The 17pt glyphs sit centred in 44pt hit areas, so the outer padding is reduced
        // where a control meets the edge to keep the glyph optically aligned with the title.
        .padding(.leading, controls.showsBack ? DPSpacing.extraSmall : DPSpacing.medium)
        .padding(.trailing, DPSpacing.extraSmall)
        .padding(.vertical, DPSpacing.small)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DPColor.backgroundTertiary)
    }

    private var backButton: some View {
        Button {
            onBack?()
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 17, weight: .semibold))
                .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(DPColor.textPrimary)
        .opacity(controls.isBackEnabled ? 1 : DPChrome.disabledOpacity)
        .disabled(!controls.isBackEnabled)
        .accessibilityLabel(Text("common.modal.back"))
    }

    @ViewBuilder
    private var trailingControl: some View {
        if controls.showsProgress {
            ProgressView()
                .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
        } else {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(DPColor.textPrimary)
            .opacity(controls.isCloseEnabled ? 1 : DPChrome.disabledOpacity)
            .disabled(!controls.isCloseEnabled)
            .accessibilityLabel(Text("common.modal.close"))
        }
    }
}

extension DPModalHeader where Accessory == EmptyView {
    init(
        onBack: (() -> Void)? = nil,
        isBackDisabled: Bool = false,
        isCloseDisabled: Bool = false,
        isWorking: Bool = false,
        onClose: @escaping () -> Void,
        @ViewBuilder title: () -> Title
    ) {
        self.init(
            onBack: onBack,
            isBackDisabled: isBackDisabled,
            isCloseDisabled: isCloseDisabled,
            isWorking: isWorking,
            onClose: onClose,
            title: title,
            accessory: { EmptyView() }
        )
    }
}

extension DPModalHeader where Title == Text {
    init(
        _ title: Text,
        onBack: (() -> Void)? = nil,
        isBackDisabled: Bool = false,
        isCloseDisabled: Bool = false,
        isWorking: Bool = false,
        onClose: @escaping () -> Void,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            onBack: onBack,
            isBackDisabled: isBackDisabled,
            isCloseDisabled: isCloseDisabled,
            isWorking: isWorking,
            onClose: onClose,
            title: { title },
            accessory: accessory
        )
    }
}

extension DPModalHeader where Title == Text, Accessory == EmptyView {
    init(
        _ title: Text,
        onBack: (() -> Void)? = nil,
        isBackDisabled: Bool = false,
        isCloseDisabled: Bool = false,
        isWorking: Bool = false,
        onClose: @escaping () -> Void
    ) {
        self.init(
            onBack: onBack,
            isBackDisabled: isBackDisabled,
            isCloseDisabled: isCloseDisabled,
            isWorking: isWorking,
            onClose: onClose,
            title: { title },
            accessory: { EmptyView() }
        )
    }
}
