import Foundation
import SwiftUI

/// `single` commits the tapped day and closes. `range` is anchored at a day the user cannot
/// move: a tap only *stages* an end, and the binding is not written until confirm.
nonisolated enum DPDateFieldMode: Equatable, Sendable {
    case single
    case range(anchor: DateOnly)
}

nonisolated enum DPDateFieldTap: Equatable, Sendable {
    case ignored
    case staged(DateOnly)
    case committed(DateOnly)
}

nonisolated enum DPDateFieldTodayAction: Equatable, Sendable {
    case ignored
    /// Only move the view to today's month.
    case navigate
    /// Pick today, exactly as a tap on its cell would.
    case commit(DateOnly)
}

/// Where the accessory goes when the caller decides. Rows that must look alike cannot each
/// decide for themselves, because a slightly wider row would stack while its neighbour does not;
/// they report what they need through `DPDateFieldAccessoryFitKey` and are handed one answer.
nonisolated enum DPDateFieldAccessoryLayout: Equatable, Sendable {
    /// On the date's line. A row with nothing to show reserves the column all the same, so every
    /// date box ends at the same edge.
    case beside(columnWidth: CGFloat)
    /// Under the date, at the accessory's own size; an empty accessory leaves no band.
    case below
}

/// Merged needs of the fields sharing a layout: widest date box, widest accessory, narrowest
/// row.
nonisolated struct DPDateFieldAccessoryFit: Equatable, Sendable {
    var fieldWidth: CGFloat = 0
    var accessoryWidth: CGFloat = 0
    /// Unmeasured until a row reports it.
    var availableWidth: CGFloat = .infinity

    func merged(with other: DPDateFieldAccessoryFit) -> DPDateFieldAccessoryFit {
        DPDateFieldAccessoryFit(
            fieldWidth: max(fieldWidth, other.fieldWidth),
            accessoryWidth: max(accessoryWidth, other.accessoryWidth),
            availableWidth: min(availableWidth, other.availableWidth)
        )
    }

    /// Beside only when the widest date and the widest accessory fit the narrowest row
    /// together; otherwise every row stacks. Until the rows are measured they stack.
    func layout(spacing: CGFloat) -> DPDateFieldAccessoryLayout {
        guard availableWidth.isFinite, fieldWidth > 0 else { return .below }
        let needed = fieldWidth + (accessoryWidth > 0 ? spacing + accessoryWidth : 0)
        return needed <= availableWidth ? .beside(columnWidth: accessoryWidth) : .below
    }
}

struct DPDateFieldAccessoryFitKey: PreferenceKey {
    static let defaultValue = DPDateFieldAccessoryFit()

    static func reduce(value: inout DPDateFieldAccessoryFit, nextValue: () -> DPDateFieldAccessoryFit) {
        value = value.merged(with: nextValue())
    }
}

nonisolated enum DPDateFieldHapticPolicy {
    static func selection(for tap: DPDateFieldTap) -> DPHapticKind? {
        switch tap {
        case .ignored:
            return nil
        case .staged, .committed:
            return .selection
        }
    }

    static func monthNavigation(
        from: DatePickerMonth,
        to: DatePickerMonth,
        viaPicker: Bool = false
    ) -> DPHapticKind? {
        guard from != to else { return nil }
        return viaPicker ? .selection : .routine
    }
}

/// The year menu moves with the visible month. A partial year remains reachable even if
/// the month currently on screen would be outside its bounds.
nonisolated struct DPDateFieldNavigation {
    private let first: DatePickerMonth
    private let last: DatePickerMonth

    init(mode: DPDateFieldMode, minimum: DateOnly?, maximum: DateOnly?) {
        let lower = DPDateFieldPolicy.lowerBound(mode: mode, minimum: minimum)
        let years = DatePickerGridLogic.supportedYears
        first = lower.flatMap(DatePickerGridLogic.month(of:)) ?? DatePickerMonth(year: years.lowerBound, month: 1)
        last = maximum.flatMap(DatePickerGridLogic.month(of:)) ?? DatePickerMonth(year: years.upperBound, month: 12)
    }

    func years(around year: Int) -> Range<Int> {
        let start = max(first.year, year - 50)
        let end = min(last.year, year + 50)
        return start..<max(start, end + 1)
    }

    func months(in year: Int) -> Range<Int> {
        guard year >= first.year, year <= last.year else { return 0..<0 }
        let start = year == first.year ? first.month : 1
        let end = year == last.year ? last.month : 12
        return start..<max(start, end + 1)
    }

    func destination(year: Int, preferredMonth: Int) -> DatePickerMonth? {
        let options = months(in: year)
        guard let lower = options.first, let upper = options.last else { return nil }
        return DatePickerMonth(year: year, month: min(max(preferredMonth, lower), upper))
    }
}

/// Base metrics at the default text size. The tokens mirrored here (`DPRadius`, `DPSpacing`,
/// `DPSize`) are main-actor isolated in this target, so their values are inlined.
nonisolated enum DPDateFieldLayout {
    /// Seven columns are about 43 points wide on a 375-point phone, so 36 keeps the cell close
    /// to square while six weeks still fit an iPhone 13 mini.
    static let dayCellHeight: CGFloat = 36
    static let weekdayHeaderHeight: CGFloat = 22
    static let headerControlSize: CGFloat = 44
    /// `DPSize.minimumTouchTarget`: the footer draws the house button styles.
    static let footerActionHeight: CGFloat = 44
    static let footerSummaryHeight: CGFloat = 34
    /// The duration chip: a 12-point line plus the padding that makes it a capsule.
    static let footerDurationHeight: CGFloat = 21
    /// `DPRadius.standard`.
    static let dayCornerRadius: CGFloat = 8
    /// `DPSpacing.small`.
    static let contentSpacing: CGFloat = 8

    static let fieldFontSize: CGFloat = 14
    static let monthTitleFontSize: CGFloat = 15
    static let weekdayFontSize: CGFloat = 11
    static let dayFontSize: CGFloat = 13
    static let todayFontSize: CGFloat = 12
    static let summaryLabelFontSize: CGFloat = 11
    static let summaryValueFontSize: CGFloat = 13
    static let durationFontSize: CGFloat = 12
    static let fieldIconSize: CGFloat = 14
    static let navigationIconSize: CGFloat = 13

    static func monthGridHeight(
        dayHeight: CGFloat = dayCellHeight,
        headerHeight: CGFloat = weekdayHeaderHeight
    ) -> CGFloat {
        headerHeight + CGFloat(DatePickerGridLogic.weeksPerGrid) * dayHeight
    }

    /// The calendar takes the whole form row, not the collapsed row's column: a leading label
    /// column would squeeze the seven day columns, so the calendar bleeds back across it.
    static func expandedWidth(containerWidth: CGFloat, leadingBleed: CGFloat) -> CGFloat {
        containerWidth + max(0, leadingBleed)
    }

    /// Also the grid's pitch: the cells have no spacing between them.
    static func dayCellWidth(
        expandedWidth: CGFloat,
        padding: CGFloat = contentSpacing
    ) -> CGFloat {
        max(0, expandedWidth - padding * 2) / CGFloat(DatePickerGridLogic.daysPerWeek)
    }

    /// Height at the default text size, for checking the fit on the smallest supported phone.
    static func expandedHeight(
        includesFooter: Bool,
        dayHeight: CGFloat = dayCellHeight,
        headerHeight: CGFloat = weekdayHeaderHeight
    ) -> CGFloat {
        var height = contentSpacing * 2
            + headerControlSize
            + contentSpacing
            + monthGridHeight(dayHeight: dayHeight, headerHeight: headerHeight)
        guard includesFooter else { return height }
        // The panel pads all three sections independently and separates them with dividers.
        height += contentSpacing * 3 + 2
            + footerSummaryHeight
            + footerDurationHeight
            + footerActionHeight
            + contentSpacing
        return height
    }
}

