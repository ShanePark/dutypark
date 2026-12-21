import SwiftUI

/// For a destructive action that is not final, such as a detail's Delete that only opens
/// a confirmation; `DPDestructiveButtonStyle` is reserved for the confirming action.
/// `isTinted` adds the danger tint at rest, such as for leaving a shared to-do.
struct DPDestructiveOutlineButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var isTinted = false

    func makeBody(configuration: Configuration) -> some View {
        let enabled = isEnabled
        return configuration.label
            .font(DPTypography.bodyMedium)
            .foregroundStyle(DPColor.danger)
            .padding(.horizontal, DPChrome.controlHorizontalPadding)
            .frame(
                minWidth: DPSize.minimumTouchTarget,
                minHeight: DPSize.minimumTouchTarget
            )
            .background(
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .fill(restingOrPressedFill(isPressed: configuration.isPressed))
            )
            .overlay(
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .stroke(DPColor.dangerBorder, lineWidth: DPChrome.borderWidth)
            )
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : DPChrome.disabledOpacity)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .sensoryFeedback(
                DPButtonFeedback.feedback(for: .destructive),
                trigger: configuration.isPressed
            ) { wasPressed, isPressed in
                DPButtonFeedback.firesOnPress(
                    isEnabled: enabled,
                    wasPressed: wasPressed,
                    isPressed: isPressed
                )
            }
    }

    private func restingOrPressedFill(isPressed: Bool) -> Color {
        if isPressed {
            return isTinted ? DPColor.dangerSoftHover : DPColor.dangerSoft
        }
        return isTinted ? DPColor.dangerSoft : DPColor.backgroundPrimary
    }
}
