import SwiftUI

/// The year half of `DPDateFieldMenu`. A system menu always opens at its first row, which is 50
/// years before the selected one, so the years open in a list that is already scrolled.
struct DPDateFieldYearMenu: View {
    @Binding var selection: Int
    let options: Range<Int>
    let locale: Locale
    let headerControlHeight: CGFloat

    @State private var isPresented = false

    var body: some View {
        let current = Self.label(for: selection, locale: locale)
        Button {
            isPresented.toggle()
        } label: {
            DPDateFieldMenuLabel(
                title: current,
                showsChevron: options.count > 1,
                height: headerControlHeight
            )
        }
        .buttonStyle(.plain)
        .disabled(options.count < 2)
        .accessibilityLabel(DPDateFieldLocalization.text("datePicker.chooseYear", locale: locale))
        .accessibilityValue(current)
        .popover(
            isPresented: $isPresented,
            attachmentAnchor: .rect(.bounds),
            arrowEdge: .top
        ) {
            DPDateFieldYearList(selection: selection, options: options, locale: locale, onSelect: select)
                .presentationCompactAdaptation(.popover)
        }
    }

    /// The bindings own the haptic, so choosing the current year stays silent.
    private func select(_ year: Int) {
        isPresented = false
        guard year != selection else { return }
        selection = year
    }

    static func label(for year: Int, locale: Locale) -> String {
        let date = CalendarDateSupport.calendar.date(from: DateComponents(year: year, month: 1, day: 1))
        return date?.formatted(.dateTime.year().locale(locale)) ?? String(year)
    }
}

struct DPDateFieldYearList: View {
    /// The half row shows that the list scrolls.
    static let visibleRows: CGFloat = 6.5

    let selection: Int
    let options: Range<Int>
    let locale: Locale
    let onSelect: (Int) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(options, id: \.self) { year in
                        row(year)
                    }
                }
                .padding(DPSpacing.small)
            }
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
        }
        .frame(
            width: 160,
            height: min(CGFloat(options.count), Self.visibleRows) * DPSize.minimumTouchTarget + DPSpacing.small * 2
        )
        .background(DPColor.backgroundCard)
    }

    private func row(_ year: Int) -> some View {
        let isSelected = year == selection
        return Button {
            onSelect(year)
        } label: {
            HStack(spacing: DPSpacing.small) {
                Text(verbatim: DPDateFieldYearMenu.label(for: year, locale: locale))
                    .font(DPTypography.label)
                    .foregroundStyle(DPColor.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: DPSize.iconSmall, weight: .bold))
                        .foregroundStyle(DPColor.accent)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, DPSpacing.small)
            .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget, alignment: .leading)
            .background(isSelected ? DPColor.accentSoft : DPColor.backgroundCard)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Shared with the month menu, so both halves of the header look the same.
struct DPDateFieldMenuLabel: View {
    let title: String
    let showsChevron: Bool
    let height: CGFloat

    var body: some View {
        HStack(spacing: DPSpacing.extraSmall) {
            Text(verbatim: title)
                .font(DPFont.bold(size: DPDateFieldLayout.monthTitleFontSize, relativeTo: .subheadline))
                .foregroundStyle(DPColor.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: DPDateFieldLayout.weekdayFontSize, weight: .semibold))
                    .foregroundStyle(DPColor.textSecondary)
            }
        }
        .padding(.horizontal, DPSpacing.extraSmall)
        .frame(minWidth: DPSize.minimumTouchTarget, minHeight: height)
        .contentShape(Rectangle())
    }
}