/// Field-level policy layered on `DatePickerGridLogic`, mirrored from
/// `frontend/src/components/common/DatePickerField.vue`. Two things differ on the web: Today
/// only navigates, and the middle of a span uses the softer `accentSoft`.
nonisolated enum DPDateFieldPolicy {
    /// The anchor a range is measured from. `nil` also switches the mode: an anchor that is not
    /// a real day degrades the field to `single` rather than leaving a range grid with no floor.
    static func anchor(of mode: DPDateFieldMode) -> DateOnly? {
        guard case let .range(anchor) = mode, DatePickerGridLogic.isValidDay(anchor) else { return nil }
        return anchor
    }

    /// The one lower bound shared by day disabling, month paging and the Today control.
    static func lowerBound(mode: DPDateFieldMode, minimum: DateOnly?) -> DateOnly? {
        guard let anchor = anchor(of: mode) else { return minimum }
        return DatePickerGridLogic.rangeMinimum(minimum, anchor: anchor)
    }

    /// Six weeks of seven days, with the lower bound already applied.
    static func weeks(
        of month: DatePickerMonth,
        mode: DPDateFieldMode,
        minimum: DateOnly?,
        maximum: DateOnly?,
        today: Date = Date()
    ) -> [[DatePickerDay]] {
        let days = DatePickerGridLogic.monthGrid(
            year: month.year,
            month: month.month,
            minimum: lowerBound(mode: mode, minimum: minimum),
            maximum: maximum,
            today: today
        )
        return stride(from: 0, to: days.count, by: DatePickerGridLogic.daysPerWeek).map {
            Array(days[$0..<Swift.min($0 + DatePickerGridLogic.daysPerWeek, days.count)])
        }
    }

    static func tap(
        _ day: DateOnly,
        mode: DPDateFieldMode,
        minimum: DateOnly?,
        maximum: DateOnly?
    ) -> DPDateFieldTap {
        guard DatePickerGridLogic.isValidDay(day) else { return .ignored }
        let bound = lowerBound(mode: mode, minimum: minimum)
        guard !DatePickerGridLogic.isDisabled(day, minimum: bound, maximum: maximum) else { return .ignored }
        return anchor(of: mode) == nil ? .committed(day) : .staged(day)
    }

    /// Paging stops at the lower bound too; the month before it would hold only disabled days.
    static func canGoToPreviousMonth(
        from month: DatePickerMonth,
        mode: DPDateFieldMode,
        minimum: DateOnly?
    ) -> Bool {
        let bound = lowerBound(mode: mode, minimum: minimum)
        guard let previous = DatePickerGridLogic.addingDays(-1, to: DatePickerGridLogic.firstDay(of: month))
        else { return false }
        return !DatePickerGridLogic.isDisabled(previous, minimum: bound)
    }

    static func canGoToNextMonth(from month: DatePickerMonth, maximum: DateOnly?) -> Bool {
        guard let next = DatePickerGridLogic.addingMonths(1, to: DatePickerGridLogic.firstDay(of: month))
        else { return false }
        return !DatePickerGridLogic.isDisabled(next, maximum: maximum)
    }

    static func canGoToToday(
        mode: DPDateFieldMode,
        minimum: DateOnly?,
        maximum: DateOnly?,
        today: Date = Date()
    ) -> Bool {
        !DatePickerGridLogic.isDisabled(
            DatePickerGridLogic.day(from: today),
            minimum: lowerBound(mode: mode, minimum: minimum),
            maximum: maximum
        )
    }

    /// A single field has no confirm step, so Today picks the day and closes. A range only moves
    /// the view, so Today cannot slip a value past the confirm.
    static func todayAction(
        mode: DPDateFieldMode,
        minimum: DateOnly?,
        maximum: DateOnly?,
        today: Date = Date()
    ) -> DPDateFieldTodayAction {
        guard canGoToToday(mode: mode, minimum: minimum, maximum: maximum, today: today) else { return .ignored }
        let day = DatePickerGridLogic.day(from: today)
        guard case let .committed(committed) = tap(day, mode: mode, minimum: minimum, maximum: maximum)
        else { return .navigate }
        return .commit(committed)
    }

    /// A committed day closes the calendar even when it is the day already chosen.
    static func closesCalendar(after tap: DPDateFieldTap) -> Bool {
        if case .committed = tap { return true }
        return false
    }

    /// A range opens on the end it already carries, and on the anchor when it has none.
    static func openingMonth(
        mode: DPDateFieldMode,
        value: DateOnly,
        minimum: DateOnly?,
        maximum: DateOnly?,
        today: Date = Date()
    ) -> DatePickerMonth {
        guard let anchor = anchor(of: mode) else {
            return DatePickerGridLogic.initialMonth(
                selected: value,
                minimum: minimum,
                maximum: maximum,
                today: today
            )
        }
        let start = DatePickerGridLogic.isValidDay(value) ? value : anchor
        let focus = DatePickerGridLogic.clamped(
            start,
            minimum: lowerBound(mode: mode, minimum: minimum),
            maximum: maximum
        )
        return DatePickerGridLogic.month(of: focus)
            ?? DatePickerGridLogic.initialMonth(selected: nil, today: today)
    }

    /// Re-opening a range shows the committed span only while its end is still reachable; the
    /// anchor may have moved past it since.
    static func openingStagedDay(
        mode: DPDateFieldMode,
        value: DateOnly,
        minimum: DateOnly?,
        maximum: DateOnly?
    ) -> DateOnly? {
        guard anchor(of: mode) != nil, DatePickerGridLogic.isValidDay(value) else { return nil }
        let bound = lowerBound(mode: mode, minimum: minimum)
        guard !DatePickerGridLogic.isDisabled(value, minimum: bound, maximum: maximum) else { return nil }
        return value
    }

    static func canConfirm(stagedDay: DateOnly?) -> Bool {
        DatePickerGridLogic.isValidDay(stagedDay)
    }

    static func rangeState(
        _ day: DateOnly,
        mode: DPDateFieldMode,
        stagedDay: DateOnly?
    ) -> DatePickerRangeState {
        guard let anchor = anchor(of: mode) else { return .none }
        return DatePickerGridLogic.rangeDayState(day, anchor: anchor, end: stagedDay)
    }

    /// The committed day in `single` mode, the staged end in `range`. The range fill already
    /// paints the span, so in range mode this only drives the VoiceOver trait.
    static func isSelected(
        _ day: DateOnly,
        mode: DPDateFieldMode,
        value: DateOnly,
        stagedDay: DateOnly?
    ) -> Bool {
        guard anchor(of: mode) == nil else { return stagedDay != nil && day == stagedDay }
        return DatePickerGridLogic.isValidDay(value) && day == value
    }

    /// The middle uses `accentSoftHover`, not `accentSoft`: in dark mode `accentSoft`
    /// (`#1E3A5F`) on the `#1F2937` card is only 1.28:1, which leaves the middle barely visible
    /// between the two ends. `accentSoftHover` gives 1.68:1.
    static func fill(state: DatePickerRangeState, isSelected: Bool) -> Color {
        switch state {
        case .middle:
            return DPColor.accentSoftHover
        case .start, .end, .single:
            return DPColor.accent
        case .none:
            return isSelected ? DPColor.accent : Color.clear
        }
    }

    static func foreground(
        state: DatePickerRangeState,
        isSelected: Bool,
        isCurrentMonth: Bool
    ) -> Color {
        switch state {
        case .middle:
            // A span must not fade where it runs into the next month's leading days.
            return DPColor.textPrimary
        case .start, .end, .single:
            return DPColor.textOnDark
        case .none:
            if isSelected { return DPColor.textOnDark }
            return isCurrentMonth ? DPColor.textPrimary : DPColor.textMuted
        }
    }

    /// Inner edges are square so the consecutive cells of a span join into one shape.
    static func cornerRadii(state: DatePickerRangeState, radius: CGFloat) -> RectangleCornerRadii {
        switch state {
        case .start:
            return RectangleCornerRadii(topLeading: radius, bottomLeading: radius, bottomTrailing: 0, topTrailing: 0)
        case .end:
            return RectangleCornerRadii(topLeading: 0, bottomLeading: 0, bottomTrailing: radius, topTrailing: radius)
        case .middle:
            return RectangleCornerRadii(topLeading: 0, bottomLeading: 0, bottomTrailing: 0, topTrailing: 0)
        case .none, .single:
            return RectangleCornerRadii(
                topLeading: radius,
                bottomLeading: radius,
                bottomTrailing: radius,
                topTrailing: radius
            )
        }
    }

    /// Red for Sunday and blue for Saturday, as in the calendar screen's weekday header. Column 0
    /// is the first weekday of `CalendarDateSupport.calendar`, Sunday.
    static func weekdayColor(column: Int) -> Color {
        switch column {
        case 0:
            return DPColor.dangerHover
        case DatePickerGridLogic.daysPerWeek - 1:
            return DPColor.accentHover
        default:
            return DPColor.textPrimary
        }
    }
}

