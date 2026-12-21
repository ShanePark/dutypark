import SwiftUI

struct SocialHelpModal: View {
    let maximumHeight: CGFloat
    let dismiss: () -> Void

    private let steps: [(icon: String, titleKey: String, bodyKey: String, tint: Color)] = [
        (
            "hand.draw",
            "social.help.reorder.title",
            "social.help.reorder.body",
            DPColor.accent
        ),
        ("checkmark.circle", "social.help.save.title", "social.help.save.body", DPColor.success),
    ]

    var body: some View {
        DPHelpModal(
            title: social("social.help.title"),
            maximumHeight: maximumHeight,
            dismiss: dismiss
        ) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                DPHelpSection(
                    systemImage: step.icon,
                    title: social(step.titleKey),
                    message: social(step.bodyKey),
                    tint: step.tint,
                    step: index + 1
                )
            }

            DPHelpNote(messages: [social("social.help.note")])
        }
    }
}
