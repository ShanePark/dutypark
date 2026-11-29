import SwiftUI

/// A save or submit failure shown inline at the top of a modal footer, above the
/// buttons, so the user's input stays in place.
struct DPInlineErrorMessage: View {
    static let systemImage = "exclamationmark.circle.fill"

    let message: String

    init(_ message: String) {
        self.message = message
    }

    var body: some View {
        Label {
            Text(verbatim: message)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: Self.systemImage)
                .accessibilityHidden(true)
        }
        .font(DPTypography.supporting)
        .foregroundStyle(DPColor.danger)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("dp.inlineError")
        .onAppear { announce(message) }
        .onChange(of: message) { _, newMessage in announce(newMessage) }
    }

    private func announce(_ message: String) {
        AccessibilityNotification.Announcement(message).post()
    }
}