/// The component's own keys are namespaced `datePicker.*`. Strings the app already has, such as
/// "Today" and "Cancel", are reused rather than duplicated.
nonisolated enum DPDateFieldLocalization {
    static let table = "Calendar"

    static func text(_ key: String, locale: Locale = AppLocalization.locale) -> String {
        AppLocalization.string(key, table: table, locale: locale)
    }

    static func placeholder(locale: Locale = AppLocalization.locale) -> String {
        text("datePicker.placeholder", locale: locale)
    }

    static func dialogLabel(isRange: Bool, locale: Locale = AppLocalization.locale) -> String {
        text(isRange ? "datePicker.range.dialogLabel" : "datePicker.dialogLabel", locale: locale)
    }

    static func rangeHint(locale: Locale = AppLocalization.locale) -> String {
        text("datePicker.range.hint", locale: locale)
    }

    /// English needs a singular and a plural form, so the duration has two keys.
    static func rangeDuration(days: Int, locale: Locale = AppLocalization.locale) -> String {
        let key = days == 1 ? "datePicker.range.duration.one" : "datePicker.range.duration.other"
        return AppLocalization.format(key, table: table, arguments: [days], locale: locale)
    }

    /// VoiceOver reads a locked field as one element, so the value carries both the date and why
    /// it cannot be changed.
    static func lockedAccessibilityValue(
        _ value: DateOnly,
        locale: Locale = AppLocalization.locale
    ) -> String {
        let reason = text("calendar.schedule.start.locked", locale: locale)
        let day = DatePickerGridLogic.fieldLabel(value, locale: locale)
        return day.isEmpty ? reason : "\(day), \(reason)"
    }
}

/// The calendar month picker and date fields use the same list and year format.
@MainActor
enum DPDateFieldMenu {
    static func year(
        selection: Binding<Int>,
        navigation: DPDateFieldNavigation = DPDateFieldNavigation(mode: .single, minimum: nil, maximum: nil),
        locale: Locale = AppLocalization.locale,
        headerControlHeight: CGFloat = DPSize.minimumTouchTarget
    ) -> some View {
        menu(
            locale: locale,
            headerControlHeight: headerControlHeight,
            key: "datePicker.chooseYear",
            options: navigation.years(around: selection.wrappedValue),
            selection: selection
        ) { year in
            let date = CalendarDateSupport.calendar.date(from: DateComponents(year: year, month: 1, day: 1))
            return date?.formatted(.dateTime.year().locale(locale)) ?? String(year)
        }
    }

