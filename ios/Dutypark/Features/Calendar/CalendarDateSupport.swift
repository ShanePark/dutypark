import Foundation
import SwiftUI

nonisolated struct CalendarCell: Identifiable, Equatable, Sendable {
    let date: DateOnly
    let year: Int
    let month: Int
    let day: Int
    let isCurrentMonth: Bool

    var id: String { date.rawValue }
}

nonisolated enum CalendarDateSupport {
    static let calendar: Foundation.Calendar = {
        var value = Foundation.Calendar(identifier: .gregorian)
        value.locale = Locale(identifier: "en_US_POSIX")
        value.timeZone = .current
        value.firstWeekday = 1
        return value
    }()

    static func cells(year: Int, month: Int, serverDays: [TeamDayDTO]) -> [CalendarCell] {
        guard serverDays.count == 42 else { return [] }
        return serverDays.map {
            CalendarCell(
                date: DateOnly(rawValue: String(format: "%04d-%02d-%02d", $0.year, $0.month, $0.day)),
                year: $0.year,
                month: $0.month,
                day: $0.day,
                isCurrentMonth: $0.year == year && $0.month == month
            )
        }
    }

    /// Date-only cells for a neighbouring month whose snapshot is not cached yet. They belong to
    /// the requested month, so the previous month's contents never show under the new label.
    static func placeholderCells(year: Int, month: Int) -> [CalendarCell] {
        guard (1...12).contains(month),
              let firstDay = calendar.date(from: DateComponents(year: year, month: month, day: 1))
        else { return [] }
        let leadingDays = (calendar.component(.weekday, from: firstDay) - calendar.firstWeekday + 7) % 7
        guard let gridStart = calendar.date(byAdding: .day, value: -leadingDays, to: firstDay) else {
            return []
        }

        return (0..<42).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: gridStart) else {
                return nil
            }
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            guard let cellYear = parts.year, let cellMonth = parts.month, let day = parts.day else {
                return nil
            }
            return CalendarCell(
                date: DateOnly(rawValue: String(format: "%04d-%02d-%02d", cellYear, cellMonth, day)),
                year: cellYear,
                month: cellMonth,
                day: day,
                isCurrentMonth: cellYear == year && cellMonth == month
            )
        }
    }

    /// The API and cache always keep six Sunday-first rows, so a month can have a full previous
    /// week in front. Take the visible rows from the dates, not from the month alone.
    static func visibleCellRange(year: Int, month: Int, cells: [CalendarCell]) -> Range<Int> {
        let firstMonthCell = cells.firstIndex { $0.year == year && $0.month == month }
        let lastMonthCell = cells.lastIndex { $0.year == year && $0.month == month }
        return visibleCellRange(
            cellCount: cells.count,
            firstMonthCell: firstMonthCell,
            lastMonthCell: lastMonthCell
        )
    }

    static func visibleCellRange(year: Int, month: Int, serverDays: [TeamDayDTO]) -> Range<Int> {
        let firstMonthDay = serverDays.firstIndex { $0.year == year && $0.month == month }
        let lastMonthDay = serverDays.lastIndex { $0.year == year && $0.month == month }
        return visibleCellRange(
            cellCount: serverDays.count,
            firstMonthCell: firstMonthDay,
            lastMonthCell: lastMonthDay
        )
    }

    static func visibleWeekCount(year: Int, month: Int, cells: [CalendarCell]) -> Int {
        visibleCellRange(year: year, month: month, cells: cells).count / 7
    }

    /// The requested month can change before its server days arrive, so use the month `cells`
    /// carry: the old grid's few overlapping dates are not a full week of the requested month.
    static func displayedCellRange(in cells: [CalendarCell]) -> Range<Int> {
        guard let displayedMonth = cells.first(where: { $0.isCurrentMonth }) else {
            return 0..<cells.count
        }
        return visibleCellRange(
            year: displayedMonth.year,
            month: displayedMonth.month,
            cells: cells
        )
    }

    private static func visibleCellRange(
        cellCount: Int,
        firstMonthCell: Int?,
        lastMonthCell: Int?
    ) -> Range<Int> {
        guard cellCount == 42,
              let firstMonthCell,
              let lastMonthCell
        else { return 0..<cellCount }

        let firstVisibleCell = firstMonthCell - firstMonthCell % 7
        let endOfLastVisibleWeek = min(((lastMonthCell / 7) + 1) * 7, cellCount)
        return firstVisibleCell..<endOfLastVisibleWeek
    }

    static func date(from value: DateOnly) -> Date? {
        let parts = value.rawValue.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func localDateTime(_ date: Date) -> LocalDateTimeValue {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return LocalDateTimeValue(rawValue: String(
            format: "%04d-%02d-%02dT%02d:%02d:%02d",
            parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
            parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0
        ))
    }

    static func date(from value: LocalDateTimeValue) -> Date? {
        let value = String(value.rawValue.prefix(19))
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter.date(from: value)
    }
}

