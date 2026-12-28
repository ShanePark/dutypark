import SwiftUI

/// The panel a `DPHelpButton` opens, presented inside `DPModalOverlay`.
struct DPHelpModal<Content: View>: View {
    let title: String
    let maximumHeight: CGFloat
    let dismiss: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        DPModalPanel(
            maximumPanelHeight: min(
                maximumHeight * DPHelpChrome.maximumPanelHeightRatio,
                DPHelpChrome.maximumPanelHeight
            )
        ) {
            header
        } content: {
            VStack(alignment: .leading, spacing: DPSpacing.large) {
                content()
            }
            .padding(DPSpacing.medium)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        DPModalHeader(onClose: dismiss) {
            HStack(spacing: DPSpacing.small) {
                Image(systemName: DPHelpChrome.systemImage)
                    .font(.system(size: DPHelpChrome.iconSize, weight: .semibold))
                    .foregroundStyle(DPColor.accent)
                    .accessibilityHidden(true)

                Text(verbatim: title)
            }
        }
    }
}

enum DPHelpSectionLayout {
    static let iconSize: CGFloat = 36
}

struct DPHelpSection: View {
    let systemImage: String
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: DPSpacing.compact) {
            Image(systemName: systemImage)
                .foregroundStyle(DPColor.accent)
                .frame(width: DPHelpSectionLayout.iconSize, height: DPHelpSectionLayout.iconSize)
                .background(DPColor.backgroundTertiary, in: RoundedRectangle(cornerRadius: DPRadius.standard))
                .accessibilityHidden(true)
            Text(verbatim: message)
                .font(DPTypography.body)
                .foregroundStyle(DPColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