    static func menu(
        locale: Locale,
        headerControlHeight: CGFloat,
        key: String,
        options: Range<Int>,
        selection: Binding<Int>,
        label: @escaping (Int) -> String
    ) -> some View {
        let title = DPDateFieldLocalization.text(key, locale: locale)
        let current = label(selection.wrappedValue)
        return Menu {
            Picker(title, selection: selection) {
                ForEach(options, id: \.self) { option in
                    Text(verbatim: label(option)).tag(option)
                }
            }
        } label: {
            HStack(spacing: DPSpacing.extraSmall) {
                Text(verbatim: current)
                    .font(DPFont.bold(size: DPDateFieldLayout.monthTitleFontSize, relativeTo: .subheadline))
                    .foregroundStyle(DPColor.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if options.count > 1 {
                    Image(systemName: "chevron.down")
                        .font(.system(size: DPDateFieldLayout.weekdayFontSize, weight: .semibold))
                        .foregroundStyle(DPColor.textSecondary)
                }
            }
            .padding(.horizontal, DPSpacing.extraSmall)
            .frame(minWidth: DPSize.minimumTouchTarget, minHeight: headerControlHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(options.count < 2)
        .accessibilityLabel(title)
        .accessibilityValue(current)
    }
}

/// Single dates expand inline. Ranges keep their staged end and actions in a dedicated panel
/// so dismissing the picker never dismisses the schedule editor.
struct DPDateField<Accessory: View>: View {
    @Binding private var value: DateOnly
    private let fieldName: String
    private let rowHeight: CGFloat
    private let mode: DPDateFieldMode
    private let minimum: DateOnly?
    private let maximum: DateOnly?
    private let isReadOnly: Bool
    private let placeholder: String?
    private let locale: Locale
    private let calendarLeadingBleed: CGFloat
    private let expansion: Binding<Bool>?
    private let accessibilityIdentifier: String?
    private let accessoryLayout: DPDateFieldAccessoryLayout?
    private let accessory: Accessory

    /// Used only when no `expansion` binding is supplied.
    @State private var ownExpansion: Bool
    @State private var visibleMonth: DatePickerMonth
    /// Range mode only: the tapped end, not yet confirmed.
    @State private var stagedDay: DateOnly?
    @State private var today: Date

    @ScaledMetric(relativeTo: .body) private var dayCellHeight: CGFloat = DPDateFieldLayout.dayCellHeight
    @ScaledMetric(relativeTo: .caption2) private var weekdayHeaderHeight: CGFloat = DPDateFieldLayout.weekdayHeaderHeight
    @ScaledMetric(relativeTo: .caption) private var headerControlSize: CGFloat = DPDateFieldLayout.headerControlSize

    /// - Parameters:
    ///   - value: the committed day; any value that is not a real day, such as `DateOnly("")`,
    ///     shows the placeholder.
    ///   - fieldName: what VoiceOver calls this field.
    ///   - rowHeight: the collapsed row's height, owned by the form so the row cannot shift when a
    ///     neighbouring control changes shape.
    ///   - calendarLeadingBleed: how far past its own leading edge the expanded calendar may reach,
    ///     so a form row's label column does not narrow the grid.
    ///   - expansion: the calendar's open state, for a caller that has to read and write it, such
    ///     as a modal whose backdrop tap closes the calendar rather than the whole screen. Closing
    ///     the calendar this way discards a staged range, as cancelling does.
    ///   - initiallyExpanded: for previews and tests only. Ignored when `expansion` is supplied.
    ///   - accessibilityIdentifier: names the collapsed field; its Today control gets the same
    ///     identifier with a `.today` suffix.
    ///   - accessoryLayout: where the accessory goes, when rows that must look alike decide it
    ///     together. `nil` lets the field fit it on its own.
    ///   - accessory: a control that shares the collapsed row, such as the schedule form's optional
    ///     time.
    init(
        value: Binding<DateOnly>,
        fieldName: String,
        rowHeight: CGFloat,
        mode: DPDateFieldMode = .single,
        minimum: DateOnly? = nil,
        maximum: DateOnly? = nil,
        isReadOnly: Bool = false,
        placeholder: String? = nil,
        locale: Locale = AppLocalization.locale,
        calendarLeadingBleed: CGFloat = 0,
        expansion: Binding<Bool>? = nil,
        initiallyExpanded: Bool = false,
        accessibilityIdentifier: String? = nil,
        accessoryLayout: DPDateFieldAccessoryLayout? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        _value = value
        self.fieldName = fieldName
        self.rowHeight = rowHeight
        self.mode = mode
        self.minimum = minimum
        self.maximum = maximum
        self.isReadOnly = isReadOnly
        self.placeholder = placeholder
        self.locale = locale
        self.calendarLeadingBleed = calendarLeadingBleed
        self.expansion = expansion
        self.accessibilityIdentifier = accessibilityIdentifier
        self.accessoryLayout = accessoryLayout
        self.accessory = accessory()

        let now = Date()
        let opensExpanded = (expansion?.wrappedValue ?? initiallyExpanded) && !isReadOnly
        _today = State(initialValue: now)
        _ownExpansion = State(initialValue: opensExpanded)
        _visibleMonth = State(initialValue: DPDateFieldPolicy.openingMonth(
            mode: mode,
            value: value.wrappedValue,
            minimum: minimum,
            maximum: maximum,
            today: now
        ))
        _stagedDay = State(initialValue: opensExpanded
            ? DPDateFieldPolicy.openingStagedDay(
                mode: mode,
                value: value.wrappedValue,
                minimum: minimum,
                maximum: maximum
            )
            : nil
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            collapsedRow
            if isExpanded, !isReadOnly, !isRange {
                calendar
                    // Negative padding widens the calendar over the row's label column without
                    // changing the width this field reports, so nothing around it moves.
                    .padding(.leading, -max(0, calendarLeadingBleed))
            }
        }
        .fullScreenCover(isPresented: rangePresentation) {
            rangePanel
        }
        .onChange(of: isReadOnly) { _, locked in
            if locked { collapse(emitFeedback: false) }
        }
        // A caller that drives `expansion` can close the calendar without the footer.
        .onChange(of: isExpanded) { _, expanded in
            if !expanded { stagedDay = nil }
        }
        .onChange(of: DPDateFieldPolicy.lowerBound(mode: mode, minimum: minimum)) { _, bound in
            // An anchor that moves under an open calendar must not leave a staged day behind it.
            if let staged = stagedDay,
               DatePickerGridLogic.isDisabled(staged, minimum: bound, maximum: maximum) {
                stagedDay = nil
            }
        }
    }

    // MARK: - The collapsed row

    /// Stacks when the date and the accessory do not fit side by side at their own widths (an
    /// iPhone 13 mini in English); squeezing them cuts the date off or crushes the accessory.
    @ViewBuilder
    private var collapsedRow: some View {
        switch accessoryLayout {
        case nil:
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DPSpacing.small) {
                    fieldRow
                    accessory
                }
                VStack(alignment: .leading, spacing: DPSpacing.small) {
                    fieldRow
                    accessory
                }
            }
        case .beside(let columnWidth):
            HStack(spacing: DPSpacing.small) {
                fieldRow
                if columnWidth > 0 {
                    ZStack(alignment: .leading) {
                        Color.clear.frame(width: columnWidth, height: 0)
                        measuredAccessory
                    }
                }
            }
            .modifier(DPDateFieldFitReporter(measuringBox: measuringBox))
        case .below:
            VStack(alignment: .leading, spacing: DPSpacing.small) {
                fieldRow
                measuredAccessory
            }
            .modifier(DPDateFieldFitReporter(measuringBox: measuringBox))
        }
    }

    /// A conditional accessory with nothing to show is no view at all, so it reports nothing
    /// rather than a stale width.
    private var measuredAccessory: some View {
        accessory
            .fixedSize(horizontal: true, vertical: false)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: DPDateFieldAccessoryFitKey.self,
                        value: DPDateFieldAccessoryFit(accessoryWidth: proxy.size.width)
                    )
                }
            }
    }

    /// The box at the width its own content asks for, which the drawn box — stretched to the
    /// row — cannot report.
    private var measuringBox: some View {
        fieldBox(
            foreground: DPColor.textPrimary,
            background: .clear,
            border: .clear,
            borderStyle: StrokeStyle(lineWidth: DPChrome.borderWidth),
            trailingSymbol: isReadOnly ? "lock.fill" : "calendar"
        )
        .fixedSize()
    }

    @ViewBuilder
    private var fieldRow: some View {
        if isReadOnly {
            lockedRow
        } else {
            trigger
        }
    }

    /// Shared by the locked and the editable row so their size, radius and font stay the same.
    private func fieldBox(
        foreground: Color,
        background: Color,
        border: Color,
        borderStyle: StrokeStyle,
        trailingSymbol: String
    ) -> some View {
        HStack(spacing: DPSpacing.extraSmall) {
            Text(displayText)
                .font(DPFont.light(size: DPDateFieldLayout.fieldFontSize, relativeTo: .subheadline))
                .foregroundStyle(hasValue ? foreground : DPColor.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Image(systemName: trailingSymbol)
                .font(.system(size: DPDateFieldLayout.fieldIconSize, weight: .semibold))
                .foregroundStyle(DPColor.textMuted)
        }
        .padding(.horizontal, DPChrome.inputHorizontalPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: rowHeight)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.standard)
                .strokeBorder(border, style: borderStyle)
        }
        .contentShape(Rectangle())
    }

    private var trigger: some View {
        Button {
            toggle()
        } label: {
            fieldBox(
                foreground: DPColor.textPrimary,
                background: DPColor.backgroundInput,
                border: isExpanded ? DPColor.accent : DPColor.borderInput,
                borderStyle: StrokeStyle(
                    lineWidth: isExpanded ? DPChrome.focusRingWidth : DPChrome.borderWidth
                ),
                trailingSymbol: "calendar"
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(fieldName)
        .accessibilityValue(displayText)
        .accessibilityIdentifier(accessibilityIdentifier ?? "")
    }

    /// Not a button: nothing about a locked field may suggest a press, and VoiceOver must not
    /// meet a date picker it cannot adjust.
    private var lockedRow: some View {
        fieldBox(
            foreground: DPColor.textMuted,
            background: DPColor.backgroundTertiary,
            border: DPColor.borderSecondary,
            borderStyle: StrokeStyle(lineWidth: DPChrome.borderWidth, dash: [4, 3]),
            trailingSymbol: "lock.fill"
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fieldName)
        .accessibilityValue(DPDateFieldLocalization.lockedAccessibilityValue(value, locale: locale))
    }

    // MARK: - The calendar

    private var rangePresentation: Binding<Bool> {
        Binding(
            get: { isRange && isExpanded && !isReadOnly },
            set: { presented in
                if !presented, isRange, isExpanded { collapse(emitFeedback: false) }
            }
        )
    }

    private var rangePanel: some View {
        DPModalOverlay(maximumContentWidth: 376, onDismiss: { collapse(emitFeedback: false) }) { size in
            DPModalPanel(maximumPanelHeight: size.height) {
                header.padding(DPSpacing.small)
            } content: {
                grid.padding(DPSpacing.small)
            } footer: {
                footer.padding(DPSpacing.small)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(DPDateFieldLocalization.dialogLabel(isRange: true, locale: locale))
        }
    }

    private var calendar: some View {
        VStack(spacing: DPSpacing.small) {
            header
            grid
        }
        .padding(DPSpacing.small)
        .background(DPColor.backgroundCard)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.large))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.large)
                .strokeBorder(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(DPDateFieldLocalization.dialogLabel(isRange: false, locale: locale))
    }

    private var headerControlHeight: CGFloat { max(DPSize.minimumTouchTarget, headerControlSize) }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                monthNavigation
                Spacer(minLength: DPSpacing.small)
                todayButton
            }
            VStack(alignment: .trailing, spacing: 0) {
                monthNavigation.frame(maxWidth: .infinity)
                todayButton
            }
        }
    }

    private var monthNavigation: some View {
        let navigation = DPDateFieldNavigation(mode: mode, minimum: minimum, maximum: maximum)
        let yearMenu = DPDateFieldMenu.year(
            selection: Binding(
                get: { visibleMonth.year },
                set: { year in
                    if let month = navigation.destination(year: year, preferredMonth: visibleMonth.month) {
                        move(to: month, viaPicker: true)
                    }
                }
            ),
            navigation: navigation,
            locale: locale,
            headerControlHeight: headerControlHeight
        )
        let months = navigation.months(in: visibleMonth.year)
        let monthMenu = DPDateFieldMenu.menu(
            locale: locale,
            headerControlHeight: headerControlHeight,
            key: "datePicker.chooseMonth",
            options: months,
            selection: Binding(
                get: { visibleMonth.month },
                set: { month in
                    guard months.contains(month) else { return }
                    move(to: DatePickerMonth(year: visibleMonth.year, month: month), viaPicker: true)
                }
            )
        ) { month in
            let date = CalendarDateSupport.calendar.date(from: DateComponents(year: visibleMonth.year, month: month, day: 1))
            return date?.formatted(.dateTime.month(.abbreviated).locale(locale)) ?? String(month)
        }

        return HStack(spacing: 0) {
            monthStep(symbol: "chevron.left", labelKey: "datePicker.previousMonth", isEnabled: canGoToPreviousMonth, delta: -1)
            if locale.language.languageCode?.identifier == "ko" {
                yearMenu
                monthMenu
            } else {
                monthMenu
                yearMenu
            }
            monthStep(symbol: "chevron.right", labelKey: "datePicker.nextMonth", isEnabled: canGoToNextMonth, delta: 1)
        }
    }

    private func monthStep(symbol: String, labelKey: String, isEnabled: Bool, delta: Int) -> some View {
        Button {
            shiftMonth(delta)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: DPDateFieldLayout.navigationIconSize, weight: .semibold))
                .foregroundStyle(DPColor.textSecondary)
                .frame(width: DPSize.minimumTouchTarget, height: headerControlHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : DPChrome.disabledOpacity)
        .accessibilityLabel(DPDateFieldLocalization.text(labelKey, locale: locale))
    }

    private var todayButton: some View {
        Button {
            goToToday()
        } label: {
            Text(DPDateFieldLocalization.text("calendar.today", locale: locale))
                .font(DPFont.bold(size: DPDateFieldLayout.todayFontSize, relativeTo: .caption))
                .foregroundStyle(DPColor.accent)
                .lineLimit(1)
                .padding(.horizontal, DPSpacing.small)
                .padding(.vertical, DPSpacing.extraSmall)
                .frame(minWidth: DPSize.minimumTouchTarget)
                .background(DPColor.accentSoft, in: Capsule())
                .frame(minHeight: headerControlHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canGoToToday)
        .opacity(canGoToToday ? 1 : DPChrome.disabledOpacity)
        .accessibilityLabel(DPDateFieldLocalization.text(
            isRange ? "datePicker.goToToday" : "calendar.today",
            locale: locale
        ))
        .accessibilityIdentifier(accessibilityIdentifier.map { "\($0).today" } ?? "")
    }

    private var grid: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(
                    Array(DatePickerGridLogic.weekdayLabels(locale: locale).enumerated()),
                    id: \.offset
                ) { column, label in
                    Text(label)
                        .font(DPFont.bold(size: DPDateFieldLayout.weekdayFontSize, relativeTo: .caption2))
                        .foregroundStyle(DPDateFieldPolicy.weekdayColor(column: column))
                        .frame(maxWidth: .infinity)
                        .frame(height: weekdayHeaderHeight)
                }
            }

            ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                // No spacing between the cells: the span has to close up into one shape.
                HStack(spacing: 0) {
                    ForEach(week) { day in
                        dayCell(day)
                    }
                }
            }
        }
    }

    private func dayCell(_ day: DatePickerDay) -> some View {
        let state = DPDateFieldPolicy.rangeState(day.date, mode: mode, stagedDay: stagedDay)
        let isSelected = DPDateFieldPolicy.isSelected(
            day.date,
            mode: mode,
            value: value,
            stagedDay: stagedDay
        )
        let isPainted = state != .none || isSelected

        return Button {
            select(day.date)
        } label: {
            Text(verbatim: "\(day.day)")
                .font(isPainted || day.isToday
                    ? DPFont.bold(size: DPDateFieldLayout.dayFontSize, relativeTo: .footnote)
                    : DPFont.light(size: DPDateFieldLayout.dayFontSize, relativeTo: .footnote))
                .foregroundStyle(DPDateFieldPolicy.foreground(
                    state: state,
                    isSelected: isSelected,
                    isCurrentMonth: day.isCurrentMonth
                ))
                .frame(maxWidth: .infinity)
                .frame(height: dayCellHeight)
                .background {
                    UnevenRoundedRectangle(
                        cornerRadii: DPDateFieldPolicy.cornerRadii(
                            state: state,
                            radius: DPDateFieldLayout.dayCornerRadius
                        ),
                        style: .continuous
                    )
                    .fill(DPDateFieldPolicy.fill(state: state, isSelected: isSelected))
                }
                .overlay {
                    if day.isToday, !isPainted {
                        RoundedRectangle(
                            cornerRadius: DPDateFieldLayout.dayCornerRadius,
                            style: .continuous
                        )
                        .strokeBorder(DPColor.accentBorder, lineWidth: DPChrome.focusRingWidth)
                    }
                }
                .opacity(day.isDisabled ? DPChrome.disabledOpacity : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(day.isDisabled)
        .accessibilityLabel(DatePickerGridLogic.dayAccessibilityLabel(day.date, locale: locale))
        .accessibilityAddTraits(isSelected ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }

    // MARK: - The range footer

    private var footer: some View {
        VStack(spacing: DPSpacing.extraSmall) {
            HStack(spacing: DPSpacing.extraSmall) {
                summaryLeg(
                    title: DPDateFieldLocalization.text("calendar.schedule.start", locale: locale),
                    value: anchorLabel,
                    isEmpty: false
                )
                Image(systemName: "arrow.right")
                    .font(.system(size: DPDateFieldLayout.summaryLabelFontSize, weight: .semibold))
                    .foregroundStyle(DPColor.textMuted)
                    .accessibilityHidden(true)
                summaryLeg(
                    title: DPDateFieldLocalization.text("calendar.schedule.end", locale: locale),
                    value: stagedLabel ?? "—",
                    isEmpty: stagedLabel == nil
                )
            }

            Text(durationText)
                .font(DPFont.bold(size: DPDateFieldLayout.durationFontSize, relativeTo: .caption))
                .foregroundStyle(canConfirm ? DPColor.accent : DPColor.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, DPSpacing.small)
                .padding(.vertical, DPSpacing.extraSmall / 2)
                .background(canConfirm ? DPColor.accentSoft : Color.clear)
                .clipShape(Capsule())
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.updatesFrequently)

            HStack(spacing: DPSpacing.small) {
                Button {
                    collapse(emitFeedback: false)
                } label: {
                    Text(DPDateFieldLocalization.text("calendar.cancel", locale: locale))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPOutlineButtonStyle())
                .frame(maxWidth: .infinity)

                Button {
                    confirm()
                } label: {
                    Text(DPDateFieldLocalization.text("datePicker.applyRange", locale: locale))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPPrimaryButtonStyle())
                .frame(maxWidth: .infinity)
                .disabled(!canConfirm)
            }
        }
    }

    private func summaryLeg(title: String, value: String, isEmpty: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(DPFont.bold(size: DPDateFieldLayout.summaryLabelFontSize, relativeTo: .caption2))
                .foregroundStyle(DPColor.textMuted)
            Text(value)
                .font(DPFont.bold(size: DPDateFieldLayout.summaryValueFontSize, relativeTo: .footnote))
                .foregroundStyle(isEmpty ? DPColor.textMuted : DPColor.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Derived state

    private var isRange: Bool { DPDateFieldPolicy.anchor(of: mode) != nil }

    private var hasValue: Bool { DatePickerGridLogic.isValidDay(value) }

    private var displayText: String {
        hasValue
            ? DatePickerGridLogic.fieldLabel(value, locale: locale)
            : (placeholder ?? DPDateFieldLocalization.placeholder(locale: locale))
    }

    private var anchorLabel: String {
        DatePickerGridLogic.fieldLabel(DPDateFieldPolicy.anchor(of: mode), locale: locale)
    }

    private var stagedLabel: String? {
        guard let stagedDay, DatePickerGridLogic.isValidDay(stagedDay) else { return nil }
        return DatePickerGridLogic.fieldLabel(stagedDay, locale: locale)
    }

    private var canConfirm: Bool { DPDateFieldPolicy.canConfirm(stagedDay: stagedDay) }

    private var durationText: String {
        guard canConfirm else { return DPDateFieldLocalization.rangeHint(locale: locale) }
        return DPDateFieldLocalization.rangeDuration(
            days: DatePickerGridLogic.inclusiveDayCount(
                from: DPDateFieldPolicy.anchor(of: mode),
                to: stagedDay
            ),
            locale: locale
        )
    }

    private var weeks: [[DatePickerDay]] {
        DPDateFieldPolicy.weeks(
            of: visibleMonth,
            mode: mode,
            minimum: minimum,
            maximum: maximum,
            today: today
        )
    }

    private var canGoToPreviousMonth: Bool {
        DPDateFieldPolicy.canGoToPreviousMonth(from: visibleMonth, mode: mode, minimum: minimum)
    }

    private var canGoToNextMonth: Bool {
        DPDateFieldPolicy.canGoToNextMonth(from: visibleMonth, maximum: maximum)
    }

    private var canGoToToday: Bool {
        DPDateFieldPolicy.canGoToToday(mode: mode, minimum: minimum, maximum: maximum, today: today)
    }

    private var isExpanded: Bool { expansion?.wrappedValue ?? ownExpansion }

    // MARK: - Actions

    private func setExpanded(_ expanded: Bool) {
        if let expansion {
            expansion.wrappedValue = expanded
        } else {
            ownExpansion = expanded
        }
    }

    private func toggle() {
        isExpanded ? collapse() : expand()
    }

    private func expand() {
        let now = Date()
        today = now
        visibleMonth = DPDateFieldPolicy.openingMonth(
            mode: mode,
            value: value,
            minimum: minimum,
            maximum: maximum,
            today: now
        )
        stagedDay = DPDateFieldPolicy.openingStagedDay(
            mode: mode,
            value: value,
            minimum: minimum,
            maximum: maximum
        )
        setExpanded(true)
        DPHapticCenter.shared.emit(.routine)
    }

    private func collapse(emitFeedback: Bool = true) {
        let wasExpanded = isExpanded
        setExpanded(false)
        stagedDay = nil
        if emitFeedback && wasExpanded {
            DPHapticCenter.shared.emit(.routine)
        }
    }

    private func select(_ day: DateOnly) {
        let tap = DPDateFieldPolicy.tap(day, mode: mode, minimum: minimum, maximum: maximum)
        guard let feedback = DPDateFieldHapticPolicy.selection(for: tap) else {
            return
        }
        switch tap {
        case let .staged(day):
            guard stagedDay != day else { return }
            stagedDay = day
            DPHapticCenter.shared.emit(feedback)
        case let .committed(day):
            let didChange = value != day
            value = day
            if didChange { DPHapticCenter.shared.emit(feedback) }
        case .ignored:
            return
        }
        if DPDateFieldPolicy.closesCalendar(after: tap) {
            collapse(emitFeedback: false)
        }
    }

    private func confirm() {
        guard let stagedDay, canConfirm else { return }
        // The selection already ticked when staged. Both footer buttons own their press feedback.
        if value != stagedDay { value = stagedDay }
        collapse(emitFeedback: false)
    }

    private func move(to month: DatePickerMonth, viaPicker: Bool = false) {
        guard let feedback = DPDateFieldHapticPolicy.monthNavigation(
            from: visibleMonth, to: month, viaPicker: viaPicker
        ) else { return }
        visibleMonth = month
        DPHapticCenter.shared.emit(feedback)
    }

    private func shiftMonth(_ delta: Int) {
        guard let moved = DatePickerGridLogic.addingMonths(
            delta,
            to: DatePickerGridLogic.firstDay(of: visibleMonth)
        ),
            let month = DatePickerGridLogic.month(of: moved)
        else { return }
        move(to: month)
    }

    private func goToToday() {
        switch DPDateFieldPolicy.todayAction(mode: mode, minimum: minimum, maximum: maximum, today: today) {
        case .ignored:
            return
        case let .commit(day):
            select(day)
            return
        case .navigate:
            break
        }
        guard let month = DatePickerGridLogic.month(of: DatePickerGridLogic.day(from: today)) else { return }
        move(to: month)
    }
}

/// Reports the row's available width and the date box's own width. Neither depends on where the
/// accessory went, so the layout chosen from them cannot feed back into the next measurement.
private struct DPDateFieldFitReporter<Box: View>: ViewModifier {
    let measuringBox: Box

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: DPDateFieldAccessoryFitKey.self,
                        value: DPDateFieldAccessoryFit(availableWidth: proxy.size.width)
                    )
                }
            }
            .background(alignment: .leading) {
                measuringBox
                    .hidden()
                    .accessibilityHidden(true)
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: DPDateFieldAccessoryFitKey.self,
                                value: DPDateFieldAccessoryFit(fieldWidth: proxy.size.width)
                            )
                        }
                    }
            }
    }
}

