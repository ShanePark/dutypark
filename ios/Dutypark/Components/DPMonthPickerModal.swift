import SwiftUI

/// The one year/month picker modal (B5): `DPModalHeader`, a year stepper, a
/// 4-column month grid and the footer [취소][이번 달]. Present it inside
/// `DPModalOverlay`; the host owns the data, so selection runs through async
/// closures and the modal closes once they finish.
///
/// Feedback: the year stepper ticks `.selection`, the footer buttons tick on
/// press through their button styles, and the month grid stays silent so the
/// host's `onSelect` decides whether the committed month change gives feedback.
struct DPMonthPickerModal: View {
    struct Labels {
        let title: String
        let cancel: String
        let currentMonth: String
        /// The grid label for a month number, for example "8월" or "8".
        let month: (Int) -> String
        /// VoiceOver labels for the year stepper, given the year it moves to.
        let previousYear: (Int) -> String
        let nextYear: (Int) -> String
    }

    /// The compact panel never takes more than this share of the overlay's height.
    static let maximumPanelHeightRatio: CGFloat = 0.9

    let selectedYear: Int
    let selectedMonth: Int
    /// The `DPModalOverlay` content height; the panel caps itself at `maximumPanelHeightRatio` of it.
    let availableHeight: CGFloat
    let labels: Labels
    let identifierPrefix: String
    let onDismissabilityChange: (Bool) -> Void
    let onSelect: (_ year: Int, _ month: Int) async -> Void
    let onCurrentMonth: () async -> Void
    let dismiss: () -> Void
    @State private var pickerYear: Int
    @State private var isSelecting = false

    init(
        selectedYear: Int,
        selectedMonth: Int,
        availableHeight: CGFloat,
        labels: Labels,
        identifierPrefix: String,
        onDismissabilityChange: @escaping (Bool) -> Void = { _ in },
        onSelect: @escaping (_ year: Int, _ month: Int) async -> Void,
        onCurrentMonth: @escaping () async -> Void,
        dismiss: @escaping () -> Void
    ) {
        self.selectedYear = selectedYear
        self.selectedMonth = selectedMonth
        self.availableHeight = availableHeight
        self.labels = labels
        self.identifierPrefix = identifierPrefix
        self.onDismissabilityChange = onDismissabilityChange
        self.onSelect = onSelect
        self.onCurrentMonth = onCurrentMonth
        self.dismiss = dismiss
        _pickerYear = State(initialValue: selectedYear)
    }

    var body: some View {
        DPModalPanel(maximumPanelHeight: availableHeight * Self.maximumPanelHeightRatio) {
            DPModalHeader(
                Text(verbatim: labels.title),
                isCloseDisabled: isSelecting,
                onClose: guardedDismiss
            )
        } content: {
            pickerBody
        } footer: {
            footerActions
        }
        .opacity(isSelecting ? DPChrome.disabledOpacity : 1)
        .onAppear { onDismissabilityChange(!isSelecting) }
        .onChange(of: isSelecting) { _, value in onDismissabilityChange(!value) }
        .onDisappear { onDismissabilityChange(true) }
        .accessibilityIdentifier(identifierPrefix)
    }

    private var pickerBody: some View {
        VStack(spacing: DPSpacing.medium) {
            HStack(spacing: DPSpacing.small) {
                yearStep(by: -1, systemImage: "chevron.left", label: labels.previousYear, identifier: "previousYear")
                Spacer(minLength: 0)
                Text(verbatim: String(pickerYear))
                    .font(DPTypography.sectionTitle)
                    .foregroundStyle(DPColor.textPrimary)
                Spacer(minLength: 0)
                yearStep(by: 1, systemImage: "chevron.right", label: labels.nextYear, identifier: "nextYear")
            }
            .foregroundStyle(DPColor.accent)
            .disabled(isSelecting)

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: DPSpacing.small), count: 4),
                spacing: DPSpacing.small
            ) {
                ForEach(1...12, id: \.self) { month in
                    monthButton(month)
                }
            }
        }
        .padding(DPSpacing.medium)
    }

    private func yearStep(
        by offset: Int,
        systemImage: String,
        label: (Int) -> String,
        identifier: String
    ) -> some View {
        Button {
            pickerYear += offset
            DPHapticCenter.shared.emit(.selection)
        } label: {
            Image(systemName: systemImage)
                .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label(pickerYear + offset))
        .accessibilityIdentifier("\(identifierPrefix).\(identifier)")
    }

    private func monthButton(_ month: Int) -> some View {
        let isSelected = pickerYear == selectedYear && month == selectedMonth
        return Button {
            select(month: month)
        } label: {
            Text(verbatim: labels.month(month))
                .font(DPTypography.label)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(isSelected ? DPColor.textOnDark : DPColor.textPrimary)
                .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget)
                .background(isSelected ? DPColor.accent : DPColor.backgroundTertiary)
                .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
                .overlay {
                    RoundedRectangle(cornerRadius: DPRadius.standard)
                        .stroke(isSelected ? DPColor.accent : DPColor.borderPrimary)
                }
        }
        .buttonStyle(.plain)
        .disabled(isSelecting)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("\(identifierPrefix).month.\(month)")
    }

    private var footerActions: some View {
        HStack(spacing: DPSpacing.small) {
            Button(action: guardedDismiss) {
                Text(verbatim: labels.cancel)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(DPOutlineButtonStyle())
            .disabled(isSelecting)
            .accessibilityIdentifier("\(identifierPrefix).cancel")

            Button {
                selectCurrentMonth()
            } label: {
                HStack(spacing: DPSpacing.extraSmall) {
                    if isSelecting { ProgressView().controlSize(.small) }
                    Text(verbatim: labels.currentMonth)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(DPPrimaryButtonStyle())
            .disabled(isSelecting)
            .accessibilityIdentifier("\(identifierPrefix).current")
        }
        .padding(DPSpacing.compact)
    }

    private func guardedDismiss() {
        guard !isSelecting else { return }
        dismiss()
    }

    private func select(month: Int) {
        guard !isSelecting else { return }
        isSelecting = true
        let year = pickerYear
        Task {
            await onSelect(year, month)
            dismiss()
        }
    }

    private func selectCurrentMonth() {
        guard !isSelecting else { return }
        isSelecting = true
        Task {
            await onCurrentMonth()
            dismiss()
        }
    }
}
