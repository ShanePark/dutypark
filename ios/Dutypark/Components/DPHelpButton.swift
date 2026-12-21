import SwiftUI

enum DPHelpChrome {
    static let systemImage = "info.circle"
    static let iconSize = DPSize.icon

    /// Share of the height the overlay offers; the fixed cap applies on tall devices.
    static let maximumPanelHeightRatio: CGFloat = 0.9
    static let maximumPanelHeight: CGFloat = 720

    static let pressedOpacity: Double = 0.55
}

private struct DPHelpButtonStyle: ButtonStyle {
    let inNavigationBar: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let enabled = isEnabled
        // A bar item already supplies the 44pt target; framing the glyph inside it pads
        // the item twice and leaves the screen's title too little room to stay centred.
        let minimumTarget: CGFloat? = inNavigationBar ? nil : DPSize.minimumTouchTarget
        return configuration.label
            .font(.system(size: DPHelpChrome.iconSize, weight: .medium))
            .foregroundStyle(DPColor.accent)
            .frame(minWidth: minimumTarget, minHeight: minimumTarget)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? DPHelpChrome.pressedOpacity : 1)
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

/// Opens a screen's `DPHelpModal`. `label` names that panel for VoiceOver.
struct DPHelpButton: View {
    let label: String
    var inNavigationBar = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: DPHelpChrome.systemImage)
        }
        .buttonStyle(DPHelpButtonStyle(inNavigationBar: inNavigationBar))
        .accessibilityLabel(label)
    }
}
