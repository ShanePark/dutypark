import SwiftUI

/// Label of the "Add attachment" menu. It stays on one line so a narrow form column (the
/// schedule editor's) does not wrap the title.
struct DPAttachmentAddButtonLabel: View {
    static let minimumHeight: CGFloat = 52

    let title: String
    var sizeLimit: String? = nil
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if let sizeLimit {
            compactLabel(sizeLimit)
        } else {
            standardLabel
        }
    }

    private func compactLabel(_ limit: String) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: DPSpacing.extraSmall))
            : AnyLayout(HStackLayout(spacing: DPSpacing.extraSmall))
        return layout {
            Label(title, systemImage: "square.and.arrow.up")
                .font(DPTypography.label)
                .foregroundStyle(DPColor.accent)
            if !dynamicTypeSize.isAccessibilitySize {
                Divider().frame(height: DPSize.iconSmall)
            }
            Text(verbatim: limit)
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.textSecondary)
        }
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, DPSpacing.small)
        .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget)
        .background(DPColor.backgroundTertiary, in: RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.standard)
                .strokeBorder(DPColor.borderPrimary, style: StrokeStyle(lineWidth: DPChrome.borderWidth, dash: [4, 3]))
        }
        .contentShape(Rectangle())
    }

    private var standardLabel: some View {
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
