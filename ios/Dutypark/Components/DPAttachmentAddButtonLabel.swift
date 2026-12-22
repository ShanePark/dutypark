import SwiftUI

/// Label of the "Add attachment" menu. It stays on one line so a narrow form column (the
/// schedule editor's) does not wrap the title.
struct DPAttachmentAddButtonLabel: View {
    static let minimumHeight: CGFloat = 52

    let title: String

    var body: some View {
        HStack(spacing: DPSpacing.compact) {
            Image(systemName: "paperclip")
                .font(.system(size: DPSize.icon, weight: .semibold))
                .foregroundStyle(DPColor.accent)
                .frame(width: 32, height: 32)
                .background(DPColor.accentSoft)
                .clipShape(Circle())
                .accessibilityHidden(true)

            Text(verbatim: title)
                .font(DPTypography.bodyMedium)
                .foregroundStyle(DPColor.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.down")
                .font(.system(size: DPSize.iconSmall, weight: .semibold))
                .foregroundStyle(DPColor.textMuted)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, DPSpacing.compact)
        .frame(maxWidth: .infinity, minHeight: Self.minimumHeight, alignment: .leading)
        .background(DPColor.backgroundCard)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.standard)
                .stroke(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
        }
        .contentShape(Rectangle())
    }
}