/// For callers with no accessory. Swift cannot default a generic parameter, so this is an
/// initializer rather than a default argument.
extension DPDateField where Accessory == EmptyView {
    init(
        value: Binding<DateOnly>,
        fieldName: String,
        rowHeight: CGFloat,
        mode: DPDateFieldMode = .single,
        minimum: DateOnly? = nil,
        maximum: DateOnly? = nil,
        isReadOnly: Bool = false,
        placeholder: String? = nil,
        locale: Locale = AppLocalization.locale,
        calendarLeadingBleed: CGFloat = 0,
        expansion: Binding<Bool>? = nil,
        initiallyExpanded: Bool = false,
        accessibilityIdentifier: String? = nil
    ) {
        self.init(
            value: value,
            fieldName: fieldName,
            rowHeight: rowHeight,
            mode: mode,
            minimum: minimum,
            maximum: maximum,
            isReadOnly: isReadOnly,
            placeholder: placeholder,
            locale: locale,
            calendarLeadingBleed: calendarLeadingBleed,
            expansion: expansion,
            initiallyExpanded: initiallyExpanded,
            accessibilityIdentifier: accessibilityIdentifier,
            accessory: { EmptyView() }
        )
    }
}

#if DEBUG
private struct DPDateFieldPreviewHost: View {
    let title: String
    let mode: DPDateFieldMode
    let locale: Locale
    let isReadOnly: Bool
    let initiallyExpanded: Bool
    @State var value: DateOnly

