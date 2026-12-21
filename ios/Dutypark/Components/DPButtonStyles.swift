import SwiftUI

/// Roles shared by every `DP*ButtonStyle`, used to pick their press haptic.
nonisolated enum DPButtonRole {
    case primary
    case success
    case destructive
    case secondary
    case outline
}

/// Impacts use `impact(flexibility:intensity:)` because `impact(weight:)` plays
/// `.light`, `.medium` and `.heavy` as the same light tap on the current SDK.
nonisolated enum DPButtonFeedback {
    static let destructiveWarning = SensoryFeedback.warning

    static let routineImpact = SensoryFeedback.impact(flexibility: .soft, intensity: 0.6)

    static func feedback(for role: DPButtonRole) -> SensoryFeedback {
        switch role {
        case .destructive:
            return destructiveWarning
        case .primary, .success, .secondary, .outline:
            return routineImpact
        }
    }

    /// Fires on press-down only: on release the action has already run.
    static func firesOnPress(isEnabled: Bool, wasPressed: Bool, isPressed: Bool) -> Bool {
        isEnabled && !wasPressed && isPressed
    }
}

/// Haptic for any change to the friend-tag selection: card, chip or clear-all.
nonisolated enum DPFriendTagFeedback {
    static func feedback(
        isEnabled: Bool,
        previous: Set<MemberID>,
        current: Set<MemberID>
    ) -> SensoryFeedback? {
        guard isEnabled, previous != current else { return nil }
        return current.count > previous.count ? .selection : DPButtonFeedback.routineImpact
    }
}

private struct DPSolidButtonStyle: ButtonStyle {
    let role: DPButtonRole
    let background: Color
    let pressedBackground: Color
    let isEnabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        let enabled = isEnabled
        return configuration.label
            .font(DPTypography.bodyMedium)
            .foregroundStyle(DPColor.textOnDark)
            .padding(.horizontal, DPChrome.controlHorizontalPadding)
            .frame(
                minWidth: DPSize.minimumTouchTarget,
                minHeight: DPSize.minimumTouchTarget
            )
            .background(
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .fill(configuration.isPressed ? pressedBackground : background)
            )
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : DPChrome.disabledOpacity)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .sensoryFeedback(
                DPButtonFeedback.feedback(for: role),
                trigger: configuration.isPressed
            ) { wasPressed, isPressed in
                DPButtonFeedback.firesOnPress(
                    isEnabled: enabled,
                    wasPressed: wasPressed,
                    isPressed: isPressed
                )
            }
    }
}

struct DPPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        DPSolidButtonStyle(
            role: .primary,
            background: DPColor.accent,
            pressedBackground: DPColor.accentHover,
            isEnabled: isEnabled
        )
            .makeBody(configuration: configuration)
    }
}

struct DPSuccessButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        DPSolidButtonStyle(
            role: .success,
            background: DPColor.success,
            pressedBackground: DPColor.successHover,
            isEnabled: isEnabled
        )
            .makeBody(configuration: configuration)
    }
}

struct DPDestructiveButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        DPSolidButtonStyle(
            role: .destructive,
            background: DPColor.danger,
            pressedBackground: DPColor.dangerHover,
            isEnabled: isEnabled
        )
            .makeBody(configuration: configuration)
    }
}

struct DPSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let enabled = isEnabled
        return configuration.label
            .font(DPTypography.bodyMedium)
            .foregroundStyle(DPColor.textPrimary)
            .padding(.horizontal, DPChrome.controlHorizontalPadding)
            .frame(
                minWidth: DPSize.minimumTouchTarget,
                minHeight: DPSize.minimumTouchTarget
            )
            .background(
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .fill(configuration.isPressed ? DPColor.backgroundHover : DPColor.backgroundTertiary)
            )
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : DPChrome.disabledOpacity)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .sensoryFeedback(
                DPButtonFeedback.feedback(for: .secondary),
                trigger: configuration.isPressed
            ) { wasPressed, isPressed in
                DPButtonFeedback.firesOnPress(
                    isEnabled: enabled,
                    wasPressed: wasPressed,
                    isPressed: isPressed
                )
            }
    }
}

struct DPOutlineButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let enabled = isEnabled
        return configuration.label
            .font(DPTypography.bodyMedium)
            .foregroundStyle(DPColor.textSecondary)
            .padding(.horizontal, DPChrome.controlHorizontalPadding)
            .frame(
                minWidth: DPSize.minimumTouchTarget,
                minHeight: DPSize.minimumTouchTarget
            )
            .background(
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .fill(configuration.isPressed ? DPColor.backgroundHover : DPColor.backgroundPrimary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .stroke(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
            )
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : DPChrome.disabledOpacity)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .sensoryFeedback(
                DPButtonFeedback.feedback(for: .outline),
                trigger: configuration.isPressed
            ) { wasPressed, isPressed in
                DPButtonFeedback.firesOnPress(
                    isEnabled: enabled,
                    wasPressed: wasPressed,
                    isPressed: isPressed
                )
            }
    }
}

struct DPCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    let padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(DPColor.backgroundCard)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            .overlay(
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .stroke(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
            )
            .shadow(
                color: .black.opacity(DPChrome.shadowOpacity(for: colorScheme)),
                radius: 1,
                x: 0,
                y: 1
            )
    }
}

struct DPInputChromeModifier: ViewModifier {
    let isFocused: Bool
    let isInvalid: Bool
    let isDisabled: Bool

    private var borderColor: Color {
        if isInvalid { return DPColor.warning }
        if isFocused { return DPColor.accent }
        return DPColor.borderInput
    }

    func body(content: Content) -> some View {
        content
            .font(DPTypography.body)
            .foregroundStyle(DPColor.textPrimary)
            .padding(.horizontal, DPChrome.inputHorizontalPadding)
            .padding(.vertical, DPChrome.inputVerticalPadding)
            .frame(minHeight: DPSize.minimumTouchTarget)
            .background(isDisabled ? DPColor.backgroundTertiary : DPColor.backgroundInput)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            .overlay {
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .stroke(borderColor, lineWidth: isFocused ? DPChrome.focusRingWidth : DPChrome.borderWidth)
            }
            .opacity(isDisabled ? DPChrome.disabledOpacity : 1)
    }
}

extension View {
    func dpCard(padding: CGFloat = DPSpacing.medium) -> some View {
        modifier(DPCardModifier(padding: padding))
    }

    func dpInputChrome(
        isFocused: Bool = false,
        isInvalid: Bool = false,
        isDisabled: Bool = false
    ) -> some View {
        modifier(
            DPInputChromeModifier(
                isFocused: isFocused,
                isInvalid: isInvalid,
                isDisabled: isDisabled
            )
        )
    }
}