nonisolated enum CalendarLocalization {
    static var selectedLocale: Locale {
        AppLocalization.locale
    }

    static func locale(languageCode: String) -> Locale {
        AppLocalization.supportedLocale(languageCode: languageCode)
    }

    static func text(_ key: String, table: String = "Calendar", locale: Locale? = nil) -> String {
        AppLocalization.string(key, table: table, locale: locale)
    }

    static func format(_ key: String, _ arguments: CVarArg..., locale: Locale? = nil) -> String {
        // These placeholders are calendar identifiers and counts, not display numbers.
        // A Korean formatting locale groups a four-digit year (for example, `2,026`).
        String(
            format: text(key, locale: locale),
            locale: Locale(identifier: "en_US_POSIX"),
            arguments: arguments
        )
    }

    static func monthDay(year: Int, month: Int, day: Int, locale: Locale? = nil) -> String {
        guard let date = CalendarDateSupport.calendar.date(
            from: DateComponents(year: year, month: month, day: day)
        ) else {
            return "\(month)/\(day)"
        }
        let formatter = DateFormatter()
        formatter.locale = locale ?? selectedLocale
        formatter.calendar = CalendarDateSupport.calendar
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter.string(from: date)
    }
}

/// Layout and contrast rules mirrored from the mobile web calendar.
nonisolated enum CalendarVisualLogic {
    private struct ScheduleClock: Equatable {
        let hour: Int
        let minute: Int

        var text: String {
            String(format: "%02d:%02d", hour, minute)
        }

        var isMidnight: Bool {
            hour == 0 && minute == 0
        }
    }

    static let compactCellMinimumHeight: CGFloat = DPCalendarCellStyle.cellMinimumHeight
    /// A to-do bubble in a narrow tile keeps this many characters, as on the mobile web.
    static let cellTodoTitleLimit = 6
    /// The rest are counted, as on the mobile web, so the row still reads as names.
    static let maximumTagsPerCellSchedule = 3

    /// The minimum label column width before labels are measured; only Korean labels are short.
    static func formLabelWidth(locale: Locale) -> CGFloat {
        locale.language.languageCode?.identifier == "ko" ? 28 : 88
    }

    /// Fits the widest label on one line, never narrower than the minimum. Rounded up to whole
    /// points so sub-point text metrics do not move every row.
    static func formLabelColumnWidth(minimum: CGFloat, labelWidths: some Sequence<CGFloat>) -> CGFloat {
        max(minimum, (labelWidths.max() ?? 0).rounded(.up))
    }

    /// The label column and the gap after it. The date field's expanded calendar bleeds back by
    /// this much, because its seven columns are too narrow to hit beside the label column. The
    /// gap is `DPSpacing.small`, inlined because that token is main-actor isolated here.
    static func formRowContentInset(labelWidth: CGFloat) -> CGFloat {
        labelWidth + 8
    }

    /// Fixed so that adding the optional time does not move the fields below. The value clears
    /// the tallest control in the row, the compact time `DatePicker` (35).
    static let scheduleDateRowHeight: CGFloat = 36

    /// As on the web, the first day shows the start time and the last day the end time. Midnight
    /// means no explicit time.
    static func calendarScheduleTimeText(
        start: LocalDateTimeValue,
        end: LocalDateTimeValue,
        daysFromStart: Int,
        totalDays: Int
    ) -> String? {
        guard let startClock = scheduleClock(from: start),
              let endClock = scheduleClock(from: end)
        else { return nil }

        let showStartTime = daysFromStart == 1 && !startClock.isMidnight
        let showEndTime = daysFromStart == totalDays &&
            !endClock.isMidnight &&
            !(totalDays == 1 && sameDateTime(start, end))

        if showStartTime && showEndTime {
            return "\(startClock.text)~\(endClock.text)"
        }
        if showStartTime {
            return startClock.text
        }
        if showEndTime {
            return "~\(endClock.text)"
        }
        return nil
    }

    /// The start time shows only on the segment that holds the true start ("14:00~"), the end
    /// time only on the one that holds the true end ("~18:00").
    static func spanSegmentTimes(
        start: LocalDateTimeValue,
        end: LocalDateTimeValue,
        holdsStart: Bool,
        holdsEnd: Bool
    ) -> CalendarSpanSegmentTimes {
        let startClock = holdsStart ? scheduleClock(from: start) : nil
        let endClock = holdsEnd ? scheduleClock(from: end) : nil
        return CalendarSpanSegmentTimes(
            start: startClock.flatMap { $0.isMidnight ? nil : "\($0.text)~" },
            end: endClock.flatMap { $0.isMidnight ? nil : "~\($0.text)" }
        )
    }

    /// Lets a time wrap only right after a range's "~" ("12:00~" / "13:00"). Without the
    /// zero-width space a narrow tile could break it even inside "12:00".
    static func wrappableScheduleTime(_ time: String) -> String {
        guard let tilde = time.firstIndex(of: "~"), tilde != time.startIndex else { return time }
        return time.replacingCharacters(in: tilde...tilde, with: "~\u{200B}")
    }

    /// As in the web schedule list: equal times collapse to one, an omitted end stays omitted,
    /// and an omitted start shows as 00:00 when only the end has a time.
    static func scheduleListTimeText(
        start: LocalDateTimeValue,
        end: LocalDateTimeValue
    ) -> String? {
        guard let startClock = scheduleClock(from: start),
              let endClock = scheduleClock(from: end)
        else { return nil }

        if startClock.isMidnight && endClock.isMidnight {
            return nil
        }
        if startClock == endClock {
            return "(\(startClock.text))"
        }
        if !startClock.isMidnight && endClock.isMidnight {
            return "(\(startClock.text))"
        }
        return "(\(startClock.text)~\(endClock.text))"
    }

    static func scheduleTitleText(content: String, time: String?, dayCounter: String? = nil) -> String {
        var result = content
        if let time, !time.isEmpty {
            result += " \(time)"
        }
        if let dayCounter, !dayCounter.isEmpty {
            result += " \(dayCounter)"
        }
        return result
    }

    private static func scheduleClock(from value: LocalDateTimeValue) -> ScheduleClock? {
        guard let separator = value.rawValue.firstIndex(of: "T") else { return nil }
        let time = value.rawValue[value.rawValue.index(after: separator)...]
        let components = time.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard components.count >= 2,
              let hour = Int(components[0]),
              let minute = Int(components[1]),
              (0..<24).contains(hour),
              (0..<60).contains(minute)
        else { return nil }
        return ScheduleClock(hour: hour, minute: minute)
    }

    private static func sameDateTime(_ lhs: LocalDateTimeValue, _ rhs: LocalDateTimeValue) -> Bool {
        if lhs.rawValue == rhs.rawValue { return true }
        guard let lhsDate = CalendarDateSupport.date(from: lhs),
              let rhsDate = CalendarDateSupport.date(from: rhs)
        else { return false }
        return lhsDate == rhsDate
    }

    /// The "this month" callout shows only while another month is on screen.
    static func showsThisMonthCallout(year: Int, month: Int, today: Date) -> Bool {
        let current = CalendarDateSupport.calendar.dateComponents([.year, .month], from: today)
        return current.year != year || current.month != month
    }

    /// Midnight is the server's sentinel for no explicit time, so it shows the date alone; a
    /// real time shows as `2026.08.22 (토) 09:30`.
    static func searchResultDateText(
        _ value: LocalDateTimeValue,
        locale: Locale = AppLocalization.locale
    ) -> String {
        guard let date = CalendarDateSupport.date(from: value) else { return value.rawValue }
        let time = CalendarDateSupport.calendar.dateComponents([.hour, .minute, .second], from: date)
        if time.hour == 0, time.minute == 0, time.second == 0 {
            return DPDisplayDateFormat.date(date, locale: locale)
        }
        return DPDisplayDateFormat.dateTime(date, locale: locale)
    }

    /// The counter alone, because only a few characters fit next to the day number.
    static func pinnedDDayLabel(cell: DateOnly, target: DateOnly) -> String? {
        guard let cellDate = CalendarDateSupport.date(from: cell),
              let targetDate = CalendarDateSupport.date(from: target),
              let difference = CalendarDateSupport.calendar
                  .dateComponents([.day], from: cellDate, to: targetDate).day
        else { return nil }
        if difference == 0 { return "D-Day" }
        return difference > 0 ? "D-\(difference)" : "D+\(-difference)"
    }

    static func cellTodoTitle(_ title: String) -> String {
        let characters = Array(title)
        guard characters.count > cellTodoTitleLimit else { return title }
        return String(characters.prefix(cellTodoTitleLimit)) + "…"
    }

    static func usesLightForeground(on hex: String?) -> Bool {
        DPCalendarCellStyle.usesLightForeground(on: hex)
    }

    static func rgb(_ hex: String?) -> (red: UInt8, green: UInt8, blue: UInt8)? {
        DPCalendarCellStyle.rgb(hex)
    }
}