    var body: some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            Text(title)
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.textMuted)
            DPDateField(
                value: $value,
                fieldName: title,
                rowHeight: CalendarVisualLogic.scheduleDateRowHeight,
                mode: mode,
                isReadOnly: isReadOnly,
                locale: locale,
                initiallyExpanded: initiallyExpanded
            )
        }
        .padding(DPSpacing.medium)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DPColor.backgroundSecondary)
    }
}

#Preview("Single · Light · English") {
    DPDateFieldPreviewHost(
        title: "Due date",
        mode: .single,
        locale: Locale(identifier: "en"),
        isReadOnly: false,
        initiallyExpanded: true,
        value: DateOnly(rawValue: "2026-08-24")
    )
}

#Preview("Single · Dark · Korean") {
    DPDateFieldPreviewHost(
        title: "마감일",
        mode: .single,
        locale: Locale(identifier: "ko"),
        isReadOnly: false,
        initiallyExpanded: true,
        value: DateOnly(rawValue: "")
    )
    .preferredColorScheme(.dark)
}

#Preview("Range · Staged span · Light · Korean") {
    DPDateFieldPreviewHost(
        title: "종료",
        mode: .range(anchor: DateOnly(rawValue: "2026-08-20")),
        locale: Locale(identifier: "ko"),
        isReadOnly: false,
        initiallyExpanded: true,
        value: DateOnly(rawValue: "2026-08-24")
    )
}

