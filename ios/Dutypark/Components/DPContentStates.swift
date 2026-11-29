import SwiftUI

/// Loading and error states take copy the caller has already localized. `Text(verbatim:)`
/// keeps that text from being looked up again as a key or rendered as Markdown.
struct DPLoadingState: View {
    let label: String

    var body: some View {
        VStack(spacing: DPSpacing.small) {
            ProgressView()
                .tint(DPColor.accent)
            Text(verbatim: label)
                .font(DPTypography.supporting)
                .foregroundStyle(DPColor.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(DPSpacing.medium)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("state.loading")
    }
}

struct DPErrorState: View {
    let title: String
    let message: String?
    let retryTitle: String?
    let retryAction: (() -> Void)?

    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 32

    init(
        title: String,
        message: String? = nil,
        retryTitle: String? = nil,
        retryAction: (() -> Void)? = nil
    ) {
        self.title = title
        self.message = message
        self.retryTitle = retryTitle
        self.retryAction = retryAction
    }

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(verbatim: title)
                    .font(DPTypography.heading)
                    .foregroundStyle(DPColor.textPrimary)
            } icon: {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: iconSize))
                    .foregroundStyle(DPColor.danger)
                    .accessibilityHidden(true)
            }
        } description: {
            if let message {
                Text(verbatim: message)
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.textSecondary)
            }
        } actions: {
            if let retryTitle, let retryAction {
                Button(action: retryAction) {
                    Text(verbatim: retryTitle)
                }
                    .buttonStyle(DPPrimaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("state.error")
    }
}