nonisolated struct CalendarSpanSegmentTimes: Equatable {
    let start: String?
    let end: String?
}

/// Type sizes for a 375-point layout, none below the mobile web scale.
nonisolated enum CalendarTypography {
    static let weekday = DPCalendarCellStyle.weekdayFontSize
    static let dayNumber = DPCalendarCellStyle.dayNumberFontSize
    static let cellContent: CGFloat = 10
    static let cellMicro: CGFloat = 9
    static let detailTitle: CGFloat = 16
    static let detailMetadata: CGFloat = 14
}

/// Every row has the same height; a D-Day's state only changes the colour of its counter.
nonisolated enum DDayListPresentation {
    enum State: Equatable {
        case past
        case urgent
        case soon
        case future
    }

    static let rowHeight: CGFloat = 58

    static func state(calc: Int64) -> State {
        if calc < 0 { return .past }
        if calc <= 3 { return .urgent }
        if calc <= 14 { return .soon }
        return .future
    }

    static func label(calc: Int64) -> String {
        if calc == 0 { return "D-Day" }
        return calc < 0 ? "D+\(-calc)" : "D-\(calc)"
    }

    /// `2026.11.14 (토)`: the date the web list shows, with the weekday in the app language.
    static func dateText(_ value: DateOnly, locale: Locale) -> String {
        let parts = value.rawValue.split(separator: "-")
        guard parts.count == 3, let date = CalendarDateSupport.date(from: value) else { return value.rawValue }
        let formatter = DateFormatter()
        formatter.calendar = CalendarDateSupport.calendar
        formatter.timeZone = CalendarDateSupport.calendar.timeZone
        formatter.locale = locale
        formatter.dateFormat = "EEE"
        return "\(parts[0]).\(parts[1]).\(parts[2]) (\(formatter.string(from: date)))"
    }
}
