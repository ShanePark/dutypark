import SwiftUI

struct SocialHelpModal: View {
    let maximumHeight: CGFloat
    let dismiss: () -> Void

    var body: some View {
        DPHelpModal(
            title: social("social.help.title"),
            maximumHeight: maximumHeight,
            dismiss: dismiss
        ) {
            DPHelpSection(systemImage: "line.3.horizontal", message: social("social.help.reorder.body"))
            Divider()
            DPHelpSection(systemImage: "arrow.triangle.2.circlepath", message: social("social.help.save.body"))
        }
    }
}
