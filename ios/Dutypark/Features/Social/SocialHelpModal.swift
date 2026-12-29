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
            DPHelpSection(message: social("social.help.reorder.body")) {
                FriendOrderGrip()
            }
            Divider()
            DPHelpSection(message: social("social.help.save.body")) {
                Image(systemName: "arrow.triangle.2.circlepath")
            }
        }
    }
}