#Preview("Range · Month boundary · Dark · English") {
    DPDateFieldPreviewHost(
        title: "End",
        mode: .range(anchor: DateOnly(rawValue: "2026-12-30")),
        locale: Locale(identifier: "en"),
        isReadOnly: false,
        initiallyExpanded: true,
        value: DateOnly(rawValue: "2027-01-02")
    )
    .preferredColorScheme(.dark)
}

/// The schedule form's shape: a label column, a time control sharing the row, and a calendar
/// that bleeds back across the label.
private struct DPDateFieldFormRowPreviewHost: View {
    let locale: Locale
    let hasTime: Bool
    @State var value: DateOnly

    private var labelWidth: CGFloat { CalendarVisualLogic.formLabelWidth(locale: locale) }

    var body: some View {
        HStack(alignment: .top, spacing: DPSpacing.small) {
            Text(locale.language.languageCode?.identifier == "ko" ? "종료" : "End")
                .font(DPFont.light(size: 13, relativeTo: .subheadline))
                .foregroundStyle(DPColor.textSecondary)
                .frame(width: labelWidth, alignment: .leading)
                .padding(.top, 10)
            DPDateField(
                value: $value,
                fieldName: "End",
                rowHeight: CalendarVisualLogic.scheduleDateRowHeight,
                mode: .range(anchor: DateOnly(rawValue: "2026-08-20")),
                minimum: DateOnly(rawValue: "2026-08-20"),
                locale: locale,
                calendarLeadingBleed: CalendarVisualLogic.formRowContentInset(labelWidth: labelWidth),
                initiallyExpanded: true
            ) {
                if hasTime {
                    DatePicker(
                        "",
                        selection: .constant(Date()),
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .environment(\.locale, locale)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(height: CalendarVisualLogic.scheduleDateRowHeight, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DPColor.backgroundModal)
    }
}

#Preview("Form row · Dark · Korean") {
    DPDateFieldFormRowPreviewHost(
        locale: Locale(identifier: "ko"),
        hasTime: true,
        value: DateOnly(rawValue: "2026-08-25")
    )
    .preferredColorScheme(.dark)
}

#Preview("Form row · Light · English") {
    DPDateFieldFormRowPreviewHost(
        locale: Locale(identifier: "en"),
        hasTime: false,
        value: DateOnly(rawValue: "")
    )
}

#Preview("Read-only · Light · English") {
    DPDateFieldPreviewHost(
        title: "Start",
        mode: .single,
        locale: Locale(identifier: "en"),
        isReadOnly: true,
        initiallyExpanded: false,
        value: DateOnly(rawValue: "2026-08-20")
    )
}

#Preview("Read-only · Dark · Korean") {
    DPDateFieldPreviewHost(
        title: "시작",
        mode: .single,
        locale: Locale(identifier: "ko"),
        isReadOnly: true,
        initiallyExpanded: false,
        value: DateOnly(rawValue: "2026-08-20")
    )
    .preferredColorScheme(.dark)
}
#endif
