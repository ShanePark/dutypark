import Foundation

nonisolated struct DatePickerDay: Identifiable, Equatable, Sendable {
    let date: DateOnly
    let day: Int
    let isCurrentMonth: Bool
    let isDisabled: Bool
    let isToday: Bool

    var id: String { date.rawValue }
}

nonisolated struct DatePickerMonth: Equatable, Sendable {
    let year: Int
    /// 1-12.
    let month: Int
}

nonisolated enum DatePickerRangeState: Equatable, Sendable {
    case none
    case start
    case middle
    case end
    case single
}

/// Date picking policy mirrored from `frontend/src/components/common/datePickerGrid.ts` so the
/// native and web pickers answer identically. Days are `DateOnly`, as in every calendar cell,
/// schedule bound and Todo due date, but arithmetic and ordering go through
/// `CalendarDateSupport.calendar`, never over the text.
nonisolated enum DatePickerGridLogic {
    /// Every grid is six weeks, so the picker keeps one height all year.
    static let weeksPerGrid = 6
    static let daysPerWeek = 7
    static let supportedYears = 1000...9999

    private static var calendar: Foundation.Calendar { CalendarDateSupport.calendar }

    // MARK: - Day values

    /// The calendar day a point in time falls on, in the calendar's own time zone.
    static func day(from date: Date) -> DateOnly {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return DateOnly(rawValue: String(
            format: "%04d-%02d-%02d",
            parts.year ?? 0, parts.month ?? 0, parts.day ?? 0
        ))
    }

    /// `Foundation.Calendar` rolls an overflow such as `2026-02-30` forward instead of
    /// rejecting it, so the value is checked by a round trip back to text.
    static func isValidDay(_ value: DateOnly?) -> Bool {
        resolve(value) != nil
    }

    private static func resolve(_ value: DateOnly?) -> Date? {
        guard let value,
              let date = CalendarDateSupport.date(from: value),
              supportedYears.contains(calendar.component(.year, from: date)),
              day(from: date) == value
        else { return nil }
        return date
    }

    static func addingDays(_ amount: Int, to value: DateOnly) -> DateOnly? {
        guard let date = resolve(value),
              let moved = calendar.date(byAdding: .day, value: amount, to: date)
        else { return nil }
        return day(from: moved)
    }

    /// `Foundation.Calendar` already clamps the day of month onto a shorter target month.
    static func addingMonths(_ amount: Int, to value: DateOnly) -> DateOnly? {
        guard let date = resolve(value),
              let moved = calendar.date(byAdding: .month, value: amount, to: date)
        else { return nil }
        return day(from: moved)
    }

    static func startOfWeek(_ value: DateOnly) -> DateOnly? {
        guard let date = resolve(value),
              let moved = calendar.date(byAdding: .day, value: -weekOffset(of: date), to: date)
        else { return nil }
        return day(from: moved)
    }

    static func endOfWeek(_ value: DateOnly) -> DateOnly? {
        guard let date = resolve(value),
              let moved = calendar.date(
                  byAdding: .day,
                  value: daysPerWeek - 1 - weekOffset(of: date),
                  to: date
              )
        else { return nil }
        return day(from: moved)
    }

    static func daysInMonth(year: Int, month: Int) -> Int {
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = calendar.range(of: .day, in: .month, for: first)
        else { return 0 }
        return range.count
    }

    static func month(of value: DateOnly) -> DatePickerMonth? {
        guard let date = resolve(value) else { return nil }
        return month(ofDate: date)
    }

    static func firstDay(of month: DatePickerMonth) -> DateOnly {
        DateOnly(rawValue: String(format: "%04d-%02d-01", month.year, month.month))
    }

    // MARK: - Grid

    static func monthGrid(
        year: Int,
        month: Int,
        minimum: DateOnly? = nil,
        maximum: DateOnly? = nil,
        today: Date = Date()
    ) -> [DatePickerDay] {
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let start = calendar.date(byAdding: .day, value: -weekOffset(of: first), to: first)
        else { return [] }

        let todayValue = day(from: today)
        let lower = resolve(minimum)
        let upper = resolve(maximum)

        return (0..<(weeksPerGrid * daysPerWeek)).compactMap { index in
            guard let date = calendar.date(byAdding: .day, value: index, to: start) else { return nil }
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            let value = day(from: date)
            return DatePickerDay(
                date: value,
                day: parts.day ?? 0,
                isCurrentMonth: parts.year == year && parts.month == month,
                isDisabled: !supportedYears.contains(parts.year ?? 0) || isOutside(date, lower: lower, upper: upper),
                isToday: value == todayValue
            )
        }
    }

    /// In the grid's column order, with the same strings as the calendar screen's header.
    static func weekdayLabels(locale: Locale = AppLocalization.locale) -> [String] {
        let keys = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        return (0..<daysPerWeek).map { index in
            let key = keys[(calendar.firstWeekday - 1 + index) % daysPerWeek]
            return CalendarLocalization.text("calendar.weekday.\(key)", locale: locale)
        }
    }

    // MARK: - Bounds

    /// `minimum` and `maximum` are inclusive; a bound that is not a real day is ignored
    /// rather than disabling everything.
    static func isDisabled(
        _ value: DateOnly,
        minimum: DateOnly? = nil,
        maximum: DateOnly? = nil
    ) -> Bool {
        guard let date = resolve(value) else { return true }
        return isOutside(date, lower: resolve(minimum), upper: resolve(maximum))
    }

    static func clamped(
        _ value: DateOnly,
        minimum: DateOnly? = nil,
        maximum: DateOnly? = nil
    ) -> DateOnly {
        guard let date = resolve(value) else { return value }
        if let minimum, let lower = resolve(minimum), date < lower { return minimum }
        if let maximum, let upper = resolve(maximum), date > upper { return maximum }
        return value
    }

    // MARK: - Range mode

    /// The later of the anchor and `minimum`. Passed to `isDisabled`, it makes every day
    /// before the anchor untappable, not just invalid on submit. An unusable bound becomes
    /// `nil`, so callers can keep testing it with `isValidDay`.
    static func rangeMinimum(_ minimum: DateOnly?, anchor: DateOnly?) -> DateOnly? {
        let floor = isValidDay(minimum) ? minimum : nil
        guard let anchor, let anchorDate = resolve(anchor) else { return floor }
        guard let floor, let floorDate = resolve(floor) else { return anchor }
        return floorDate > anchorDate ? floor : anchor
    }

    /// The ends are ordered here, so an end before the anchor still paints a span.
    static func rangeDayState(
        _ value: DateOnly,
        anchor: DateOnly?,
        end: DateOnly?
    ) -> DatePickerRangeState {
        guard let date = resolve(value),
              let anchorDate = resolve(anchor),
              let endDate = resolve(end)
        else { return .none }

        let from = Swift.min(anchorDate, endDate)
        let to = Swift.max(anchorDate, endDate)
        if date < from || date > to { return .none }
        if from == to { return .single }
        if date == from { return .start }
        return date == to ? .end : .middle
    }

    /// A same-day range is 1. Counted in calendar days, because a span containing a DST switch
    /// is not a whole number of 24-hour days.
    static func inclusiveDayCount(from: DateOnly?, to: DateOnly?) -> Int {
        guard let start = resolve(from), let end = resolve(to) else { return 0 }
        let difference = calendar.dateComponents(
            [.day],
            from: Swift.min(start, end),
            to: Swift.max(start, end)
        ).day
        guard let difference else { return 0 }
        return difference + 1
    }

    // MARK: - Opening month

    /// The selected day's month, otherwise today pulled inside the bounds, so a picker whose
    /// range excludes today still opens somewhere selectable.
    static func initialMonth(
        selected: DateOnly?,
        minimum: DateOnly? = nil,
        maximum: DateOnly? = nil,
        today: Date = Date()
    ) -> DatePickerMonth {
        if let selected, let month = month(of: selected) { return month }
        let reachable = clamped(day(from: today), minimum: minimum, maximum: maximum)
        return month(of: reachable) ?? month(ofDate: today)
    }

    // MARK: - Labels

    static func monthLabel(
        year: Int,
        month: Int,
        locale: Locale = AppLocalization.locale
    ) -> String {
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else {
            return ""
        }
        return formatted(date, template: "yyyyMMMM", locale: locale)
    }

    /// The text on the field itself; empty for an unset or unusable value.
    static func fieldLabel(_ value: DateOnly?, locale: Locale = AppLocalization.locale) -> String {
        guard let date = resolve(value) else { return "" }
        // A field shows its value in the app's display format, `2026.08.20 (목)`.
        return DPDisplayDateFormat.date(date, locale: locale, timeZone: calendar.timeZone)
    }

    /// The spoken name of a day button, so VoiceOver reads more than a bare number.
    static func dayAccessibilityLabel(
        _ value: DateOnly,
        locale: Locale = AppLocalization.locale
    ) -> String {
        guard let date = resolve(value) else { return value.rawValue }
        return formatted(date, template: "yyyyMMMMdEEEE", locale: locale)
    }

    // MARK: - Internals

    /// Honours the calendar's first weekday rather than assuming Sunday.
    private static func weekOffset(of date: Date) -> Int {
        (calendar.component(.weekday, from: date) - calendar.firstWeekday + daysPerWeek) % daysPerWeek
    }

    private static func isOutside(_ date: Date, lower: Date?, upper: Date?) -> Bool {
        if let lower, date < lower { return true }
        if let upper, date > upper { return true }
        return false
    }

    private static func month(ofDate date: Date) -> DatePickerMonth {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return DatePickerMonth(year: parts.year ?? 0, month: parts.month ?? 1)
    }

    // `DateFormatter` is not safe to hold in shared static storage under Swift 6 strict
    // concurrency, so each label builds its own.
    private static func formatted(_ date: Date, template: String, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }
}
