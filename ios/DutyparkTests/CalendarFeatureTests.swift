import Foundation
import XCTest
@testable import Dutypark

@MainActor
final class CalendarFeatureTests: XCTestCase {
    func testCalendarHapticPolicyLeavesNoOpTransitionsSilent() {
        XCTAssertNil(CalendarHapticPolicy.monthNavigation(fromYear: 2026, fromMonth: 8, toYear: 2026, toMonth: 8))
        XCTAssertEqual(
            CalendarHapticPolicy.monthNavigation(fromYear: 2026, fromMonth: 8, toYear: 2026, toMonth: 9),
            .routine
        )
        XCTAssertNil(
            CalendarHapticPolicy.selectionChanged(
                from: DateOnly(rawValue: "2026-08-12"),
                to: DateOnly(rawValue: "2026-08-12")
            )
        )
        XCTAssertEqual(
            CalendarHapticPolicy.mutationResult(succeeded: true),
            .success
        )
        XCTAssertEqual(
            CalendarHapticPolicy.mutationResult(succeeded: false),
            .error
        )
        XCTAssertEqual(CalendarHapticPolicy.validationFailure(), .warning)
        XCTAssertNil(CalendarHapticPolicy.validationFailure(isActionable: false))
    }

    func testSearchResultDateOmitsMidnightPlaceholderButKeepsExplicitTime() {
        // The display format, without seconds; 2026-08-22 is a Saturday.
        XCTAssertEqual(
            CalendarVisualLogic.searchResultDateText(
                LocalDateTimeValue(rawValue: "2026-08-22T00:00:00"),
                locale: Locale(identifier: "ko")
            ),
            "2026.08.22 (토)"
        )
        XCTAssertEqual(
            CalendarVisualLogic.searchResultDateText(
                LocalDateTimeValue(rawValue: "2026-08-22T09:30:15"),
                locale: Locale(identifier: "ko")
            ),
            "2026.08.22 (토) 09:30"
        )
        XCTAssertEqual(
            CalendarVisualLogic.searchResultDateText(
                LocalDateTimeValue(rawValue: "2026-10-21T09:00:00"),
                locale: Locale(identifier: "en")
            ),
            "2026.10.21 (Wed) 09:00"
        )
        XCTAssertEqual(
            CalendarVisualLogic.searchResultDateText(LocalDateTimeValue(rawValue: "not a date")),
            "not a date"
        )
    }

    func testQuickDutyDateUsesMonthAndDayInTheSelectedLocale() {
        XCTAssertEqual(
            CalendarLocalization.monthDay(year: 2026, month: 9, day: 2, locale: Locale(identifier: "ko")),
            "9월 2일"
        )
        XCTAssertEqual(
            CalendarLocalization.monthDay(year: 2026, month: 9, day: 2, locale: Locale(identifier: "en")),
            "Sep 2"
        )
    }

    func testCalendarMonthGridTrimsUnusedWeeksFromTheServerCalendar() throws {
        let fixtures: [(year: Int, month: Int, weekCount: Int, firstDay: String, lastDay: String)] = [
            (2026, 2, 4, "2026-02-01", "2026-02-28"),
            (2026, 9, 5, "2026-08-30", "2026-10-03"),
            (2026, 8, 6, "2026-07-26", "2026-09-05")
        ]

        for fixture in fixtures {
            let cells = try serverCalendarCells(year: fixture.year, month: fixture.month)
            let range = CalendarDateSupport.visibleCellRange(
                year: fixture.year,
                month: fixture.month,
                cells: cells
            )

            XCTAssertEqual(cells.count, 42)
            XCTAssertEqual(
                CalendarDateSupport.visibleWeekCount(year: fixture.year, month: fixture.month, cells: cells),
                fixture.weekCount
            )
            XCTAssertEqual(range.count, fixture.weekCount * 7)
            XCTAssertEqual(cells[range.lowerBound].date.rawValue, fixture.firstDay)
            XCTAssertEqual(cells[range.upperBound - 1].date.rawValue, fixture.lastDay)
        }
    }

    func testSwipePlaceholderKeepsTheRequestedMonthsFullDateGeometry() {
        let fixtures: [(year: Int, month: Int, weekCount: Int, firstDay: String, lastDay: String)] = [
            (2026, 2, 4, "2026-02-01", "2026-02-28"),
            (2026, 9, 5, "2026-08-30", "2026-10-03"),
            (2026, 8, 6, "2026-07-26", "2026-09-05")
        ]

        for fixture in fixtures {
            let cells = CalendarDateSupport.placeholderCells(year: fixture.year, month: fixture.month)
            let range = CalendarDateSupport.displayedCellRange(in: cells)

            XCTAssertEqual(cells.count, 42)
            XCTAssertEqual(
                CalendarDateSupport.visibleWeekCount(year: fixture.year, month: fixture.month, cells: cells),
                fixture.weekCount
            )
            XCTAssertEqual(cells[range.lowerBound].date.rawValue, fixture.firstDay)
            XCTAssertEqual(cells[range.upperBound - 1].date.rawValue, fixture.lastDay)
            XCTAssertEqual(
                cells[range].filter(\.isCurrentMonth).map(\.day),
                Array(1...cells.filter(\.isCurrentMonth).count)
            )
        }
    }

    func testCalendarMonthTransitionKeepsTheLoadedMonthsRowsUntilNewDataArrives() throws {
        let loadedCells = try serverCalendarCells(year: 2026, month: 8)
        let loadedRange = CalendarDateSupport.visibleCellRange(
            year: 2026,
            month: 8,
            cells: loadedCells
        )
        let partialNextMonthRange = CalendarDateSupport.visibleCellRange(
            year: 2026,
            month: 9,
            cells: loadedCells
        )
        let displayedRange = CalendarDateSupport.displayedCellRange(in: loadedCells)

        XCTAssertEqual(loadedRange.count, 42)
        XCTAssertEqual(
            partialNextMonthRange.count,
            7,
            "The old six-week response contains only one row of the next month"
        )
        XCTAssertEqual(
            displayedRange,
            loadedRange,
            "The current grid should keep its complete month until the next response replaces it"
        )

        let loadedSeptemberCells = try serverCalendarCells(year: 2026, month: 9)
        let loadedSeptemberRange = CalendarDateSupport.visibleCellRange(
            year: 2026,
            month: 9,
            cells: loadedSeptemberCells
        )
        let partialPreviousMonthRange = CalendarDateSupport.visibleCellRange(
            year: 2026,
            month: 8,
            cells: loadedSeptemberCells
        )
        XCTAssertEqual(loadedSeptemberRange.count, 35)
        XCTAssertEqual(partialPreviousMonthRange.count, 7)
        XCTAssertEqual(
            CalendarDateSupport.displayedCellRange(in: loadedSeptemberCells),
            loadedSeptemberRange,
            "The current grid must also stay intact while moving to the previous month"
        )

        let calendarSource = try Self.calendarViewSource()
        let calendarGrid = try Self.declaration(
            named: "private var visibleCalendarDays: [CalendarDayContent]",
            in: calendarSource
        )
        XCTAssertTrue(calendarGrid.contains("CalendarDateSupport.displayedCellRange(in: cells)"))
        XCTAssertTrue(calendarSource.contains("value: visibleCalendarDays.count"))

        let guestSourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Guest/GuestPublicCalendarView.swift")
        let guestSource = try String(contentsOf: guestSourceURL, encoding: .utf8)
        let guestGrid = try Self.declaration(
            named: "private var visibleCalendarDays: [GuestCalendarDay]",
            in: guestSource
        )
        XCTAssertTrue(guestGrid.contains("CalendarDateSupport.displayedCellRange(in: cells)"))
        XCTAssertTrue(guestSource.contains("value: visibleCalendarDays.count"))
    }

    private func serverCalendarCells(year: Int, month: Int) throws -> [CalendarCell] {
        let calendar = CalendarDateSupport.calendar
        let firstDay = try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: 1)))
        let weekdayOffset = (calendar.component(.weekday, from: firstDay) - calendar.firstWeekday + 7) % 7
        let paddingBefore = weekdayOffset == 0 ? 7 : weekdayOffset
        let gridStart = try XCTUnwrap(calendar.date(byAdding: .day, value: -paddingBefore, to: firstDay))
        let serverDays = try (0..<42).map { offset -> TeamDayDTO in
            let date = try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: gridStart))
            let components = calendar.dateComponents([.year, .month, .day], from: date)
            return TeamDayDTO(
                year: try XCTUnwrap(components.year),
                month: try XCTUnwrap(components.month),
                day: try XCTUnwrap(components.day)
            )
        }
        return CalendarDateSupport.cells(year: year, month: month, serverDays: serverDays)
    }

    func testCalendarScheduleTimeMatchesTheWebCalendarPolicy() {
        let start = LocalDateTimeValue(rawValue: "2026-08-20T12:40:00")
        let end = LocalDateTimeValue(rawValue: "2026-08-20T13:30:00")

        XCTAssertEqual(
            CalendarVisualLogic.calendarScheduleTimeText(
                start: start,
                end: end,
                daysFromStart: 1,
                totalDays: 1
            ),
            "12:40~13:30"
        )
        XCTAssertEqual(
            CalendarVisualLogic.calendarScheduleTimeText(
                start: start,
                end: start,
                daysFromStart: 1,
                totalDays: 1
            ),
            "12:40"
        )
        XCTAssertEqual(
            CalendarVisualLogic.calendarScheduleTimeText(
                start: start,
                end: end,
                daysFromStart: 1,
                totalDays: 3
            ),
            "12:40"
        )
        XCTAssertNil(
            CalendarVisualLogic.calendarScheduleTimeText(
                start: start,
                end: end,
                daysFromStart: 2,
                totalDays: 3
            )
        )
        XCTAssertEqual(
            CalendarVisualLogic.calendarScheduleTimeText(
                start: start,
                end: end,
                daysFromStart: 3,
                totalDays: 3
            ),
            "~13:30"
        )
        XCTAssertEqual(
            CalendarVisualLogic.calendarScheduleTimeText(
                start: LocalDateTimeValue(rawValue: "2026-08-20T00:00:00"),
                end: end,
                daysFromStart: 1,
                totalDays: 1
            ),
            "~13:30"
        )
        XCTAssertNil(
            CalendarVisualLogic.calendarScheduleTimeText(
                start: LocalDateTimeValue(rawValue: "2026-08-20T00:00:00"),
                end: LocalDateTimeValue(rawValue: "2026-08-20T00:00:00"),
                daysFromStart: 1,
                totalDays: 1
            )
        )
    }

    func testCellScheduleTimeMayWrapOnlyAfterTheRangeTilde() {
        XCTAssertEqual(CalendarVisualLogic.wrappableScheduleTime("12:00~13:00"), "12:00~\u{200B}13:00")
        XCTAssertEqual(CalendarVisualLogic.wrappableScheduleTime("12:00"), "12:00")
        XCTAssertEqual(
            CalendarVisualLogic.wrappableScheduleTime("~13:00"),
            "~13:00",
            "A leading tilde stays with its time"
        )
    }

    func testScheduleListTimeUsesHoursAndMinutesAndHidesMidnightSentinels() {
        XCTAssertEqual(
            CalendarVisualLogic.scheduleListTimeText(
                start: LocalDateTimeValue(rawValue: "2026-08-20T12:40:00"),
                end: LocalDateTimeValue(rawValue: "2026-08-20T13:30:00")
            ),
            "(12:40~13:30)"
        )
        XCTAssertEqual(
            CalendarVisualLogic.scheduleListTimeText(
                start: LocalDateTimeValue(rawValue: "2026-08-20T09:30:00.123456"),
                end: LocalDateTimeValue(rawValue: "2026-08-20T10:45:00.654321")
            ),
            "(09:30~10:45)"
        )
        XCTAssertEqual(
            CalendarVisualLogic.scheduleListTimeText(
                start: LocalDateTimeValue(rawValue: "2026-08-20T12:40:00"),
                end: LocalDateTimeValue(rawValue: "2026-08-20T12:40:00")
            ),
            "(12:40)"
        )
        XCTAssertEqual(
            CalendarVisualLogic.scheduleListTimeText(
                start: LocalDateTimeValue(rawValue: "2026-08-20T12:40:00"),
                end: LocalDateTimeValue(rawValue: "2026-08-20T00:00:00")
            ),
            "(12:40)"
        )
        XCTAssertEqual(
            CalendarVisualLogic.scheduleListTimeText(
                start: LocalDateTimeValue(rawValue: "2026-08-20T00:00:00"),
                end: LocalDateTimeValue(rawValue: "2026-08-20T13:30:00")
            ),
            "(00:00~13:30)"
        )
        XCTAssertNil(
            CalendarVisualLogic.scheduleListTimeText(
                start: LocalDateTimeValue(rawValue: "2026-08-20T00:00:00"),
                end: LocalDateTimeValue(rawValue: "2026-08-20T00:00:00")
            )
        )
    }

    func testScheduleTitleTimeIsSeparatedByOneSpace() {
        XCTAssertEqual(
            CalendarVisualLogic.scheduleTitleText(content: "병원 예약", time: "(12:40~13:30)"),
            "병원 예약 (12:40~13:30)"
        )
        XCTAssertEqual(
            CalendarVisualLogic.scheduleTitleText(content: "하루 종일", time: nil),
            "하루 종일"
        )
        XCTAssertEqual(
            CalendarVisualLogic.scheduleTitleText(
                content: "장기 일정",
                time: "(12:40)",
                dayCounter: "(1/3)"
            ),
            "장기 일정 (12:40) (1/3)"
        )
    }

    func testCalendarAndGuestDetailsKeepScheduleTitleAndTimeInOneTextFlow() throws {
        let calendarSource = try Self.calendarViewSource()
        let calendarDayCell = try Self.declaration(
            named: "private struct CalendarDayCell: View",
            in: calendarSource
        )
        // The month tile's title line reads title and details mark; multi-day schedules are
        // ribbons and carry no (n/m) counter in the tile.
        XCTAssertTrue(calendarDayCell.contains("var line = Text(verbatim: schedule.content)"))
        XCTAssertFalse(calendarDayCell.contains("dayCounter"))
        let cellItem = try Self.declaration(
            named: "private func scheduleItem(_ schedule: ScheduleDTO) -> some View",
            in: calendarDayCell
        )
        XCTAssertTrue(cellItem.contains("DPCalendarScheduleLine("))
        XCTAssertTrue(cellItem.contains("showsPrivateLock: showsPrivateBadge(schedule)"))
        XCTAssertTrue(cellItem.contains("hasDetails: !schedule.description.isEmpty || !schedule.attachments.isEmpty"))
        XCTAssertFalse(cellItem.contains("DPCalendarScheduleTime("), "The time flows in the title's text layout")

        let dayDetail = try Self.declaration(
            named: "private struct DayDetailView: View",
            in: calendarSource
        )
        XCTAssertTrue(dayDetail.contains("scheduleTitleLine(schedule)"))
        XCTAssertTrue(dayDetail.contains(#"line = line + Text(verbatim: " \(time)")"#))
        XCTAssertFalse(dayDetail.contains("Text(time)"), "The day detail must not render time on a separate line")

        let guestSourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Guest/GuestPublicCalendarView.swift")
        let guestSource = try String(contentsOf: guestSourceURL, encoding: .utf8)
        let guestDayCell = try Self.declaration(
            named: "private struct GuestCalendarDayCell: View",
            in: guestSource
        )
        XCTAssertTrue(guestDayCell.contains("DPCalendarScheduleLine("))
        XCTAssertTrue(guestDayCell.contains("hasDetails: !schedule.description.isEmpty || !schedule.attachments.isEmpty"))
        XCTAssertFalse(guestDayCell.contains("DPCalendarScheduleTime("), "The time flows in the title's text layout")
        let guestDetail = try Self.declaration(
            named: "private struct GuestCalendarDayDetailView: View",
            in: guestSource
        )
        XCTAssertTrue(guestDetail.contains("scheduleTitleLine(schedule)"))
        XCTAssertTrue(guestDetail.contains(#"line = line + Text(verbatim: " \(time)")"#))
        XCTAssertFalse(guestDetail.contains("Text(time)"), "The guest detail must not render time on a separate line")
    }

    /// The pinned D-day shares the day-number row, so only the counter fits. Adding the
    /// title pushed the number out of the single line, which is the one part the pin is
    /// for; the title already appears as a bubble on the D-day's own date.
    func testThePinnedDDayCellShowsTheCounterWithoutTheTitle() throws {
        let target = DateOnly(rawValue: "2026-08-19")

        XCTAssertEqual(
            CalendarVisualLogic.pinnedDDayLabel(cell: DateOnly(rawValue: "2026-08-19"), target: target),
            "D-Day"
        )
        XCTAssertEqual(
            CalendarVisualLogic.pinnedDDayLabel(cell: DateOnly(rawValue: "2026-08-16"), target: target),
            "D-3"
        )
        XCTAssertEqual(
            CalendarVisualLogic.pinnedDDayLabel(cell: DateOnly(rawValue: "2026-08-20"), target: target),
            "D+1"
        )
        XCTAssertNil(CalendarVisualLogic.pinnedDDayLabel(cell: DateOnly(rawValue: "2026-08"), target: target))

        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Calendar/CalendarView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("CalendarVisualLogic.pinnedDDayLabel("))
        XCTAssertFalse(
            source.contains("item.title) \\(label)"),
            "The pinned counter must not be prefixed with the D-day title"
        )
    }

    /// The callout is the only one-tap way back from a distant month, so it has to appear for
    /// every month but the one the clock is in — the same month of another year included.
    func testTheThisMonthCalloutAppearsForEveryMonthButTheCurrentOne() throws {
        let today = try XCTUnwrap(CalendarDateSupport.date(from: DateOnly(rawValue: "2026-08-20")))

        XCTAssertFalse(CalendarVisualLogic.showsThisMonthCallout(year: 2026, month: 8, today: today))
        XCTAssertTrue(CalendarVisualLogic.showsThisMonthCallout(year: 2026, month: 7, today: today))
        XCTAssertTrue(CalendarVisualLogic.showsThisMonthCallout(year: 2025, month: 8, today: today))
    }

    /// Moving the month header into the navigation bar left the return to today as a bare
    /// arrow among the bar buttons, where nothing says what it does. It goes back to the
    /// labelled speech bubble the web calendar draws, fixed at the top of the calendar body
    /// so it remains reachable after the navigation bar returns to its native height.
    func testTheThisMonthAffordanceIsALabelledCalloutFixedAtTheCalendarBodyTop() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Calendar/CalendarView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("DPThisMonthCallout(label: CalendarLocalization.text(\"calendar.month.goToThisMonth\"))"))
        XCTAssertTrue(
            try Self.thisMonthCalloutSource().contains("Text(label)"),
            "The callout carries its label, not just the return arrow"
        )
        XCTAssertFalse(
            source.contains("thisMonthControl"),
            "The bare trailing bar icon gives way to the callout"
        )
        let content = try Self.declaration(named: "private var calendarContent: some View", in: source)
        XCTAssertTrue(content.contains("ZStack(alignment: .top) {"))
        XCTAssertTrue(
            content.contains("thisMonthCalloutLayer"),
            "The callout is a fixed sibling of the scrolling content"
        )
        XCTAssertTrue(
            !content.contains(".padding(.top, Self.calloutReach * 2)"),
            "The fixed callout must not push the calendar content down"
        )
        XCTAssertTrue(
            content.contains(".frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)"),
            "The callout host covers the full calendar body for hit testing"
        )

        let controls = try XCTUnwrap(source.range(of: "private var monthControls: some View"))
        let body = source[controls.upperBound...]
        let end = try XCTUnwrap(body.range(of: "\n    private var"))
        XCTAssertTrue(
            !body[..<end.lowerBound].contains("thisMonthCalloutLayer"),
            "The 44pt month controls do not expand to host the callout"
        )
        XCTAssertTrue(
            !body[..<end.lowerBound].contains(".padding(.vertical, Self.calloutReach)"),
            "The callout reserve belongs to the calendar content, not the navigation bar"
        )
    }

    func testTheThisMonthCalloutAddsATallerVerticalTouchArea() throws {
        let source = try Self.thisMonthCalloutSource()

        XCTAssertTrue(source.contains("private static let hitInsetY: CGFloat = 6"))
        XCTAssertTrue(source.contains(".padding(.vertical, Self.hitInsetY)"))
    }

    /// The month capsule paints an opaque surface down to the navigation bar's lower edge, so
    /// the callout is lifted only ten points: its tail tip then sits just below the capsule
    /// instead of being hidden underneath it.
    func testTheThisMonthCalloutIsLiftedTenPointsWithinTheCalendarBody() throws {
        let source = try Self.calendarViewSource()
        let content = try Self.declaration(named: "private var calendarContent: some View", in: source)

        XCTAssertTrue(
            try Self.thisMonthCalloutSource().contains("static let verticalOffset: CGFloat = -10"),
            "The body-hosted callout needs an explicit 10pt upward offset"
        )
        XCTAssertTrue(
            content.contains("thisMonthCalloutLayer\n                .offset(y: DPThisMonthCallout.verticalOffset)"),
            "The upward offset must apply to the fixed body callout layer"
        )
    }

    /// iOS 26's top edge effect must remain available for contrast when calendar content moves
    /// under the fixed navigation controls. The calendar owns the effect policy, but only for
    /// the top edge and only on OS versions that provide the API; the bottom edge is unchanged.
    func testCalendarUsesASoftTopScrollEdgeEffectOnIOS26() throws {
        let source = try Self.calendarViewSource()
        let content = try Self.declaration(named: "private var calendarContent: some View", in: source)
        let modifier = try Self.declaration(
            named: "private struct CalendarTopScrollEdgeEffectModifier: ViewModifier",
            in: source
        )

        XCTAssertTrue(content.contains("ScrollView {"), "The policy belongs to the outer vertical calendar scroll view")
        XCTAssertTrue(content.contains("CalendarTopScrollEdgeEffectModifier()"))
        XCTAssertTrue(modifier.contains("if #available(iOS 26.0, *)"))
        XCTAssertTrue(modifier.contains(".scrollEdgeEffectStyle(.soft, for: .top)"))
        XCTAssertFalse(modifier.contains("scrollEdgeEffectHidden"))
        XCTAssertFalse(modifier.contains(".bottom"), "The bottom edge effect remains automatic")
        XCTAssertFalse(modifier.contains(".all"), "Only the top edge effect is disabled")
        XCTAssertTrue(modifier.contains("else"), "iOS 17 must keep the unmodified fallback")
    }

    /// The callout grows from its current upper-left corner so its layout anchor and the month
    /// header's centre do not move. Scaling the Button itself keeps the existing action and
    /// accessibility label attached to the enlarged hit target.
    func testTheThisMonthCalloutScalesTheWholeButtonByTenPercentFromTopLeading() throws {
        let callout = try Self.thisMonthCalloutSource()
        let layer = try Self.declaration(named: "private var thisMonthCalloutLayer: some View", in: Self.calendarViewSource())

        XCTAssertTrue(callout.contains("private static let scale: CGFloat = 1.1"))
        XCTAssertTrue(callout.contains(".scaleEffect(Self.scale, anchor: .topLeading)"))
        XCTAssertTrue(callout.contains("Button(action: action) {"))
        XCTAssertTrue(callout.contains(".accessibilityLabel(label)"))
        XCTAssertTrue(layer.contains("DPThisMonthCallout(label: CalendarLocalization.text(\"calendar.month.goToThisMonth\"))"))
        XCTAssertTrue(layer.contains("Task { await model.goToToday() }"))
    }

    /// The strip above the calendar is gone: due-date bubbles inside the day cells are the
    /// only Todo surface the calendar keeps, and they open the detail modal in place.
    func testCalendarTodosLiveOnlyInDayCellsAndOpenTheDetailModal() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Calendar/CalendarView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("TodoDetailModal("))
        XCTAssertTrue(source.contains("onTodoChanged: { await model.refreshTodoBoard() }"))
        XCTAssertTrue(source.contains("Button { openTodo(todo) }"))
        XCTAssertTrue(source.contains("calendar.day.todo.\\(todo.id)"))
        XCTAssertFalse(source.contains("todoDetailModel.load()"))
        XCTAssertFalse(source.contains("dutyTodoRow"), "The Todo strip above the calendar is removed")
        XCTAssertFalse(source.contains("calendar.todo.item."), "The Todo strip above the calendar is removed")
        XCTAssertFalse(source.contains("TodoCreateModal("), "Calendar no longer creates Todos")
        XCTAssertFalse(source.contains("TodoView("), "Calendar Todo bubbles must not present the full board")
        XCTAssertFalse(source.contains("private func openTodoBoard()"), "Calendar never opens the Todo board")
    }

    func testCalendarDayCellExposesOneFullCellAccessibilityTarget() throws {
        let dayCell = try Self.declaration(
            named: "private struct CalendarDayCell: View",
            in: Self.calendarViewSource()
        )

        XCTAssertTrue(
            dayCell.contains(".accessibilityElement(children: .ignore)"),
            "Nested schedule/comparison/todo views must not duplicate the day label"
        )
        XCTAssertTrue(
            dayCell.contains(".accessibilityActions"),
            "Collapsing the cell must retain direct VoiceOver actions for visible Todos"
        )
        XCTAssertTrue(
            dayCell.contains(".accessibilityIdentifier(\"calendar.day.\\(day.cell.date.rawValue)\")"),
            "Every day needs a stable, unique accessibility target for VoiceOver and UI automation"
        )
    }

    func testCalendarDayCellUsesTheFlatTileWithASelectionRingThatWinsOverToday() throws {
        let source = try Self.calendarViewSource()
        let dayCell = try Self.declaration(
            named: "private struct CalendarDayCell: View",
            in: source
        )
        let styleURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Dutypark/Components/DPCalendarCellStyle.swift")
        let style = try String(contentsOf: styleURL, encoding: .utf8)
        let tile = try Self.declaration(
            named: "nonisolated struct DPCalendarDayTile<Accessory: View, Content: View>: View",
            in: style
        )

        XCTAssertTrue(dayCell.contains("DPCalendarDayTile("), "The month cell should be drawn by the shared flat tile")
        // Quick duty editing still lifts today, like the month view, and its focus ring
        // then follows the lifted card instead of today vanishing.
        XCTAssertTrue(
            dayCell.contains("isToday: isToday,"),
            "Today keeps its lifted card in quick duty editing as well"
        )
        XCTAssertFalse(dayCell.contains("isToday && !hidesDetails"))
        XCTAssertTrue(
            dayCell.contains("highlighted && hidesDetails ? DPColor.accent : nil"),
            "Only quick duty focus keeps a persistent border, in accent"
        )
        XCTAssertFalse(
            dayCell.contains("hidesDetails ? DPColor.accent : DPColor.warning"),
            "A jumped-to date is no longer left with a persistent warning border"
        )
        XCTAssertTrue(
            dayCell.contains(".anchorPreference(key: CalendarDateSpotlightTargetKey.self, value: .bounds)"),
            "A jumped-to date reports its frame so the grid can dim around it"
        )
        XCTAssertFalse(dayCell.contains("opacity(0.45)"), "Out-of-month days are faded by colour, not opacity")
        XCTAssertTrue(
            tile.contains("DPCalendarCellStyle.cellBackground(dutyColor: dutyColor, isCurrentMonth: isCurrentMonth)"),
            "The duty fill stays the tile's source of truth"
        )
        XCTAssertTrue(
            tile.contains("DPCalendarTileRing(hasHighlight: highlight != nil)"),
            "The tile draws only a selection ring; today has none"
        )
        XCTAssertTrue(tile.contains("DPCalendarTodayLift"), "Today is marked by the lifted card")
        XCTAssertFalse(tile.contains("DPCalendarTodayStrip"), "Today's red date strip is gone")
        XCTAssertTrue(
            dayCell.contains("CalendarDateSpotlightTarget(bounds: $0, lift: isToday ? liftPlacement : nil)"),
            "A spotlit today reports its lift so the spotlight hole follows the lifted card"
        )
        XCTAssertFalse(tile.contains("DPCalendarTodayRing"), "Today no longer draws a ring")
    }

    func testOnlyTheDisplayedMonthsOwnDayCutsTheSpotlightHole() throws {
        let source = try Self.calendarViewSource()
        let body = try Self.declaration(named: "private func calendarMonthBody(", in: source)

        // A swipe lays out the neighbouring months too, and their outside-month copy
        // of the date must not win the first-anchor reduce and dim the visible grid.
        XCTAssertTrue(
            body.contains("isSpotlit: day.cell.isCurrentMonth && model.dateFlash?.date == day.cell.date"),
            "Only the in-month cell of the flashed date, on its own month's page, is spotlit"
        )
    }

    func testAJumpedToDateIsSpotlitByDimmingTheRestOfTheGrid() throws {
        let source = try Self.calendarViewSource()
        let grid = try Self.declaration(named: "private var calendarGrid: some View", in: source)
        let spotlight = try Self.declaration(named: "private struct CalendarDateSpotlight: View", in: source)
        let content = try Self.declaration(named: "private var calendarContent: some View", in: source)

        XCTAssertFalse(source.contains("CalendarDateFlashRing"), "The amber flash ring is gone")
        XCTAssertFalse(source.contains("DPColor.warning.opacity(0.18)"), "No warning wash remains")
        XCTAssertTrue(
            grid.contains(".overlayPreferenceValue(CalendarDateSpotlightTargetKey.self)"),
            "One dim layer covers the whole grid, weekday strip included"
        )
        XCTAssertTrue(grid.contains("CalendarDateSpotlight(target:"), "The grid dims around the flashed day")
        XCTAssertTrue(grid.contains(".id(flash.id)"), "Each new flash restarts the spotlight, even on the same date")
        XCTAssertTrue(spotlight.contains("FillStyle(eoFill: true)"), "The flashed day is cut out of the dim layer")
        XCTAssertTrue(spotlight.contains("Color.black"), "The rest of the grid is darkened, not tinted")
        XCTAssertTrue(spotlight.contains(".allowsHitTesting(false)"), "Taps reach the days under the dim layer")
        XCTAssertFalse(spotlight.contains("blur"), "Spotlight B only darkens")
        XCTAssertFalse(spotlight.contains("scaleEffect"), "Spotlight B does not lift the day")
        XCTAssertFalse(
            spotlight.contains("accessibilityReduceMotion"),
            "A fading dim is not motion, so Reduce Motion keeps the same timeline"
        )
        XCTAssertTrue(content.contains("ScrollViewReader"), "The month body can be scrolled to a day")
        XCTAssertTrue(
            source.contains(".onChange(of: isDateSpotlightRevealable, initial: true)"),
            "The view tells the model when the grid is visible and uncovered"
        )
        XCTAssertTrue(
            source.contains("hasFinishedAppearing && !isSearchCoverOnScreen"),
            "A spotlight waits for a push to finish and for the search to close"
        )
        // UIKit still slides the cover and its frosted backdrop away after `showsSearch`
        // turns false; a dim started then is revealed top-down as the backdrop leaves.
        XCTAssertFalse(
            source.contains("hasFinishedAppearing && !showsSearch"),
            "The binding turning false is not the cover being gone"
        )
        XCTAssertTrue(
            source.contains(".fullScreenCover(isPresented: $showsSearch, onDismiss: { isSearchCoverOnScreen = false })"),
            "The search counts as closed only once its dismissal has finished"
        )
        XCTAssertTrue(
            source.contains("override func viewDidAppear"),
            "Appearance is settled only once UIKit reports the transition finished, not at onAppear"
        )
        XCTAssertTrue(
            content.contains(".onChange(of: model.dateFlash?.id)"),
            "Only a new flash brings its day into view, not ordinary navigation"
        )
        XCTAssertTrue(
            content.contains("anchor: nil"),
            "The scroll moves only as far as needed to show the whole day, and not at all when it is visible"
        )
    }

    func testAMemberCalendarIsPushedOntoTheStackOfTheTabItWasOpenedFrom() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let calendarSource = try String(
            contentsOf: projectRoot.appending(path: "Dutypark/Features/Calendar/CalendarView.swift"),
            encoding: .utf8
        )
        // The identity bar's chevron is the back control of a pushed member calendar, and
        // the screen is genuinely pushed, so the back action is a pop and the system edge
        // gesture is restored instead of being re-implemented.
        for wiring in [
            "private let isPushedMemberCalendar: Bool",
            "isPushed: Bool = false",
            "@Environment(\\.dismiss) private var dismiss",
            "private var memberBackAction: (() -> Void)?",
            "guard isPushedMemberCalendar else { return nil }",
            "DPHapticCenter.shared.emit(.routine)",
            "dismiss()",
            "Button(action: memberBackAction)",
            ".navigationBarBackButtonHidden(isPushedMemberCalendar)",
            ".dpInteractivePopGestureEnabled()",
            "calendar.member.back",
            "chevron.left",
        ] {
            XCTAssertTrue(calendarSource.contains(wiring), "CalendarView is missing: \(wiring)")
        }
        // Whose calendar it is no longer decides whether there is a way back: opening
        // your own calendar from a team shift grid or from Admin pushes it too.
        XCTAssertFalse(calendarSource.contains("if let onBack, !model.isMyCalendar"))
        // `DPModalHeader(onBack:)` in the Day detail modal is unrelated; what must not come
        // back is the screen-level back closure the pushed calendar replaced.
        for staleWiring in ["private let onBack", "self.onBack = onBack", "Button(action: onBack)"] {
            XCTAssertFalse(calendarSource.contains(staleWiring), "CalendarView still has: \(staleWiring)")
        }
        XCTAssertFalse(
            calendarSource.contains("dpSwipeBackGesture"),
            "The stopgap swipe recognizer is replaced by the real interactive pop"
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: projectRoot.appending(path: "Dutypark/Components/DPSwipeBackGesture.swift").path
            )
        )

        let rootSource = try String(
            contentsOf: projectRoot.appending(path: "Dutypark/App/RootTabView.swift"),
            encoding: .utf8
        )
        for wiring in [
            // Every tab that can open a member calendar owns a navigation stack for it.
            "@State private var homePath: [HomeDestination] = []",
            "@State private var calendarPath: [MemberCalendarRoute] = []",
            "@State private var teamPath: [MemberCalendarRoute] = []",
            "@State private var morePath: [MoreDestination] = []",
            "NavigationStack(path: path)",
            ".navigationDestination(for: MemberCalendarRoute.self)",
            ".navigationDestination(for: MoreDestination.self)",
            "case .memberCalendar(let route):",
            "isPushed: true",
            // The calendar is pushed onto the stack of the tab it was opened from.
            "homePath.append(.memberCalendar(route))",
            "teamPath.append(route)",
            "morePath.append(.memberCalendar(route))",
            "calendarPath.append(route)",
            "selectedTab = host",
            // Routed entries have nothing behind them, so they push onto the calendar
            // tab whose root is the authenticated member's own calendar.
            "private func routeToMemberCalendar(_ memberID: MemberID)",
            "routeToMemberCalendar(memberID)",
            "calendarPath = [route]",
        ] {
            XCTAssertTrue(rootSource.contains(wiring), "RootTabView is missing: \(wiring)")
        }
        // The origin machinery only existed to fake a back destination for a screen
        // that replaced the calendar tab root.
        for removed in [
            "calendarOrigin",
            "CalendarOrigin",
            "closeMemberCalendar",
            "calendarBackTab",
            "CalendarTarget",
            "navigationDestination(item: $moreDestination)",
        ] {
            XCTAssertFalse(rootSource.contains(removed), "RootTabView still carries: \(removed)")
        }

        let catalog = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: Data(contentsOf: projectRoot.appending(path: "Dutypark/Features/Calendar/Calendar.xcstrings"))
            ) as? [String: Any]
        )
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])
        let entry = try XCTUnwrap(strings["calendar.member.back"] as? [String: Any])
        let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any])
        for language in ["en", "ko"] {
            let localization = try XCTUnwrap(localizations[language] as? [String: Any])
            let stringUnit = try XCTUnwrap(localization["stringUnit"] as? [String: Any])
            XCTAssertEqual(stringUnit["state"] as? String, "translated")
            XCTAssertFalse((stringUnit["value"] as? String ?? "").isEmpty)
        }
    }

    func testComparedDutyRetainsProfileMetadataForCalendarAvatar() async throws {
        let response = OtherDutyResponse(
            memberId: 2,
            name: "Profile friend",
            hasProfilePhoto: true,
            profilePhotoVersion: 17,
            duties: [DutyDTO(
                year: 2026,
                month: 8,
                day: 12,
                dutyType: "Day",
                dutyColor: "#3B82F6",
                isOff: false,
                dutyTypeId: 7,
                source: .override
            )]
        )
        let repository = CalendarRepositoryMock(otherDuties: [response])
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12))
        model.comparedMemberIDs = [response.memberId]

        await model.load()

        let item = try XCTUnwrap(
            model.days.first { $0.cell.day == 12 }?.comparedDuties.first
        )
        XCTAssertEqual(item.memberID, response.memberId)
        XCTAssertEqual(item.name, response.name)
        XCTAssertTrue(item.hasProfilePhoto)
        XCTAssertEqual(item.profilePhotoVersion, response.profilePhotoVersion)
    }

    func testSharedFriendTagSelectorMergesCurrentAndSelectedStaleItems() {
        let current = tagItem(id: 1, name: "Current name", team: "New team", isFamily: true, displayOrder: 2)
        let staleDuplicate = tagItem(id: 1, name: "Old name", team: "Old team")
        let selectedStale = tagItem(id: 2, name: "Former friend", team: "Previous team")
        let unselectedStale = tagItem(id: 3, name: "Hidden", team: nil)

        let merged = DPFriendTagSelectionLogic.mergedItems(
            items: [current],
            preservedItems: [staleDuplicate, selectedStale, unselectedStale],
            selection: [1, 2]
        )

        XCTAssertEqual(merged.map(\.id), [1, 2])
        XCTAssertEqual(merged.first, current, "The current friend record must win over a stale summary")
    }

    func testSharedFriendTagSelectorUsesPinFamilyNameAndIDOrder() {
        let items = [
            tagItem(id: 9, name: "Zed", team: nil),
            tagItem(id: 8, name: "Amy", team: nil, isFamily: false),
            tagItem(id: 7, name: "Zed", team: nil, isFamily: true),
            tagItem(id: 6, name: "Amy", team: nil, isFamily: true),
            tagItem(id: 5, name: "Same", team: nil, displayOrder: 2),
            tagItem(id: 4, name: "Same", team: nil, displayOrder: 2),
            tagItem(id: 3, name: "Ordered", team: nil, displayOrder: 1)
        ]

        let merged = DPFriendTagSelectionLogic.mergedItems(
            items: items,
            preservedItems: [],
            selection: []
        )

        XCTAssertEqual(merged.map(\.id), [3, 4, 5, 6, 7, 8, 9])
    }

    func testSharedFriendTagSelectorFiltersNameAndTeamIndependentlyOfSelection() {
        let items = [
            tagItem(id: 1, name: "Alice", team: "Emergency"),
            tagItem(id: 2, name: "Bob", team: "Emergency"),
            tagItem(id: 3, name: "Carol", team: "Ward")
        ]

        XCTAssertEqual(
            DPFriendTagSelectionLogic.visibleItems(items: items, query: "emerg").map(\.id),
            [1, 2]
        )
        XCTAssertEqual(
            DPFriendTagSelectionLogic.visibleItems(items: items, query: "alice").map(\.id),
            [1]
        )
        XCTAssertEqual(
            DPFriendTagSelectionLogic.visibleItems(items: items, query: "   ").map(\.id),
            [1, 2, 3],
            "A blank query keeps the whole rail browsable"
        )
    }

    func testSharedFriendTagRailKeepsThreePortraitsVisibleAtAnyFormWidth() {
        let spacing: CGFloat = 8

        // The labelled schedule editor column on the smallest supported phone is the tightest rail.
        let narrow = DPFriendTagSelectionLogic.cardWidth(
            availableWidth: 217, spacing: spacing, minimum: 60, maximum: 88
        )
        XCTAssertLessThanOrEqual(
            narrow * 3 + spacing * 2, 217,
            "Three portraits must fit the narrowest form without clipping the third"
        )

        XCTAssertEqual(
            DPFriendTagSelectionLogic.cardWidth(
                availableWidth: 900, spacing: spacing, minimum: 60, maximum: 88
            ),
            88,
            "A roomy container must not stretch portraits past the comfortable maximum"
        )
        XCTAssertEqual(
            DPFriendTagSelectionLogic.cardWidth(
                availableWidth: 40, spacing: spacing, minimum: 60, maximum: 88
            ),
            60,
            "A collapsed container must not shrink portraits below the legible minimum"
        )
    }

    func testFriendTagAdaptersSkipNilMemberIDs() {
        let member = MemberDTO(
            id: nil, name: "No ID", email: nil, teamId: nil, team: nil,
            calendarVisibility: .friends, kakaoId: nil, naverId: nil,
            hasPassword: false, hasProfilePhoto: false, profilePhotoVersion: 0
        )
        let preview = MemberPreviewDTO(
            id: nil, name: "No ID", teamId: nil, team: nil,
            hasProfilePhoto: false, profilePhotoVersion: 0
        )

        XCTAssertNil(DPFriendTagAdapter.item(member))
        XCTAssertNil(DPFriendTagAdapter.item(preview))
        XCTAssertNil(TodoFriendTagAdapter.item(preview))
    }

    func testSharedFriendTagSelectionMapsPayloadInStableOrder() {
        XCTAssertEqual(DPFriendTagSelectionLogic.sortedIDs([30, 10, 20]), [10, 20, 30])
    }

    func testScheduleFriendTagSelectorRemainsVisibleForSelectedStaleTags() {
        XCTAssertTrue(ScheduleFriendTagSelectorPolicy.shouldShow(
            isMyCalendar: true,
            currentFriendCount: 0,
            selectedIDs: [42],
            preservedValidIDCount: 1
        ))
        XCTAssertTrue(ScheduleFriendTagSelectorPolicy.shouldShow(
            isMyCalendar: true,
            currentFriendCount: 0,
            selectedIDs: [],
            preservedValidIDCount: 1
        ))
        XCTAssertFalse(ScheduleFriendTagSelectorPolicy.shouldShow(
            isMyCalendar: true,
            currentFriendCount: 0,
            selectedIDs: [],
            preservedValidIDCount: 0
        ))
        XCTAssertFalse(ScheduleFriendTagSelectorPolicy.shouldShow(
            isMyCalendar: false,
            currentFriendCount: 1,
            selectedIDs: [42],
            preservedValidIDCount: 1
        ))
    }

    func testSharedFriendTagStringsResolveInEveryLocale() throws {
        let keys = [
            "friendTag.clear", "friendTag.clearSearch", "friendTag.clearShort", "friendTag.empty",
            "friendTag.expand", "friendTag.noneSelected", "friendTag.notSelectedState",
            "friendTag.remove", "friendTag.search", "friendTag.selected", "friendTag.selectedState",
            "friendTag.title"
        ]

        for locale in ["en", "ko"] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: locale, withExtension: "lproj"))
            let bundle = try XCTUnwrap(Bundle(url: url))
            for key in keys {
                XCTAssertNotEqual(
                    bundle.localizedString(forKey: key, value: key, table: "Localizable"),
                    key,
                    "Missing \(key) for \(locale)"
                )
            }
        }
    }

    func testScheduleFormStringsResolveFromCalendarTableInEveryLocale() throws {
        let keys = [
            "calendar.schedule.attachments",
            "calendar.schedule.content.placeholder",
            "calendar.schedule.description.placeholder",
            "calendar.schedule.start",
            "calendar.schedule.end",
            "calendar.schedule.time.add",
            "calendar.schedule.time.remove",
            "calendar.schedule.tags.search",
            "calendar.schedule.tags.selected",
            "calendar.schedule.tags.selectedOnly",
            "calendar.schedule.tags.clear",
            "calendar.schedule.tags.empty",
            "calendar.search.short",
            "calendar.compare.empty",
            "calendar.compare.reset",
            "calendar.todo.manage",
            "calendar.search.hint",
            "calendar.search.empty",
            "calendar.search.summary",
            "calendar.schedule.delete.confirm.title",
            "calendar.schedule.delete.confirm.message",
            "calendar.schedule.untag.confirm.title",
            "calendar.schedule.untag.confirm.message",
            "calendar.dday.detail.title",
            "calendar.dday.edit.action",
            "calendar.dday.pin.action",
            "calendar.dday.delete.confirm.title",
            "calendar.dday.delete.confirm.message",
            "calendar.month.current",
            "calendar.discard.title",
            "calendar.discard.message",
            "calendar.discard.action"
        ]

        for locale in ["en", "ko"] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: locale, withExtension: "lproj"))
            let bundle = try XCTUnwrap(Bundle(url: url))
            for key in keys {
                XCTAssertNotEqual(
                    bundle.localizedString(forKey: key, value: key, table: "Calendar"),
                    key,
                    "Missing \(key) for \(locale)"
                )
            }
        }
    }

    func testDDayDetailMutationsAreOnlyAvailableOnMyCalendar() {
        XCTAssertTrue(CalendarDDayDetailPolicy.canManage(isMyCalendar: true))
        XCTAssertFalse(CalendarDDayDetailPolicy.canManage(isMyCalendar: false))
    }

    func testDestructiveModalRejectsDuplicateConfirmationWhileWorking() {
        XCTAssertTrue(CalendarDestructiveActionPolicy.canBegin(isWorking: false))
        XCTAssertFalse(CalendarDestructiveActionPolicy.canBegin(isWorking: true))
    }

    func testDDayEditorHasNoDeleteOfItsOwn() throws {
        // Delete lives only in the D-Day detail footer.
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appending(path: "Dutypark/Features/Calendar/CalendarView.swift"),
            encoding: .utf8
        )
        let start = try XCTUnwrap(source.range(of: "private struct DDayEditorView: View"))
        let end = try XCTUnwrap(source.range(of: "nonisolated enum DDayEditorDismissalPolicy", range: start.upperBound..<source.endIndex))
        let editor = String(source[start.lowerBound..<end.lowerBound])

        XCTAssertFalse(editor.contains("calendar.delete"))
        XCTAssertFalse(editor.contains("onDeleteRequest"))
        XCTAssertFalse(editor.contains("DPDestructiveButtonStyle"))
        XCTAssertFalse(source.contains("CalendarDDayEditorDeleteRoutingPolicy"))

        // Delete stays reachable from the detail.
        let detail = try XCTUnwrap(source.range(of: "private struct DDayDetailModal: View"))
        let detailStart = try XCTUnwrap(source.range(of: "private var footerActions: some View {", range: detail.upperBound..<source.endIndex))
        let detailEnd = try XCTUnwrap(source.range(of: "private func detailField(", range: detailStart.upperBound..<source.endIndex))
        let detailFooter = String(source[detailStart.lowerBound..<detailEnd.lowerBound])
        XCTAssertTrue(detailFooter.contains("Button(action: delete)"))
        // The detail's delete only opens a confirmation, so it is not a final action
        // and takes the destructive outline rather than a red fill.
        XCTAssertTrue(detailFooter.contains(".buttonStyle(DPDestructiveOutlineButtonStyle())"))
        XCTAssertFalse(detailFooter.contains("DPDestructiveButtonStyle()"))
        let delete = try XCTUnwrap(detailFooter.range(of: "Button(action: delete)"))
        let edit = try XCTUnwrap(detailFooter.range(of: "Button(action: edit)"))
        XCTAssertLessThan(delete.lowerBound, edit.lowerBound)
        guard delete.lowerBound < edit.lowerBound else { return }
        XCTAssertTrue(detailFooter[delete.lowerBound..<edit.lowerBound].contains("alignment: .leading"))
        XCTAssertTrue(detailFooter[edit.lowerBound...].contains(".buttonStyle(DPPrimaryButtonStyle())"))
        XCTAssertTrue(detailFooter[edit.lowerBound...].contains("alignment: .trailing"))
    }

    func testQuickDutyStatusSharesTheExitRowAndControlsHaveFullTouchTargets() throws {
        let source = try Self.calendarViewSource()
        let panel = try Self.declaration(named: "private var quickDutyPanel:", in: source)
        let header = try Self.declaration(named: "private var editModeHeader:", in: source)
        XCTAssertTrue(header.contains("calendar.duty.quick.active"))
        XCTAssertTrue(header.contains("calendar.duty.quick.exit"))
        XCTAssertFalse(header.contains("calendar.duty.quick.description"))
        XCTAssertTrue(panel.contains("calendar.duty.quick.description"))

        let bar = try Self.declaration(named: "private var quickDutyBar:", in: source)
        XCTAssertTrue(bar.contains("calendar.duty.quick.prevDay"))
        XCTAssertTrue(bar.contains("calendar.duty.quick.nextDay"))
        let step = try Self.declaration(named: "private func quickDutyStep(", in: source)
        XCTAssertTrue(step.contains(".frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)"))
        XCTAssertTrue(step.contains(".contentShape(Rectangle())"))
        let type = try Self.declaration(named: "private func quickDutyButton(", in: source)
        XCTAssertTrue(type.contains("minWidth: DPSize.minimumTouchTarget, minHeight: DPSize.minimumTouchTarget"))
    }

    func testDDayStepTargetsUseTheFullWidthAndTouchHeightInsideTheirLabels() throws {
        let buttons = try Self.declaration(named: "private var dayStepButtons: some View", in: Self.calendarViewSource())
        XCTAssertTrue(buttons.contains("[-7, -1, 0, 1, 7]"))
        XCTAssertTrue(buttons.contains("minWidth: 0, maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget"))
        XCTAssertTrue(buttons.contains(".contentShape(Rectangle())"))
        XCTAssertTrue(buttons.contains(".buttonStyle(.plain)"))
    }

    func testComparisonNumbersAreSharedByLegendAndAccessibleCalendarCells() throws {
        let source = try Self.calendarViewSource()
        XCTAssertTrue(source.contains("comparisonLegend"))
        XCTAssertTrue(source.contains("selection: model.comparedMemberIDs"))
        XCTAssertTrue(source.contains("comparedDutyChip(item, number: index + 1)"))
        XCTAssertTrue(source.contains(".accessibilityValue(Text(verbatim: comparisonDescription))"))
    }

    func testDDayEditorKeepsTheNameInViewWhileTheDateCalendarIsOpen() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appending(path: "Dutypark/Features/Calendar/CalendarView.swift"),
            encoding: .utf8
        )
        let start = try XCTUnwrap(source.range(of: "private struct DDayEditorView: View"))
        let end = try XCTUnwrap(source.range(of: "nonisolated enum DDayEditorDismissalPolicy", range: start.upperBound..<source.endIndex))
        let editor = String(source[start.lowerBound..<end.lowerBound])

        // The open calendar anchors the scroll at the name, not the date, so the name stays on screen.
        XCTAssertTrue(editor.contains("scrollTarget: isDateCalendarOpen ? Field.title : focusedField"))
        // The day steps step aside while the calendar is open, which leaves room for the name.
        XCTAssertTrue(editor.contains("if !isDateCalendarOpen {\n                dayStepButtons\n            }"))
    }

    func testDDayDeleteSuccessAuthorizesThenYieldsBeforeDismissingPresentation() async {
        var events: [String] = []

        await CalendarDDayDeleteSuccessDismissalPolicy.prepareForDismiss(
            authorizeDismiss: {
                events.append("authorized")
            },
            dismissPresentation: {
                events.append("dismissed")
            },
            yieldTurn: {
                events.append("yielded")
            }
        )

        XCTAssertEqual(events, ["authorized", "yielded", "dismissed"])
    }

    func testCalendarModalDismissabilityBlocksEditorsAndWorkingMutations() {
        XCTAssertTrue(CalendarModalDismissabilityPolicy.dayCanDismiss(
            isEditorWorking: false,
            hasDestructiveAction: false,
            isPerformingDestructiveAction: false
        ))
        XCTAssertFalse(CalendarModalDismissabilityPolicy.dayCanDismiss(
            isEditorWorking: true,
            hasDestructiveAction: false,
            isPerformingDestructiveAction: false
        ))
        XCTAssertFalse(CalendarModalDismissabilityPolicy.dayCanDismiss(
            isEditorWorking: false,
            hasDestructiveAction: true,
            isPerformingDestructiveAction: false
        ))
        XCTAssertFalse(CalendarModalDismissabilityPolicy.dayCanDismiss(
            isEditorWorking: false,
            hasDestructiveAction: false,
            isPerformingDestructiveAction: true
        ))
        XCTAssertTrue(CalendarModalDismissabilityPolicy.dDayCanDismiss(
            isWorking: false,
            isConfirmingDelete: false,
            deleteSucceeded: false
        ))
        XCTAssertFalse(CalendarModalDismissabilityPolicy.dDayCanDismiss(
            isWorking: true,
            isConfirmingDelete: false,
            deleteSucceeded: false
        ))
        XCTAssertFalse(CalendarModalDismissabilityPolicy.dDayCanDismiss(
            isWorking: false,
            isConfirmingDelete: true,
            deleteSucceeded: false
        ))
    }

    func testDDayModalCanDismissAfterDeleteSucceedsWhileConfirmationRouteIsStillActive() {
        XCTAssertTrue(CalendarModalDismissabilityPolicy.dDayCanDismiss(
            isWorking: false,
            isConfirmingDelete: true,
            deleteSucceeded: true
        ))
    }

    func testScheduleEditorDisablesInteractionsWhileAttachmentIsUploading() {
        XCTAssertTrue(
            ScheduleEditorInteractionPolicy.interactionsDisabled(
                isSaving: false,
                isUploading: true
            )
        )
        XCTAssertTrue(
            ScheduleEditorInteractionPolicy.interactionsDisabled(
                isSaving: true,
                isUploading: false
            )
        )
        XCTAssertFalse(
            ScheduleEditorInteractionPolicy.interactionsDisabled(
                isSaving: false,
                isUploading: false
            )
        )
        XCTAssertTrue(
            ScheduleEditorInteractionPolicy.interactionsDisabled(
                isSaving: false,
                isUploading: false,
                isDiscarding: true
            )
        )
    }

    func testScheduleEditorDismissalDetectsFieldAndAttachmentChanges() {
        let initialDate = Date(timeIntervalSince1970: 100)
        let attachmentID = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
        let unchanged = ScheduleEditorDismissalPolicy.isDirty(
            initialContent: "Shift", content: "Shift",
            initialDescription: "Notes", description: "Notes",
            initialVisibility: .family, visibility: .family,
            initialStart: initialDate, start: initialDate,
            initialEnd: initialDate, end: initialDate,
            initialTagIDs: [1], tagIDs: [1],
            initialAttachmentIDs: [attachmentID], attachmentIDs: [attachmentID],
            hasAttachmentSession: false
        )
        XCTAssertFalse(unchanged)

        XCTAssertTrue(ScheduleEditorDismissalPolicy.isDirty(
            initialContent: "Shift", content: "Changed",
            initialDescription: "Notes", description: "Notes",
            initialVisibility: .family, visibility: .family,
            initialStart: initialDate, start: initialDate,
            initialEnd: initialDate, end: initialDate,
            initialTagIDs: [1], tagIDs: [1],
            initialAttachmentIDs: [attachmentID], attachmentIDs: [attachmentID],
            hasAttachmentSession: false
        ))
        XCTAssertTrue(ScheduleEditorDismissalPolicy.isDirty(
            initialContent: "Shift", content: "Shift",
            initialDescription: "Notes", description: "Notes",
            initialVisibility: .family, visibility: .family,
            initialStart: initialDate, start: initialDate,
            initialEnd: initialDate, end: initialDate,
            initialTagIDs: [1], tagIDs: [1],
            initialAttachmentIDs: [attachmentID], attachmentIDs: [attachmentID],
            hasAttachmentSession: true
        ))
    }

    func testScheduleEditorTreatsMidnightAsNoTime() {
        let calendar = CalendarDateSupport.calendar
        let midnight = Self.moment(2026, 8, 19, 0, 0)
        let morning = Self.moment(2026, 8, 19, 9, 30)

        XCTAssertNil(ScheduleEditorTimePolicy.time(of: midnight, calendar: calendar))
        XCTAssertEqual(ScheduleEditorTimePolicy.time(of: morning, calendar: calendar), morning)
    }

    func testScheduleEditorCombinesADateWithItsOptionalTime() {
        let calendar = CalendarDateSupport.calendar
        let day = Self.moment(2026, 8, 19, 0, 0)
        let timeOnAnotherDay = Self.moment(2026, 1, 2, 14, 45)

        XCTAssertEqual(
            ScheduleEditorTimePolicy.combine(date: day, time: nil, calendar: calendar),
            Self.moment(2026, 8, 19, 0, 0)
        )
        XCTAssertEqual(
            ScheduleEditorTimePolicy.combine(date: day, time: timeOnAnotherDay, calendar: calendar),
            Self.moment(2026, 8, 19, 14, 45)
        )
    }

    /// Splitting a stored value and folding it straight back must reproduce it exactly,
    /// otherwise merely opening an untouched editor would look dirty and warn on close.
    func testScheduleEditorRoundTripsAStoredValueUnchanged() {
        let calendar = CalendarDateSupport.calendar
        for stored in [Self.moment(2026, 8, 19, 0, 0), Self.moment(2026, 8, 19, 21, 5)] {
            XCTAssertEqual(
                ScheduleEditorTimePolicy.combine(
                    date: stored,
                    time: ScheduleEditorTimePolicy.time(of: stored, calendar: calendar),
                    calendar: calendar
                ),
                stored
            )
        }
    }

    /// The model rejects an end before the start, so "start at 22:00, no end time" has to be
    /// stored as an end equal to the start — otherwise the editor could not save it at all.
    func testScheduleEditorCollapsesASameDayEndWithoutATimeOntoTheStart() {
        let calendar = CalendarDateSupport.calendar
        let start = Self.moment(2026, 8, 19, 22, 0)

        XCTAssertEqual(
            ScheduleEditorTimePolicy.effectiveEnd(
                start: start,
                endDate: Self.moment(2026, 8, 19, 0, 0),
                endTime: nil,
                calendar: calendar
            ),
            start
        )
        XCTAssertEqual(
            ScheduleEditorTimePolicy.effectiveEnd(
                start: start,
                endDate: Self.moment(2026, 8, 21, 0, 0),
                endTime: nil,
                calendar: calendar
            ),
            Self.moment(2026, 8, 21, 0, 0)
        )
        XCTAssertEqual(
            ScheduleEditorTimePolicy.effectiveEnd(
                start: start,
                endDate: Self.moment(2026, 8, 19, 0, 0),
                endTime: Self.moment(2026, 1, 2, 23, 30),
                calendar: calendar
            ),
            Self.moment(2026, 8, 19, 23, 30)
        )
        // An end date before the start stays invalid instead of being quietly bumped.
        XCTAssertEqual(
            ScheduleEditorTimePolicy.effectiveEnd(
                start: start,
                endDate: Self.moment(2026, 8, 18, 0, 0),
                endTime: nil,
                calendar: calendar
            ),
            Self.moment(2026, 8, 18, 0, 0)
        )
    }

    /// A stored end that equals the start carries no end time of its own, so the editor
    /// leaves that field empty and folds it back to the same value on save.
    func testScheduleEditorReadsAnEndEqualToTheStartAsNoEndTime() {
        let calendar = CalendarDateSupport.calendar
        let start = Self.moment(2026, 8, 19, 9, 0)

        XCTAssertNil(ScheduleEditorTimePolicy.endTime(of: start, start: start, calendar: calendar))
        XCTAssertEqual(
            ScheduleEditorTimePolicy.endTime(
                of: Self.moment(2026, 8, 19, 18, 0),
                start: start,
                calendar: calendar
            ),
            Self.moment(2026, 8, 19, 18, 0)
        )
        XCTAssertEqual(
            ScheduleEditorTimePolicy.effectiveEnd(
                start: start,
                endDate: start,
                endTime: nil,
                calendar: calendar
            ),
            start
        )
    }

    func testScheduleEditorDefaultStartTimeTakesTheNextHourAndAvoidsMidnight() {
        let calendar = CalendarDateSupport.calendar
        let day = Self.moment(2026, 8, 19, 0, 0)

        XCTAssertEqual(
            ScheduleEditorTimePolicy.defaultStartTime(
                on: day,
                now: Self.moment(2026, 1, 2, 9, 15),
                calendar: calendar
            ),
            Self.moment(2026, 8, 19, 10, 0)
        )
        // 23:xx would roll over to midnight, which the model reads back as "no time".
        XCTAssertEqual(
            ScheduleEditorTimePolicy.defaultStartTime(
                on: day,
                now: Self.moment(2026, 1, 2, 23, 40),
                calendar: calendar
            ),
            Self.moment(2026, 8, 19, 9, 0)
        )
    }

    func testScheduleEditorDefaultEndIsAlwaysAVisibleTimeAfterTheStart() {
        let calendar = CalendarDateSupport.calendar
        let sameDay = Self.moment(2026, 8, 19, 0, 0)

        XCTAssertEqual(
            ScheduleEditorTimePolicy.defaultEnd(
                start: Self.moment(2026, 8, 19, 10, 0),
                endDate: sameDay,
                calendar: calendar
            ),
            Self.moment(2026, 8, 19, 11, 0)
        )
        // An hour later would cross midnight, which reads back as no time at all.
        XCTAssertEqual(
            ScheduleEditorTimePolicy.defaultEnd(
                start: Self.moment(2026, 8, 19, 23, 0),
                endDate: sameDay,
                calendar: calendar
            ),
            Self.moment(2026, 8, 19, 23, 59)
        )
        XCTAssertEqual(
            ScheduleEditorTimePolicy.defaultEnd(
                start: Self.moment(2026, 8, 19, 23, 30),
                endDate: Self.moment(2026, 8, 20, 0, 0),
                calendar: calendar
            ),
            Self.moment(2026, 8, 20, 23, 59)
        )
        // Nothing later is left on the start's own day, so the end rolls over.
        XCTAssertEqual(
            ScheduleEditorTimePolicy.defaultEnd(
                start: Self.moment(2026, 8, 31, 23, 59),
                endDate: Self.moment(2026, 8, 31, 0, 0),
                calendar: calendar
            ),
            Self.moment(2026, 9, 1, 0, 59)
        )
    }

    /// The per-locale width is only the column's floor: Korean labels are short, Latin ones need
    /// room for the longest of them before anything is measured.
    func testFormLabelColumnIsTwoCharactersWideInKorean() {
        let korean = CalendarVisualLogic.formLabelWidth(locale: Locale(identifier: "ko_KR"))
        let english = CalendarVisualLogic.formLabelWidth(locale: Locale(identifier: "en_US"))

        XCTAssertEqual(korean, 28)
        XCTAssertLessThan(korean, english)
    }

    /// A label wrapped inside the column ("공개\n범위") read as two labels and made its row taller
    /// than the control beside it, so the column grows to the widest label kept on one line —
    /// never narrower than the locale's floor, and whole points so it does not shimmer.
    func testFormLabelColumnFitsTheWidestLabelOnOneLine() throws {
        XCTAssertEqual(CalendarVisualLogic.formLabelColumnWidth(minimum: 28, labelWidths: [26, 55.2, 41]), 56)
        XCTAssertEqual(CalendarVisualLogic.formLabelColumnWidth(minimum: 88, labelWidths: [61, 74]), 88)
        XCTAssertEqual(CalendarVisualLogic.formLabelColumnWidth(minimum: 28, labelWidths: []), 28)

        let label = try Self.declaration(named: "private func rowLabel", in: try Self.scheduleEditorSource())
        XCTAssertTrue(label.contains(".lineLimit(1)"), "A label never wraps")
        XCTAssertTrue(label.contains(".fixedSize()"), "A label is measured at its own width")
        XCTAssertTrue(label.contains("labelWidths[key] ="), "Each label reports the width it needs")
    }

    /// Every row of the editor hangs its label off the one shared width token, and the date
    /// bounds are no exception: they go through the very row builder the rest of the form uses,
    /// so a start or end label cannot drift away from the fields above and below it.
    func testScheduleEditorRowLabelsShareOneWidthToken() throws {
        let source = try Self.calendarViewSource()
        let section = try Self.declaration(
            named: "private var scheduleDateSection: some View",
            in: try Self.scheduleEditorSource()
        )

        XCTAssertTrue(source.contains(".frame(width: labelColumnWidth, alignment: .leading)"))
        XCTAssertFalse(
            source.contains(".frame(width: 64, alignment: .leading)"),
            "Every row label takes its width from the shared token"
        )
        XCTAssertTrue(section.contains(#"formRow("calendar.schedule.start", alignment: .top)"#))
        XCTAssertTrue(section.contains(#"formRow("calendar.schedule.end", alignment: .top)"#))
    }

    /// A new schedule's start cannot be changed and the end is picked as a range, but the two
    /// rows still draw one control through one builder: the same box, the same reserved height,
    /// the same language. Only the state handed to it differs.
    func testScheduleEditorStartAndEndDatesDrawTheSameControl() throws {
        let editor = try Self.scheduleEditorSource()
        let builder = try Self.declaration(named: "private func dateControl", in: editor)

        XCTAssertEqual(
            editor.components(separatedBy: "DPDateField(").count - 1,
            1,
            "Both date rows go through the one builder"
        )
        XCTAssertTrue(builder.contains("DPDateField("))
        XCTAssertTrue(builder.contains("isReadOnly: isReadOnly"), "The locked look is a state of the shared field")
        XCTAssertTrue(editor.contains("isReadOnly: existing == nil"))
        XCTAssertTrue(editor.contains("mode: .range(anchor: startDay)"))
        XCTAssertFalse(
            editor.contains("displayedComponents: .date"),
            "A date is picked through the shared field, not a native date picker"
        )
        XCTAssertFalse(
            editor.contains("ScheduleEditorTimePolicy.dateText"),
            "The fixed start date is the shared date control, not a text stand-in styled to match it"
        )
    }

    /// The time is optional, so its cell draws either a button that adds one or a time picker.
    /// Sized to whichever it holds, the cell grew the moment a time was added and shifted every
    /// field below it, so it reserves the taller control's height in every state. The date field
    /// is handed the same budget as its own row height rather than being wrapped in it: a fixed
    /// frame around the field would cut off the calendar it opens.
    func testScheduleDateRowsReserveOneHeightWhetherOrNotATimeIsSet() throws {
        let editor = try Self.scheduleEditorSource()
        let builder = try Self.declaration(named: "private func dateControl", in: editor)

        XCTAssertEqual(CalendarVisualLogic.scheduleDateRowHeight, 36)
        XCTAssertTrue(
            builder.contains("rowHeight: dateRowHeight"),
            "The date field holds the reserved row height"
        )
        XCTAssertFalse(
            builder.contains(".frame(height:"),
            "Wrapping the date field in a fixed height would clip the calendar it opens"
        )
        XCTAssertTrue(
            editor.contains(".frame(height: dateRowHeight, alignment: .leading)"),
            "The time cell holds the reserved row height in both of its states"
        )
        XCTAssertFalse(
            editor.contains(".frame(minHeight: dateRowHeight"),
            "A floor still lets a picker grow the row past it; the height is fixed"
        )
    }

    func testScheduleEditorHidesTheEndTimeButtonUntilAStartTimeExists() throws {
        let editor = try Self.scheduleEditorSource()

        XCTAssertTrue(editor.contains("} else if canAdd {"))
        XCTAssertTrue(editor.contains("canAdd: startTime != nil"))
        XCTAssertFalse(
            editor.contains(".disabled(!canAdd)"),
            "The end time button is hidden, not shown disabled"
        )
        // Each state the cell does draw holds the reserved height.
        XCTAssertTrue(editor.contains(".frame(height: dateRowHeight, alignment: .leading)"))
    }

    /// The time is the date field's accessory, and the start and end rows choose together where
    /// it goes. Left to each row, the start ("2026. 11. 29. (일)" beside its time) fit on one
    /// line while the end, a few points wider, stacked — two rows of one shape drawn two ways,
    /// their date boxes ending at different edges.
    func testTheDateAndItsTimeShareOneRow() throws {
        let editor = try Self.scheduleEditorSource()
        let builder = try Self.declaration(named: "private func dateControl", in: editor)
        let start = try Self.declaration(named: "private var startDateControl: some View", in: editor)
        let end = try Self.declaration(named: "private var endDateControl: some View", in: editor)

        XCTAssertTrue(
            builder.contains("accessory: accessory"),
            "The time is handed to the date field as the accessory of its own row"
        )
        XCTAssertTrue(
            builder.contains("accessoryLayout: dateAccessoryFit.layout(spacing: DPSpacing.small)"),
            "Both rows are handed the one layout chosen from what they need together"
        )
        let section = try Self.declaration(
            named: "private var scheduleDateSection: some View",
            in: editor
        )
        XCTAssertTrue(section.contains(".onPreferenceChange(DPDateFieldAccessoryFitKey.self)"))
        for (name, row) in [("start", start), ("end", end)] {
            XCTAssertTrue(row.contains("timeControl("), "The \(name) row still owns its time control")
            XCTAssertFalse(
                row.contains("VStack"),
                "The \(name) row no longer stacks its time under its date"
            )
        }
    }

    /// The label column narrows the row's content, and a calendar confined to it is cramped —
    /// 29 points a cell in English. The expanded calendar owes the label nothing, so it bleeds
    /// back across the column and takes the whole row in both languages.
    func testTheExpandedCalendarSpansTheRowRatherThanTheLabelledColumn() throws {
        let editor = try Self.scheduleEditorSource()
        let builder = try Self.declaration(named: "private func dateControl", in: editor)

        XCTAssertTrue(
            builder.contains(
                "calendarLeadingBleed: CalendarVisualLogic.formRowContentInset(labelWidth: labelColumnWidth)"
            ),
            "The calendar bleeds back across exactly the label column the row hangs off"
        )
        XCTAssertEqual(CalendarVisualLogic.formRowContentInset(labelWidth: 28), 36)
        XCTAssertEqual(CalendarVisualLogic.formRowContentInset(labelWidth: 88), 96)
    }

    /// Expanding a calendar grows the form well past the fold, so the calendar's own confirm
    /// lands under the modal's footer where only a scroll the user has no reason to try reaches
    /// it. The panel already scrolls to whatever the body names as its target, so an open
    /// calendar becomes that target — outranking a focused text field, whose keyboard the
    /// calendar has just taken the room from.
    func testExpandingADateCalendarScrollsItsConfirmIntoView() throws {
        let editor = try Self.scheduleEditorSource()
        let target = try Self.declaration(named: "private var scrollTarget: AnyHashable?", in: editor)
        let expanded = try XCTUnwrap(target.range(of: "expandedDateField"))
        let focused = try XCTUnwrap(target.range(of: "focusedField"))

        XCTAssertLessThan(
            expanded.lowerBound,
            focused.lowerBound,
            "An open calendar outranks the focused field the panel would otherwise reveal"
        )
        XCTAssertTrue(editor.contains("scrollTarget: scrollTarget"))
        XCTAssertTrue(editor.contains(".id(ScheduleDateField.start)"))
        XCTAssertTrue(editor.contains(".id(ScheduleDateField.end)"))
    }

    func testExpandingFriendTagsScrollsToTheReservedSelectionSummary() throws {
        let editor = try Self.scheduleEditorSource()
        let target = try Self.declaration(named: "private var scrollTarget: AnyHashable?", in: editor)

        XCTAssertTrue(
            target.contains("isTagSelectorExpanded")
                && target.contains("DPFriendTagSelectorScrollAnchor.selectionSummary"),
            "Once friend tagging expands, the panel must target the reserved selection summary below the rail"
        )
        XCTAssertTrue(
            editor.contains("focusedField = nil")
                && editor.contains("isTagSelectorExpanded = true"),
            "Expansion must release any focused field before requesting the selector summary"
        )
    }

    /// A tap outside the expanded calendar closed the whole editor — and offered to discard the
    /// form on the way out — because the backdrop request reached the editor's own dismissal.
    /// It closes the innermost thing that is open instead: the calendar first, the editor only
    /// once no calendar is left. The close button is untouched: pressing it is an explicit
    /// intent to leave.
    func testATapOutsideAnOpenDateCalendarClosesTheCalendarAndNotTheEditor() throws {
        let editor = try Self.scheduleEditorSource()

        XCTAssertEqual(
            ScheduleEditorDismissalPolicy.outsideRequest(hasOpenDateCalendar: true),
            .closeDateCalendar
        )
        XCTAssertEqual(
            ScheduleEditorDismissalPolicy.outsideRequest(hasOpenDateCalendar: false),
            .requestEditorDismissal
        )
        XCTAssertTrue(editor.contains(".onChange(of: dismissRequest) { _, _ in handleOutsideDismissRequest() }"))
        let handler = try Self.declaration(named: "private func handleOutsideDismissRequest()", in: editor)
        XCTAssertTrue(handler.contains("ScheduleEditorDismissalPolicy.outsideRequest("))
        let actions = try Self.declaration(named: "private var editorActions: some View", in: editor)
        XCTAssertTrue(
            actions.contains("requestDismissal(.returnToList)"),
            "The footer cancel still leaves the editor, back to the schedule list"
        )
    }

    /// "종료 날짜 선정할 때, 시작 날짜보다 이전은 절대 눌리면 안되지." The end date control is
    /// bounded at the start's own day, so an earlier date cannot be tapped at all. The bound is
    /// the start of that day: the start's own date stays reachable whatever time it carries.
    func testEndDateIsBoundedAtTheStartsOwnDay() {
        let calendar = CalendarDateSupport.calendar

        XCTAssertEqual(
            ScheduleEditorTimePolicy.endDateLowerBound(
                start: Self.moment(2026, 8, 19, 22, 30),
                calendar: calendar
            ),
            Self.moment(2026, 8, 19, 0, 0)
        )
    }

    /// No bound on the end control can stop the start from moving past it, which edit mode
    /// allows — so the end follows the start instead of being left in a range only the save
    /// button would reject.
    func testEndFollowsTheStartWhenTheStartMovesPastIt() {
        let calendar = CalendarDateSupport.calendar

        // The start jumps beyond an end that carries no time: the end date rises with it.
        var aligned = ScheduleEditorTimePolicy.endFollowingStart(
            start: Self.moment(2026, 8, 21, 10, 0),
            endDate: Self.moment(2026, 8, 19, 0, 0),
            endTime: nil,
            calendar: calendar
        )
        XCTAssertEqual(aligned.date, Self.moment(2026, 8, 21, 0, 0))
        XCTAssertNil(aligned.time)

        // An end already after the start is left exactly as the user set it.
        aligned = ScheduleEditorTimePolicy.endFollowingStart(
            start: Self.moment(2026, 8, 19, 10, 0),
            endDate: Self.moment(2026, 8, 21, 0, 0),
            endTime: nil,
            calendar: calendar
        )
        XCTAssertEqual(aligned.date, Self.moment(2026, 8, 21, 0, 0))
        XCTAssertNil(aligned.time)

        // A same-day end time the start has overtaken is re-proposed by the rule that first
        // offered one, so it stays a visible time after the start.
        aligned = ScheduleEditorTimePolicy.endFollowingStart(
            start: Self.moment(2026, 8, 19, 14, 0),
            endDate: Self.moment(2026, 8, 19, 0, 0),
            endTime: Self.moment(2026, 8, 19, 9, 0),
            calendar: calendar
        )
        XCTAssertEqual(aligned.date, Self.moment(2026, 8, 19, 15, 0))
        XCTAssertEqual(aligned.time, Self.moment(2026, 8, 19, 15, 0))

        // An end time still after the start survives untouched.
        aligned = ScheduleEditorTimePolicy.endFollowingStart(
            start: Self.moment(2026, 8, 19, 14, 0),
            endDate: Self.moment(2026, 8, 19, 0, 0),
            endTime: Self.moment(2026, 8, 19, 18, 0),
            calendar: calendar
        )
        XCTAssertEqual(aligned.time, Self.moment(2026, 8, 19, 18, 0))

        // The end's clock is re-anchored onto the day the end is shown on, which is what lets
        // the bound on the end time control weigh it against the right day.
        aligned = ScheduleEditorTimePolicy.endFollowingStart(
            start: Self.moment(2026, 8, 19, 9, 0),
            endDate: Self.moment(2026, 8, 20, 0, 0),
            endTime: Self.moment(2026, 8, 19, 18, 0),
            calendar: calendar
        )
        XCTAssertEqual(aligned.time, Self.moment(2026, 8, 20, 18, 0))
    }

    /// Whatever the start is moved to, the end that follows it has to be a range the editor
    /// can actually save — never an end before its own start.
    func testEndFollowingTheStartIsNeverBeforeIt() {
        let calendar = CalendarDateSupport.calendar
        let endDate = Self.moment(2026, 8, 19, 0, 0)

        for hour in 0..<24 {
            for endHour in [0, 9, 23] {
                let start = Self.moment(2026, 8, 19, hour, 30)
                let endTime = endHour == 0 ? nil : Self.moment(2026, 8, 19, endHour, 0)
                let aligned = ScheduleEditorTimePolicy.endFollowingStart(
                    start: start,
                    endDate: endDate,
                    endTime: endTime,
                    calendar: calendar
                )
                let end = ScheduleEditorTimePolicy.effectiveEnd(
                    start: start,
                    endDate: aligned.date,
                    endTime: aligned.time,
                    calendar: calendar
                )
                XCTAssertGreaterThanOrEqual(
                    end,
                    start,
                    "start \(hour):30 with end hour \(endHour) left an end before its start"
                )
            }
        }
    }

    /// The end date is barred from going before the start by the control itself, not by a check
    /// that only fires once the user has already picked an impossible date: a day before the
    /// start cannot be tapped at all.
    func testEndDateControlIsBoundedRatherThanValidatedAfterwards() throws {
        let start = DateOnly(rawValue: "2026-08-19")
        let mode = DPDateFieldMode.range(anchor: start)

        XCTAssertEqual(
            DPDateFieldPolicy.lowerBound(mode: mode, minimum: start),
            start,
            "The end calendar's floor is the start's own day"
        )
        for earlier in ["2026-08-18", "2026-07-31", "2025-12-31"] {
            XCTAssertEqual(
                DPDateFieldPolicy.tap(DateOnly(rawValue: earlier), mode: mode, minimum: start, maximum: nil),
                .ignored,
                "\(earlier) sits before the start and must not be selectable"
            )
        }
        XCTAssertFalse(
            DPDateFieldPolicy.canGoToPreviousMonth(
                from: DatePickerMonth(year: 2026, month: 8),
                mode: mode,
                minimum: start
            ),
            "Paging back to a month of dead days is closed too"
        )
        XCTAssertEqual(
            DPDateFieldPolicy.tap(start, mode: mode, minimum: start, maximum: nil),
            .staged(start),
            "A same-day end is still a legal end"
        )

        let editor = try Self.scheduleEditorSource()
        XCTAssertTrue(
            editor.contains("mode: .range(anchor: startDay)"),
            "The end date is bounded at the start's own day"
        )
        XCTAssertTrue(editor.contains("minimum: startDay"))
        XCTAssertTrue(
            editor.contains("in: (lowerBound ?? .distantPast)..."),
            "The end time keeps the same bounded initialiser"
        )
        XCTAssertTrue(
            editor.contains("notEarlierThan: start,"),
            "The end time is bounded at the start instant"
        )
        XCTAssertTrue(
            editor.contains(".onChange(of: startDate) { _, _ in alignEndWithStart() }"),
            "Edit mode lets the start move, so the end follows it"
        )
        XCTAssertTrue(editor.contains(".onChange(of: startTime) { _, _ in alignEndWithStart() }"))
        XCTAssertTrue(editor.contains(".onChange(of: endDate) { _, _ in alignEndWithStart() }"))
    }

    /// A tap in the end calendar paints the span it would produce; it does not write it. Only
    /// the confirm button commits, which is what keeps the editor clean — and its discard alert
    /// disarmed — while the user is still deciding.
    func testTappingAnEndDayStagesItRatherThanCommittingIt() {
        let start = DateOnly(rawValue: "2026-08-19")
        let mode = DPDateFieldMode.range(anchor: start)

        for day in ["2026-08-19", "2026-08-20", "2026-09-04"] {
            XCTAssertEqual(
                DPDateFieldPolicy.tap(DateOnly(rawValue: day), mode: mode, minimum: start, maximum: nil),
                .staged(DateOnly(rawValue: day)),
                "\(day) must be staged, never written straight through"
            )
        }
        // The span is painted from the anchor, so the user sees the schedule's length forming.
        XCTAssertEqual(
            DPDateFieldPolicy.rangeState(
                DateOnly(rawValue: "2026-08-20"),
                mode: mode,
                stagedDay: DateOnly(rawValue: "2026-08-21")
            ),
            .middle
        )

        // The start row is deliberately not a range: it commits on the tap, exactly as the web's
        // single-select start input does.
        XCTAssertEqual(
            DPDateFieldPolicy.tap(DateOnly(rawValue: "2026-08-20"), mode: .single, minimum: nil, maximum: nil),
            .committed(DateOnly(rawValue: "2026-08-20"))
        )
    }

    /// A staged day is unwritten, so the editor cannot see it. Dirtiness keys off the committed
    /// dates alone, which is what leaves the discard alert disarmed until confirm.
    func testAStagedEndDayLeavesTheEditorClean() {
        let start = Self.moment(2026, 8, 19, 9, 30)
        let end = Self.moment(2026, 8, 19, 10, 30)
        let confirmed = Self.moment(2026, 8, 21, 10, 30)

        func isDirty(end current: Date) -> Bool {
            ScheduleEditorDismissalPolicy.isDirty(
                initialContent: "Shift", content: "Shift",
                initialDescription: "Notes", description: "Notes",
                initialVisibility: .family, visibility: .family,
                initialStart: start, start: start,
                initialEnd: end, end: current,
                initialTagIDs: [], tagIDs: [],
                initialAttachmentIDs: [], attachmentIDs: [],
                hasAttachmentSession: false
            )
        }

        XCTAssertFalse(isDirty(end: end), "Staging cannot reach the editor, so nothing is dirty yet")
        XCTAssertTrue(isDirty(end: confirmed), "Confirming writes the day through and arms the alert")
    }

    /// The editor stores instants; the date field speaks calendar days. The bridge has to move
    /// the day without shifting it across a time-zone boundary and without dropping the clock
    /// the editor still needs.
    func testMovingAScheduleDateKeepsItsClockAndItsDay() {
        let calendar = CalendarDateSupport.calendar

        for hour in [0, 9, 12, 23] {
            let original = Self.moment(2026, 8, 19, hour, 30)
            XCTAssertEqual(
                ScheduleEditorTimePolicy.day(of: original),
                DateOnly(rawValue: "2026-08-19"),
                "\(hour):30 must read as the day it is shown on"
            )

            for target in ["2026-08-19", "2026-08-20", "2026-09-01", "2027-03-01"] {
                let moved = ScheduleEditorTimePolicy.date(
                    original,
                    movedTo: DateOnly(rawValue: target),
                    calendar: calendar
                )
                XCTAssertEqual(
                    ScheduleEditorTimePolicy.day(of: moved),
                    DateOnly(rawValue: target),
                    "moving \(hour):30 to \(target) landed on another day"
                )
                XCTAssertEqual(
                    calendar.dateComponents([.hour, .minute], from: moved),
                    calendar.dateComponents([.hour, .minute], from: original),
                    "moving \(hour):30 to \(target) lost the clock the editor still needs"
                )
            }
        }

        // A value that names no real day leaves the stored instant alone rather than collapsing
        // it to some fallback.
        let untouched = Self.moment(2026, 8, 19, 9, 30)
        for broken in ["", "2026-02-30", "not-a-day"] {
            XCTAssertEqual(
                ScheduleEditorTimePolicy.date(untouched, movedTo: DateOnly(rawValue: broken), calendar: calendar),
                untouched,
                "\(broken) is not a day and must not move the schedule"
            )
        }
    }

    /// The date field defaults to `AppLocalization.locale` while the editor formats through
    /// `CalendarLocalization.selectedLocale`. They are the same locale; the editor passes it
    /// explicitly so a future divergence shows up here rather than as a half-translated row.
    func testTheDateFieldFollowsTheEditorsOwnLocale() throws {
        XCTAssertEqual(CalendarLocalization.selectedLocale, AppLocalization.locale)

        let editor = try Self.scheduleEditorSource()
        let builder = try Self.declaration(named: "private func dateControl", in: editor)
        XCTAssertTrue(builder.contains("locale: CalendarLocalization.selectedLocale"))
    }

    /// The start and end controls were asked to look identical, so the locked start may differ
    /// only in *state*: it is the same field with `isReadOnly` set, and the lock, the drained
    /// colour and the one static VoiceOver reading all come from that state rather than from
    /// decoration the editor bolts on beside the control.
    func testLockedStartDiffersFromTheEndOnlyInState() throws {
        let editor = try Self.scheduleEditorSource()

        XCTAssertTrue(
            editor.contains("isReadOnly: existing == nil"),
            "A new schedule's start is locked; an existing schedule's start is editable"
        )
        XCTAssertFalse(
            editor.contains(#"Image(systemName: "lock.fill")"#),
            "The lock is the field's own read-only state, not a badge bolted on beside it"
        )
        XCTAssertFalse(
            editor.contains(".grayscale(1)"),
            "Draining the control's colour was decoration standing in for a state it now has"
        )
        XCTAssertFalse(
            editor.contains(".allowsHitTesting(false)"),
            "Read-only is a state of the field, not a touch barrier laid over an editable one"
        )
        XCTAssertFalse(
            editor.contains(".datePickerStyle(.wheel)"),
            "The locked start is the same field the end row draws"
        )

        // VoiceOver meets the locked row as one static reading: the date it shows plus why it
        // will not move, in the language the row is drawn in.
        let day = DateOnly(rawValue: "2026-08-19")
        for identifier in ["ko_KR", "en_US"] {
            let locale = Locale(identifier: identifier)
            let spoken = DPDateFieldLocalization.lockedAccessibilityValue(day, locale: locale)
            let reason = CalendarLocalization.text("calendar.schedule.start.locked", locale: locale)

            XCTAssertFalse(reason.isEmpty, "\(identifier) has no reason string for the locked start")
            XCTAssertTrue(spoken.hasSuffix(", \(reason)"), "\(identifier) spoke \(spoken)")
            XCTAssertTrue(spoken.contains("2026"), "\(identifier) spoke \(spoken)")
            XCTAssertTrue(spoken.contains("19"), "\(identifier) spoke \(spoken)")
        }
    }

    /// The schedule editor alone. `CalendarView.swift` also holds the D-day editor, which
    /// legitimately draws its own lock badge and its own date picker, so a check meant for the
    /// schedule editor has to be asked of the schedule editor.
    private static func scheduleEditorSource() throws -> String {
        try declaration(
            named: "private struct ScheduleEditorView<Header: View>: View",
            in: calendarViewSource()
        )
    }

    /// Reads one declaration out of the view's source so a check meant for the shared date
    /// builder cannot be satisfied by an unrelated line elsewhere in the file.
    private static func declaration(named signature: String, in source: String) throws -> String {
        let start = try XCTUnwrap(
            source.range(of: signature),
            "\(signature) is no longer declared in CalendarView.swift"
        ).lowerBound
        var depth = 0
        var opened = false
        var index = start
        while index < source.endIndex {
            let character = source[index]
            if character == "{" {
                depth += 1
                opened = true
            } else if character == "}" {
                depth -= 1
                if opened, depth == 0 { return String(source[start...index]) }
            }
            index = source.index(after: index)
        }
        return String(source[start...])
    }

    private static func calendarViewSource() throws -> String {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Calendar/CalendarView.swift")
        return try String(contentsOf: sourceURL, encoding: .utf8)
    }

    private static func thisMonthCalloutSource() throws -> String {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Components/DPThisMonthCallout.swift")
        return try String(contentsOf: sourceURL, encoding: .utf8)
    }

    /// The end chip only appears for an end that differs from the start and is not midnight,
    /// so adding an end right after a start has to produce one at every hour of the day.
    func testScheduleEditorAddingAnEndAfterAStartAlwaysYieldsAnEndTime() {
        let calendar = CalendarDateSupport.calendar
        let day = Self.moment(2026, 8, 19, 0, 0)

        for hour in 0..<24 {
            let now = Self.moment(2026, 8, 19, hour, 15)
            let startTime = ScheduleEditorTimePolicy.defaultStartTime(on: day, now: now, calendar: calendar)
            let start = ScheduleEditorTimePolicy.combine(date: day, time: startTime, calendar: calendar)
            let end = ScheduleEditorTimePolicy.defaultEnd(start: start, endDate: day, calendar: calendar)

            XCTAssertNotNil(
                ScheduleEditorTimePolicy.endTime(of: end, start: start, calendar: calendar),
                "no end time offered for a start added at \(hour):15"
            )
        }
    }

    private static func moment(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        CalendarDateSupport.calendar.date(
            from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        )!
    }

    func testDDayEditorDismissalDetectsChanges() {
        let initialDate = Date(timeIntervalSince1970: 100)
        XCTAssertFalse(DDayEditorDismissalPolicy.isDirty(
            initialTitle: "Anniversary", title: "Anniversary",
            initialDate: initialDate, date: initialDate,
            initialIsPrivate: false, isPrivate: false
        ))
        XCTAssertTrue(DDayEditorDismissalPolicy.isDirty(
            initialTitle: "Anniversary", title: "Changed",
            initialDate: initialDate, date: initialDate,
            initialIsPrivate: false, isPrivate: false
        ))
    }

    func testFailedScheduleDeleteReturnsFalseAndCallsAPIOnce() async {
        let repository = CalendarRepositoryMock(failDestructiveMutations: true)
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12))
        await model.load()

        let succeeded = await model.deleteSchedule(model.days[11].schedules[0])

        XCTAssertFalse(succeeded)
        XCTAssertNotNil(model.errorMessage)
        let deleteCount = await repository.deleteScheduleCount
        XCTAssertEqual(deleteCount, 1)
    }

    func testFailedScheduleUntagReturnsFalseAndCallsAPIOnce() async {
        let repository = CalendarRepositoryMock(
            failDestructiveMutations: true,
            returnsTaggedSchedule: true
        )
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12))
        await model.load()

        let succeeded = await model.untagSelf(model.days[11].schedules[0])

        XCTAssertFalse(succeeded)
        XCTAssertNotNil(model.errorMessage)
        let untagCount = await repository.untagCount
        XCTAssertEqual(untagCount, 1)
    }

    func testFailedDDayDeleteReturnsFalseAndCallsAPIOnce() async {
        let repository = CalendarRepositoryMock(failDestructiveMutations: true)
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12))
        await model.load()
        let dDay = DDayDTO(
            id: 3,
            title: "Important day",
            date: DateOnly(rawValue: "2026-08-12"),
            isPrivate: false,
            calc: 0,
            daysLeft: 0
        )

        let succeeded = await model.deleteDDay(dDay)

        XCTAssertFalse(succeeded)
        XCTAssertNotNil(model.errorMessage)
        let deleteCount = await repository.deleteDDayCount
        XCTAssertEqual(deleteCount, 1)
    }

    func testDDaySaveBlocksBannedTitleBeforeCallingTheRepository() async {
        let suiteName = "calendar-content-filter-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(["시발"], forKey: "dp-banned-words")
        let repository = CalendarRepositoryMock()
        let haptics = DPHapticCenter()
        let model = CalendarViewModel(
            repository: repository,
            now: date(2026, 8, 12),
            contentFilter: ContentFilterStore(defaults: defaults),
            hapticCenter: haptics
        )
        defer { defaults.removePersistentDomain(forName: suiteName) }

        await model.load()

        let saved = await model.saveDDay(
            existing: nil,
            title: "시.발",
            date: date(2026, 8, 12),
            isPrivate: false
        )

        XCTAssertFalse(saved)
        XCTAssertEqual(
            model.errorMessage,
            CalendarLocalization.text("calendar.error.contentFilter")
        )
        XCTAssertEqual(haptics.event?.kind, .error)
        let saveCount = await repository.saveDDayCount
        XCTAssertEqual(saveCount, 0)
    }

    func testPrivateDDaySaveAllowsALocallyBannedTitle() async {
        let suiteName = "calendar-private-content-filter-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(["시발"], forKey: "dp-banned-words")
        let repository = CalendarRepositoryMock()
        let haptics = DPHapticCenter()
        let model = CalendarViewModel(
            repository: repository,
            now: date(2026, 8, 12),
            contentFilter: ContentFilterStore(defaults: defaults),
            hapticCenter: haptics
        )
        defer { defaults.removePersistentDomain(forName: suiteName) }

        await model.load()

        let saved = await model.saveDDay(
            existing: nil,
            title: "시.발",
            date: date(2026, 8, 12),
            isPrivate: true
        )

        XCTAssertTrue(saved)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(haptics.event?.kind, .success)
        let saveCount = await repository.saveDDayCount
        XCTAssertEqual(saveCount, 1)
    }

    func testDDaySaveMapsServerContentFilterErrorToTheLocalizedMessage() async {
        let repository = CalendarRepositoryMock(
            saveDDayError: .server(status: 400, code: "contentFilter.blocked")
        )
        let haptics = DPHapticCenter()
        let model = CalendarViewModel(
            repository: repository,
            now: date(2026, 8, 12),
            hapticCenter: haptics
        )

        await model.load()

        let saved = await model.saveDDay(
            existing: nil,
            title: "A safe title",
            date: date(2026, 8, 12),
            isPrivate: false
        )

        XCTAssertFalse(saved)
        XCTAssertEqual(
            model.errorMessage,
            CalendarLocalization.text("calendar.error.contentFilter")
        )
        XCTAssertEqual(haptics.event?.kind, .error)
        let saveCount = await repository.saveDDayCount
        XCTAssertEqual(saveCount, 1)
    }

    func testDDaySaveMapsDetailedServerContentFilterErrorToTheLocalizedMessage() async {
        let repository = CalendarRepositoryMock(
            saveDDayError: .serverWithDetails(
                status: 400,
                code: "contentFilter.blocked",
                details: APIErrorDetails(remainingAttempts: nil)
            )
        )
        let haptics = DPHapticCenter()
        let model = CalendarViewModel(
            repository: repository,
            now: date(2026, 8, 12),
            hapticCenter: haptics
        )

        await model.load()

        let saved = await model.saveDDay(
            existing: nil,
            title: "A safe title",
            date: date(2026, 8, 12),
            isPrivate: false
        )

        XCTAssertFalse(saved)
        XCTAssertEqual(
            model.errorMessage,
            CalendarLocalization.text("calendar.error.contentFilter")
        )
        XCTAssertEqual(haptics.event?.kind, .error)
    }

    func testLoadBuildsTheServerFortyTwoCellCalendar() async {
        let repository = CalendarRepositoryMock()
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12))

        await model.load()

        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.days.count, 42)
        XCTAssertEqual(model.days.first?.cell.date.rawValue, "2026-08-01")
        XCTAssertEqual(model.days[11].schedules.first?.content, "Night duty")
    }

    func testReturningToCalendarRefreshesDutyAndTeamColorsWithoutChangingViewedMonth() async {
        let oldDutyType = DutyTypeDTO(
            id: 7,
            teamId: 7,
            name: "Night",
            position: 0,
            color: "#111111",
            hidden: false
        )
        let newDutyType = DutyTypeDTO(
            id: 7,
            teamId: 7,
            name: "Night",
            position: 0,
            color: "#22AA44",
            hidden: false
        )
        let repository = CalendarRepositoryMock(
            teamID: 7,
            duties: [calendarDuty(color: "#111111")],
            dutyTypes: [oldDutyType]
        )
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12))
        await model.load()

        await repository.updateCalendarValues(
            duties: [calendarDuty(color: "#22AA44")],
            dutyTypes: [newDutyType]
        )
        await model.refreshAfterCalendarTabReturn()

        XCTAssertEqual(model.year, 2026)
        XCTAssertEqual(model.month, 8)
        XCTAssertEqual(model.days.first(where: { $0.cell.day == 12 })?.duty?.dutyColor, "#22AA44")
        XCTAssertEqual(model.visibleDutyTypes.first?.color, "#22AA44")
        let requestCounts = await repository.refreshRequestCounts()
        XCTAssertEqual(requestCounts.team, 2)
        XCTAssertEqual(requestCounts.duties, 2)
    }

    func testReturningToCalendarDoesNotBlockTheFirstMonthSwipe() async {
        let teamGate = CalendarTabRefreshGate()
        let repository = CalendarRepositoryMock(teamID: 7, teamRefreshGate: teamGate)
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12))
        await model.load()

        let refresh = Task { await model.refreshAfterCalendarTabReturn() }
        await teamGate.waitForRequest()
        XCTAssertEqual(model.days.count, 42)
        XCTAssertFalse(model.isLoading, "Refreshing a displayed calendar must keep month navigation available")
        let changed = await model.changeMonth(by: 1)
        let countsBeforeRelease = await repository.refreshRequestCounts()
        await teamGate.release()
        await refresh.value

        XCTAssertTrue(changed)
        XCTAssertEqual(model.month, 9)
        let countsAfterRelease = await repository.refreshRequestCounts()
        XCTAssertEqual(countsAfterRelease.duties, countsBeforeRelease.duties,
                       "A superseded team refresh must not start another month load")
    }

    func testDelayedTeamRefreshDoesNotUnlockAnInFlightMonthChange() async {
        let teamGate = CalendarTabRefreshGate()
        let monthGate = CalendarMonthRaceGate()
        let repository = CalendarRepositoryMock(teamID: 7, monthGate: monthGate, teamRefreshGate: teamGate)
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12))
        let initialLoad = Task { await model.load() }
        await monthGate.waitForRequest(OfflineMonthKey(year: 2026, month: 8))
        await monthGate.release(OfflineMonthKey(year: 2026, month: 8))
        await initialLoad.value

        let refreshFinished = expectation(description: "Superseded team refresh finishes before the new month loads")
        let refresh = Task {
            await model.refreshAfterCalendarTabReturn()
            refreshFinished.fulfill()
        }
        await teamGate.waitForRequest()
        guard !model.isLoading else {
            XCTFail("A displayed calendar refresh blocks the first month change")
            await teamGate.release()
            await monthGate.release(OfflineMonthKey(year: 2026, month: 8))
            // The old implementation starts its month request after releasing the team.
            await monthGate.waitForRequestCount(2, key: OfflineMonthKey(year: 2026, month: 8))
            await monthGate.release(OfflineMonthKey(year: 2026, month: 8))
            await refresh.value
            return
        }
        let monthChange = Task { await model.changeMonth(by: 1) }
        await monthGate.waitForRequest(OfflineMonthKey(year: 2026, month: 9))
        await teamGate.release()
        await fulfillment(of: [refreshFinished], timeout: 1)
        XCTAssertTrue(model.isLoading, "Only the foreground month load may release its loading lock")
        let duplicateChange = await model.changeMonth(by: 1)
        XCTAssertFalse(duplicateChange)
        await monthGate.release(OfflineMonthKey(year: 2026, month: 9))
        await refresh.value
        let changed = await monthChange.value
        XCTAssertTrue(changed)
        XCTAssertEqual(model.month, 9)
    }

    func testDelayedCalendarRefreshCannotOverwriteOrUnlockTheNewMonth() async {
        let monthGate = CalendarMonthRaceGate()
        let repository = CalendarRepositoryMock(monthGate: monthGate)
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12))
        let august = OfflineMonthKey(year: 2026, month: 8)
        let september = OfflineMonthKey(year: 2026, month: 9)
        let initialLoad = Task { await model.load() }
        await monthGate.waitForRequest(august)
        await monthGate.release(august)
        await initialLoad.value

        let refresh = Task { await model.refreshAfterCalendarTabReturn() }
        await monthGate.waitForRequestCount(2, key: august)
        guard !model.isLoading else {
            XCTFail("A displayed calendar refresh blocks the first month change")
            await monthGate.release(august)
            await refresh.value
            return
        }
        let monthChange = Task { await model.changeMonth(by: 1) }
        await monthGate.waitForRequest(september)
        await monthGate.release(august)
        await refresh.value
        XCTAssertTrue(model.isLoading)
        XCTAssertEqual(model.month, 9)
        XCTAssertNil(model.errorMessage)

        await monthGate.release(september)
        let changed = await monthChange.value
        XCTAssertTrue(changed)
        XCTAssertFalse(model.isLoading)
        XCTAssertEqual(model.days.first(where: { $0.cell.isCurrentMonth })?.cell.month, 9)
    }

    func testCancelledCalendarLoadDoesNotShowAnError() async {
        let repository = CalendarRepositoryMock(cancelMemberLoad: true)
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12))

        await model.load()

        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.isLoading)
    }

    func testMonthNavigationCrossesTheYearBoundary() async {
        let repository = CalendarRepositoryMock()
        let model = CalendarViewModel(repository: repository, now: date(2026, 12, 1))
        await model.load()

        await model.changeMonth(by: 1)
        XCTAssertEqual(model.year, 2027)
        XCTAssertEqual(model.month, 1)

        await model.changeMonth(by: -1)
        XCTAssertEqual(model.year, 2026)
        XCTAssertEqual(model.month, 12)
    }

    func testCalendarMonthNavigationAndPickerUseRoutineFeedback() async {
        let repository = CalendarRepositoryMock()
        let haptics = DPHapticCenter()
        let model = CalendarViewModel(
            repository: repository,
            now: date(2026, 8, 12),
            hapticCenter: haptics
        )
        await model.load()
        XCTAssertNil(haptics.event)

        await model.changeMonth(by: 1)
        guard let navigationEvent = haptics.event else {
            XCTFail("Changing the month should emit a routine event")
            return
        }
        XCTAssertEqual(navigationEvent.kind, .routine)
        let navigationEventID = navigationEvent.id

        await model.changeMonth(by: 0)
        XCTAssertEqual(haptics.event?.id, navigationEventID, "A no-op month change stays silent")

        await model.selectYearMonth(year: 2028, month: 2)
        XCTAssertEqual(haptics.event?.kind, .routine)
    }

    func testSelectingDayOnMyCalendarOpensTheDayWithoutCreatingAHighlight() async throws {
        let haptics = DPHapticCenter()
        let model = CalendarViewModel(
            repository: CalendarRepositoryMock(),
            now: date(2026, 8, 12),
            hapticCenter: haptics
        )
        await model.load()
        let day = try XCTUnwrap(model.days.first { $0.cell.date.rawValue == "2026-08-12" })

        model.selectDay(day)

        XCTAssertEqual(model.selectedDay?.cell.date, day.cell.date)
        XCTAssertNil(model.highlightedDate)
        XCTAssertEqual(haptics.event?.kind, .selection)
    }

    func testSelectingDayOnManagedCalendarPreservesTheDeepLinkFlash() async throws {
        let haptics = DPHapticCenter()
        let flashedDate = DateOnly(rawValue: "2026-08-12")
        let model = CalendarViewModel(
            repository: CalendarRepositoryMock(canManage: true),
            now: date(2026, 8, 12),
            memberID: 9,
            date: flashedDate,
            hapticCenter: haptics
        )
        model.setDateSpotlightRevealable(true)
        await model.load()
        let day = try XCTUnwrap(model.days.first { $0.cell.date.rawValue == "2026-08-13" })

        model.selectDay(day)

        XCTAssertTrue(model.canManage)
        XCTAssertEqual(model.selectedDay?.cell.date, day.cell.date)
        XCTAssertEqual(model.dateFlash?.date, flashedDate)
        XCTAssertNil(model.highlightedDate)
        XCTAssertEqual(haptics.event?.kind, .selection)
    }

    func testScheduleMutationEmitsSuccessOnlyAfterTheSaveCompletes() async {
        let repository = CalendarRepositoryMock()
        let haptics = DPHapticCenter()
        let model = CalendarViewModel(
            repository: repository,
            now: date(2026, 8, 12),
            hapticCenter: haptics
        )
        await model.load()

        let saved = await model.saveSchedule(
            existing: nil,
            content: "Dinner",
            description: "",
            visibility: .friends,
            start: date(2026, 8, 12),
            end: date(2026, 8, 12, hour: 1),
            tagFriendIDs: [],
            attachmentSessionID: nil,
            orderedAttachmentIDs: [],
            aiTimeParsingRequested: false
        )

        XCTAssertTrue(saved)
        XCTAssertEqual(haptics.event?.kind, .success)
    }

    func testScheduleSaveRejectsDescriptionOverTheLimitWithWarningBeforeTheRequest() async {
        let repository = CalendarRepositoryMock()
        let haptics = DPHapticCenter()
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12), hapticCenter: haptics)
        await model.load()

        let saved = await model.saveSchedule(
            existing: nil, content: "Dinner",
            description: String(repeating: "a", count: ScheduleDescriptionPolicy.maximumLength + 1),
            visibility: .friends,
            start: date(2026, 8, 12), end: date(2026, 8, 12, hour: 1),
            tagFriendIDs: [], attachmentSessionID: nil, orderedAttachmentIDs: [],
            aiTimeParsingRequested: false
        )

        XCTAssertFalse(saved)
        XCTAssertEqual(haptics.event?.kind, .warning)
        XCTAssertEqual(haptics.event?.id, 1)
        XCTAssertEqual(model.errorMessage, ScheduleDescriptionPolicy.lengthErrorMessage())
        let request = await repository.savedSchedule
        XCTAssertNil(request)
    }

    func testDuplicateScheduleCreateUsesWarningFeedbackAndRefreshes() async {
        let repository = CalendarRepositoryMock(scheduleCreated: false)
        let haptics = DPHapticCenter()
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12), hapticCenter: haptics)
        await model.load()
        let saved = await model.saveSchedule(
            existing: nil, content: "Dinner", description: "", visibility: .friends,
            start: date(2026, 8, 12), end: date(2026, 8, 12, hour: 1),
            tagFriendIDs: [], attachmentSessionID: nil, orderedAttachmentIDs: [],
            aiTimeParsingRequested: false
        )
        XCTAssertTrue(saved, "A reconciled response keeps the normal editor close flow")
        XCTAssertEqual(haptics.event?.kind, .warning)
        XCTAssertEqual(haptics.event?.id, 1, "A duplicate emits exactly one outcome event")
        XCTAssertEqual(model.scheduleSaveNotice, CalendarLocalization.text("calendar.schedule.duplicate"))
        XCTAssertNil(model.errorMessage)
        let requestedMember = await repository.requestedScheduleMemberID
        XCTAssertEqual(requestedMember, 1)
    }

    func testScheduleUpdateWithCreatedFalseStillUsesSuccessFeedback() async throws {
        let repository = CalendarRepositoryMock(scheduleCreated: false)
        let haptics = DPHapticCenter()
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12), hapticCenter: haptics)
        await model.load()
        let existing = try XCTUnwrap(model.days.flatMap(\.schedules).first)
        let saved = await model.saveSchedule(
            existing: existing, content: "Updated dinner", description: "", visibility: .friends,
            start: date(2026, 8, 12), end: date(2026, 8, 12, hour: 1),
            tagFriendIDs: [], attachmentSessionID: nil, orderedAttachmentIDs: [],
            aiTimeParsingRequested: false
        )
        XCTAssertTrue(saved)
        XCTAssertEqual(haptics.event?.kind, .success)
        XCTAssertEqual(haptics.event?.id, 1)
        XCTAssertNil(model.scheduleSaveNotice)
    }

    func testNewScheduleUsesThePlainRepositoryCreate() async {
        let repository = CalendarRepositoryMock()
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12))
        await model.load()

        let saved = await model.saveSchedule(
            existing: nil,
            content: "Dinner",
            description: "",
            visibility: .friends,
            start: date(2026, 8, 12),
            end: date(2026, 8, 12, hour: 1),
            tagFriendIDs: [],
            attachmentSessionID: nil,
            orderedAttachmentIDs: [],
            aiTimeParsingRequested: false
        )

        XCTAssertTrue(saved)
        let savedSchedule = await repository.savedSchedule
        XCTAssertNotNil(savedSchedule)
    }

    func testScheduleValidationUsesWarningFeedbackWithoutCallingTheRepository() async {
        let repository = CalendarRepositoryMock()
        let haptics = DPHapticCenter()
        let model = CalendarViewModel(
            repository: repository,
            now: date(2026, 8, 12),
            hapticCenter: haptics
        )
        await model.load()

        let saved = await model.saveSchedule(
            existing: nil,
            content: "   ",
            description: "",
            visibility: .friends,
            start: date(2026, 8, 12),
            end: date(2026, 8, 12),
            tagFriendIDs: [],
            attachmentSessionID: nil,
            orderedAttachmentIDs: [],
            aiTimeParsingRequested: false
        )

        XCTAssertFalse(saved)
        XCTAssertEqual(haptics.event?.kind, .warning)
        let request = await repository.savedSchedule
        XCTAssertNil(request)
    }

    func testFailedScheduleDeleteUsesErrorFeedback() async {
        let repository = CalendarRepositoryMock(failDestructiveMutations: true)
        let haptics = DPHapticCenter()
        let model = CalendarViewModel(
            repository: repository,
            now: date(2026, 8, 12),
            hapticCenter: haptics
        )
        await model.load()

        let succeeded = await model.deleteSchedule(model.days[11].schedules[0])

        XCTAssertFalse(succeeded)
        XCTAssertEqual(haptics.event?.kind, .error)
    }

    func testScheduleSavePreservesEveryOrderedAttachmentIdentifier() async {
        let repository = CalendarRepositoryMock()
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12))
        await model.load()
        let first = UUID(uuidString: "03fd1901-043b-4e65-bf3a-655f6be0a45a")!
        let second = UUID(uuidString: "13fd1901-043b-4e65-bf3a-655f6be0a45a")!
        let session = UUID()

        let saved = await model.saveSchedule(
            existing: nil,
            content: "Dinner",
            description: "",
            visibility: .friends,
            start: date(2026, 8, 12),
            end: date(2026, 8, 12, hour: 1),
            tagFriendIDs: [],
            attachmentSessionID: session,
            orderedAttachmentIDs: [first, second],
            aiTimeParsingRequested: false
        )

        let request = await repository.savedSchedule
        XCTAssertTrue(saved)
        XCTAssertEqual(request?.attachmentSessionId, session)
        XCTAssertEqual(request?.orderedAttachmentIds, [first, second])
        XCTAssertEqual(request?.startDateTime.rawValue, "2026-08-12T00:00:00")
        XCTAssertEqual(request?.aiTimeParsingRequested, false)
        let encoded = try? JSONEncoder().encode(request)
        let json = encoded.flatMap {
            try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
        }
        XCTAssertEqual(json?["aiTimeParsingRequested"] as? Bool, false)
    }

    func testDeepLinkInitializesTargetMemberAndFlashesTheDateAfterLoading() async {
        let repository = CalendarRepositoryMock()
        let model = CalendarViewModel(
            repository: repository,
            now: date(2026, 1, 1),
            memberID: 9,
            date: DateOnly(rawValue: "2027-03-15")
        )

        XCTAssertEqual(model.selectedMemberID, 9)
        XCTAssertEqual(model.year, 2027)
        XCTAssertEqual(model.month, 3)
        XCTAssertNil(model.highlightedDate)

        model.setDateSpotlightRevealable(true)
        await model.load()

        XCTAssertEqual(model.dateFlash?.date.rawValue, "2027-03-15")
        XCTAssertNil(model.highlightedDate)
    }

    func testTaggedScheduleRouteKeepsAuthenticatedCalendarTargetWhileLoadingScheduleDate() async {
        let scheduleID = UUID(uuidString: "9a53c095-c8b0-4de7-91be-b2fef4134e2a")!
        let repository = CalendarRepositoryMock(scheduleOwnerID: 9)
        let targetMemberID = RootNavigationPolicy.scheduleMemberID(
            for: .taggedSchedule(scheduleID),
            authenticatedMemberID: 1,
            scheduleOwnerID: 9
        )
        let model = CalendarViewModel(
            repository: repository,
            now: date(2026, 1, 1),
            memberID: targetMemberID,
            scheduleID: scheduleID
        )

        model.setDateSpotlightRevealable(true)
        await model.load()

        XCTAssertEqual(model.selectedMemberID, 1)
        XCTAssertTrue(model.isMyCalendar)
        XCTAssertEqual(model.year, 2026)
        XCTAssertEqual(model.month, 8)
        XCTAssertEqual(model.dateFlash?.date.rawValue, "2026-08-12")
        XCTAssertNil(model.highlightedDate)
        let requestedPreviewMemberID = await repository.requestedPreviewMemberID
        let requestedScheduleMemberID = await repository.requestedScheduleMemberID
        let requestedDDayMemberID = await repository.requestedDDayMemberID
        XCTAssertNil(requestedPreviewMemberID)
        XCTAssertEqual(requestedScheduleMemberID, 1)
        XCTAssertEqual(requestedDDayMemberID, 1)
    }

    func testScheduleDeepLinkWithoutMemberTargetLoadsTheScheduleOwnersCalendar() async {
        let scheduleID = UUID(uuidString: "9a53c095-c8b0-4de7-91be-b2fef4134e2a")!
        let repository = CalendarRepositoryMock(scheduleOwnerID: 9)
        let model = CalendarViewModel(
            repository: repository,
            now: date(2026, 1, 1),
            scheduleID: scheduleID
        )

        await model.load()

        let requestedPreviewMemberID = await repository.requestedPreviewMemberID
        let requestedScheduleMemberID = await repository.requestedScheduleMemberID
        let requestedDDayMemberID = await repository.requestedDDayMemberID
        XCTAssertEqual(model.selectedMemberID, 9)
        XCTAssertFalse(model.isMyCalendar)
        XCTAssertEqual(requestedPreviewMemberID, 9)
        XCTAssertEqual(requestedScheduleMemberID, 9)
        XCTAssertEqual(requestedDDayMemberID, 9)
    }

    func testManagerCanUseQuickDutyInputForDelegatedCalendar() async {
        let repository = CalendarRepositoryMock(canManage: true, teamID: 7)
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12), memberID: 9)
        await model.load()

        model.setQuickDutyEditing(true)
        await model.applyQuickDuty(dutyTypeID: 7)

        let lastDutyUpdate = await repository.lastDutyUpdate
        XCTAssertTrue(model.isQuickDutyEditing)
        XCTAssertEqual(lastDutyUpdate?.memberId, 9)
        XCTAssertEqual(lastDutyUpdate?.dutyTypeId, 7)
    }

    func testPublicNonFriendCalendarLoadsMemberPreview() async {
        let repository = CalendarRepositoryMock()
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12), memberID: 9)

        await model.load()

        XCTAssertEqual(model.targetName, "Public member")
        XCTAssertTrue(model.targetHasProfilePhoto)
        XCTAssertEqual(model.targetProfilePhotoVersion, 12)
        let requestedPreviewMemberID = await repository.requestedPreviewMemberID
        XCTAssertEqual(requestedPreviewMemberID, 9)
    }

    func testDirectYearMonthSelectionLoadsRequestedMonth() async {
        let repository = CalendarRepositoryMock()
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12))
        await model.load()

        await model.selectYearMonth(year: 2028, month: 2)

        XCTAssertEqual(model.year, 2028)
        XCTAssertEqual(model.month, 2)
    }

    func testSlowerPreviousMonthResponseCannotOverwriteLatestMonth() async {
        let gate = CalendarMonthRaceGate()
        let repository = CalendarRepositoryMock(monthGate: gate)
        let model = CalendarViewModel(
            repository: repository,
            now: date(2026, 8, 12),
            outbox: CalendarMonthRaceOutboxStub()
        )

        let augustLoad = Task { await model.load() }
        await gate.waitForRequest(OfflineMonthKey(year: 2026, month: 8))

        let septemberLoad = Task {
            await model.selectYearMonth(year: 2026, month: 9, emitFeedback: false)
        }
        await gate.waitForRequest(OfflineMonthKey(year: 2026, month: 9))

        await gate.release(OfflineMonthKey(year: 2026, month: 9))
        await septemberLoad.value

        XCTAssertEqual(model.year, 2026)
        XCTAssertEqual(model.month, 9)
        XCTAssertEqual(
            model.days.first(where: { $0.cell.date.rawValue == "2026-09-12" })?.schedules.first?.startDateTime.rawValue,
            "2026-09-12T00:00:00"
        )

        await gate.release(OfflineMonthKey(year: 2026, month: 8))
        await augustLoad.value

        XCTAssertEqual(model.year, 2026)
        XCTAssertEqual(model.month, 9)
        XCTAssertEqual(
            model.days.first(where: { $0.cell.date.rawValue == "2026-09-12" })?.schedules.first?.startDateTime.rawValue,
            "2026-09-12T00:00:00"
        )
    }

    func testTeamRefreshCannotBeOverwrittenByOlderIdentityResponse() async {
        let gate = CalendarIdentityRaceGate()
        let repository = CalendarRepositoryMock(
            memberValues: [
                Self.member(name: "Before team", teamID: nil),
                Self.member(name: "After team", teamID: 7)
            ],
            memberGate: gate
        )
        let model = CalendarViewModel(
            repository: repository,
            now: date(2026, 8, 12),
            accountID: 1
        )

        let initialLoad = Task { await model.load() }
        await gate.waitForRequest(1)

        let refreshedLoad = Task { await model.refreshIdentityAfterTeamChange() }
        await gate.waitForRequest(2)

        await gate.release(2)
        await refreshedLoad.value

        XCTAssertEqual(model.me?.name, "After team")
        XCTAssertEqual(model.me?.teamId, 7)
        XCTAssertEqual(model.team?.id, 7)

        await gate.release(1)
        await initialLoad.value

        XCTAssertEqual(model.me?.name, "After team")
        XCTAssertEqual(model.me?.teamId, 7)
        XCTAssertEqual(model.team?.id, 7)
    }

    func testQuickDutyInputAdvancesToNextCurrentMonthDay() async {
        let repository = CalendarRepositoryMock(teamID: 7)
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12))
        await model.load()
        model.focusQuickDuty(on: model.days[11])

        await model.applyQuickDuty(dutyTypeID: 7)

        let lastDutyUpdate = await repository.lastDutyUpdate
        XCTAssertEqual(lastDutyUpdate?.day, 12)
        XCTAssertEqual(model.quickDutyDay?.cell.day, 13)
    }

    func testQuickDutyFocusClampsToTheTargetMonthWhenChangingFromLongMonth() async throws {
        let model = CalendarViewModel(
            repository: CalendarRepositoryMock(teamID: 7),
            date: DateOnly(rawValue: "2026-01-31")
        )
        await model.load()
        model.setQuickDutyEditing(true)

        let january31 = try XCTUnwrap(model.days.first { $0.cell.date.rawValue == "2026-01-31" })
        model.focusQuickDuty(on: january31, emitFeedback: false)

        await model.changeMonth(by: 1)

        XCTAssertEqual(model.year, 2026)
        XCTAssertEqual(model.month, 2)
        XCTAssertEqual(model.quickDutyDay?.cell.date.rawValue, "2026-02-28")
        XCTAssertTrue(model.quickDutyDay?.cell.isCurrentMonth == true)
    }

    func testQuickDutyDoesNotWriteThePreviousMonthWhileNewMonthLoads() async throws {
        let gate = CalendarMonthRaceGate()
        let repository = CalendarRepositoryMock(teamID: 7, monthGate: gate)
        let model = CalendarViewModel(
            repository: repository,
            date: DateOnly(rawValue: "2026-01-31")
        )

        let initialLoad = Task { await model.load() }
        await gate.waitForRequest(OfflineMonthKey(year: 2026, month: 1))
        await gate.release(OfflineMonthKey(year: 2026, month: 1))
        await initialLoad.value

        model.setQuickDutyEditing(true)
        let january31 = try XCTUnwrap(model.days.first { $0.cell.date.rawValue == "2026-01-31" })
        model.focusQuickDuty(on: january31, emitFeedback: false)

        let monthChange = Task { await model.changeMonth(by: 1) }
        await gate.waitForRequest(OfflineMonthKey(year: 2026, month: 2))

        await model.applyQuickDuty(dutyTypeID: 7)

        let lastDutyUpdate = await repository.lastDutyUpdate
        XCTAssertNil(lastDutyUpdate)

        await gate.release(OfflineMonthKey(year: 2026, month: 2))
        await monthChange.value
        XCTAssertEqual(model.quickDutyDay?.cell.date.rawValue, "2026-02-28")
    }

    func testOtherCalendarCanOnlyCompareMyDuty() async {
        let repository = CalendarRepositoryMock()
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12), memberID: 9)
        await model.load()

        await model.toggleMyDutyComparison()
        XCTAssertEqual(model.comparedMemberIDs, [1])

        await model.toggleMyDutyComparison()
        XCTAssertTrue(model.comparedMemberIDs.isEmpty)
    }

    func testComparisonFriendToggleEmitsOncePerChangeAndIgnoresUnavailableChoices() {
        let haptics = DPHapticCenter()
        let model = CalendarViewModel(repository: CalendarRepositoryMock(), now: date(2026, 8, 12), hapticCenter: haptics)
        let friend = FriendDTO(id: 4, name: "C", teamId: 7, team: "Team", hasProfilePhoto: false, profilePhotoVersion: 0, isFamily: false, displayOrder: nil)
        let unavailable = FriendDTO(id: 5, name: "D", teamId: nil, team: nil, hasProfilePhoto: false, profilePhotoVersion: 0, isFamily: false, displayOrder: nil)
        var draft: [MemberID] = [2, 3]
        model.toggleComparisonFriend(unavailable, in: &draft)
        XCTAssertNil(haptics.event)
        model.toggleComparisonFriend(friend, in: &draft)
        XCTAssertEqual(draft, [2, 3, 4])
        XCTAssertEqual(haptics.event?.kind, .selection)
        XCTAssertEqual(haptics.event?.id, 1)

        draft = [2, 3, 6]
        model.toggleComparisonFriend(friend, in: &draft)
        XCTAssertEqual(draft, [2, 3, 6])
        XCTAssertEqual(haptics.event?.id, 1)

        draft = [2, 4, 3]
        model.toggleComparisonFriend(friend, in: &draft)
        XCTAssertEqual(draft, [2, 3])
        XCTAssertEqual(haptics.event?.kind, .selection)
        XCTAssertEqual(haptics.event?.id, 2)
    }

    func testComparisonSelectionOnlyAcceptsKnownFriendsAndThreeMembers() async {
        let repository = CalendarRepositoryMock(friends: [
            FriendDTO(id: 2, name: "A", teamId: 7, team: "Team", hasProfilePhoto: false, profilePhotoVersion: 0, isFamily: false, displayOrder: nil),
            FriendDTO(id: 3, name: "B", teamId: 7, team: "Team", hasProfilePhoto: false, profilePhotoVersion: 0, isFamily: false, displayOrder: nil),
            FriendDTO(id: 4, name: "C", teamId: 7, team: "Team", hasProfilePhoto: false, profilePhotoVersion: 0, isFamily: false, displayOrder: nil),
            FriendDTO(id: 5, name: "D", teamId: 7, team: "Team", hasProfilePhoto: false, profilePhotoVersion: 0, isFamily: false, displayOrder: nil)
        ])
        let haptics = DPHapticCenter()
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12), hapticCenter: haptics)
        await model.load()

        await model.setFriendDutyComparisons([5, 2, 5, 999, 4, 3])

        XCTAssertNil(haptics.event, "The confirm button already provides feedback")
        XCTAssertEqual(model.comparedMemberIDs.count, 3)
        XCTAssertEqual(model.comparedMemberIDs, [5, 2, 4])
        let requests = await repository.refreshRequestCounts().duties
        await model.setFriendDutyComparisons([2, 4, 5])
        XCTAssertNil(haptics.event, "Reordering must not repeat the confirmation feedback")
        XCTAssertEqual(model.comparedMemberIDs, [2, 4, 5])
        let afterReorder = await repository.refreshRequestCounts().duties
        XCTAssertEqual(afterReorder, requests, "Only display order changed")
    }

    func testComparisonSelectionDropsFriendsWithoutTeamAndDoesNotRequestThem() async {
        let repository = CalendarRepositoryMock(friends: [
            FriendDTO(id: 2, name: "No team", teamId: nil, team: nil, hasProfilePhoto: false, profilePhotoVersion: 0, isFamily: false, displayOrder: nil),
            FriendDTO(id: 3, name: "Team friend", teamId: 7, team: "Team", hasProfilePhoto: false, profilePhotoVersion: 0, isFamily: false, displayOrder: nil)
        ])
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12))
        await model.load()

        // A stale selection can exist before the friend list is refreshed.
        model.comparedMemberIDs = [2]
        await model.setFriendDutyComparisons([2, 3])

        XCTAssertEqual(model.comparedMemberIDs, [3])
        let requestedOtherDutyMemberIDs = await repository.requestedOtherDutyMemberIDs
        XCTAssertEqual(requestedOtherDutyMemberIDs, [3])
    }

    func testComparisonKeepsTeamlessFriendsVisibleWithUnavailableLabel() throws {
        let teamless = FriendDTO(
            id: 2,
            name: "No team",
            teamId: nil,
            team: nil,
            hasProfilePhoto: false,
            profilePhotoVersion: 0,
            isFamily: false,
            displayOrder: nil
        )
        let teamMember = FriendDTO(
            id: 3,
            name: "Team friend",
            teamId: 7,
            team: "Team",
            hasProfilePhoto: false,
            profilePhotoVersion: 0,
            isFamily: false,
            displayOrder: nil
        )
        let teamMemberWithoutDisplayName = FriendDTO(
            id: 4,
            name: "Team friend without label",
            teamId: 7,
            team: nil,
            hasProfilePhoto: false,
            profilePhotoVersion: 0,
            isFamily: false,
            displayOrder: nil
        )

        XCTAssertFalse(CalendarComparisonPolicy.isSelectable(teamless))
        XCTAssertTrue(CalendarComparisonPolicy.isSelectable(teamMember))
        XCTAssertTrue(CalendarComparisonPolicy.isSelectable(teamMemberWithoutDisplayName))
        XCTAssertEqual(
            CalendarLocalization.text("calendar.compare.noTeam", locale: .korean),
            "소속 팀 없음"
        )

        let source = try Self.calendarViewSource()
        XCTAssertTrue(source.contains("calendar.compare.noTeam"))
        XCTAssertTrue(source.contains("CalendarComparisonPolicy.isSelectable"))
    }

    func testCalendarLocaleUsesTheAppSelectedLanguage() {
        XCTAssertEqual(CalendarLocalization.locale(languageCode: "ko").identifier, "ko")
        XCTAssertEqual(CalendarLocalization.locale(languageCode: "en").identifier, "en")
        XCTAssertEqual(CalendarLocalization.locale(languageCode: "fr-FR").identifier, "en")
    }

    func testCompactCalendarModalBodyFitsContentAndCapsForSmallPhones() {
        let maximumPanelHeight: CGFloat = 780

        XCTAssertEqual(CalendarCompactModalLayout.maximumPanelHeightRatio, 0.9)
        XCTAssertEqual(
            CalendarCompactModalLayout.bodyHeight(
                contentHeight: 360,
                maximumPanelHeight: maximumPanelHeight,
                fixedChromeHeight: 140
            ),
            360
        )
        XCTAssertEqual(
            CalendarCompactModalLayout.bodyHeight(
                contentHeight: 900,
                maximumPanelHeight: maximumPanelHeight,
                fixedChromeHeight: 140
            ),
            640
        )
    }

    func testDutyBatchUsesOnlyTemplateFileExtensions() {
        XCTAssertEqual(
            CalendarFeatureLogic.normalizedFileExtensions([".XLS", "xlsx", " .xlsx ", ""]),
            [".xls", ".xlsx"]
        )
        XCTAssertTrue(
            CalendarFeatureLogic.isSupportedDutyBatchFile(
                fileName: "roster.xls",
                fileExtensions: [".xls", ".xlsx"]
            )
        )
        XCTAssertFalse(
            CalendarFeatureLogic.isSupportedDutyBatchFile(
                fileName: "roster.csv",
                fileExtensions: [".xls", ".xlsx"]
            )
        )
    }

    func testDutyBatchFileSizePolicyRejectsTheProxyBoundaryAndUnknownMetadata() {
        let maximum = AttachmentUploadPolicy.safeMaximumBytes

        XCTAssertEqual(
            CalendarFeatureLogic.dutyBatchFileSizeValidation(maximum - 1),
            .allowed
        )
        XCTAssertEqual(
            CalendarFeatureLogic.dutyBatchFileSizeValidation(maximum),
            .tooLarge
        )
        XCTAssertEqual(
            CalendarFeatureLogic.dutyBatchFileSizeValidation(maximum + 1),
            .tooLarge
        )
        XCTAssertEqual(
            CalendarFeatureLogic.dutyBatchFileSizeValidation(nil),
            .unavailable
        )
        XCTAssertEqual(
            CalendarFeatureLogic.dutyBatchFileSizeValidation(-1),
            .unavailable
        )
    }

    func testDutyBatchDataSizePolicyKeepsTheRequestBoundaryAfterReading() {
        let maximum = AttachmentUploadPolicy.safeMaximumBytes

        XCTAssertEqual(
            CalendarFeatureLogic.dutyBatchDataSizeValidation(maximum - 1),
            .allowed
        )
        XCTAssertEqual(
            CalendarFeatureLogic.dutyBatchDataSizeValidation(maximum),
            .tooLarge
        )
        XCTAssertEqual(
            CalendarFeatureLogic.dutyBatchDataSizeValidation(maximum + 1),
            .tooLarge
        )
    }

    func testDutyBatchMultipartBodyCountsItsHeadersAndBoundaryAgainstTheLimit() throws {
        let maximum = AttachmentUploadPolicy.safeMaximumBytes
        let boundary = "DutyparkDuty-fixed"
        let emptyBody = try XCTUnwrap(
            CalendarDutyBatchMultipart.body(
                memberID: 42,
                year: 2026,
                month: 8,
                filename: "roster.xlsx",
                data: Data(),
                boundary: boundary
            )
        )
        let overhead = emptyBody.count

        let bodyBelowLimit = try XCTUnwrap(
            CalendarDutyBatchMultipart.body(
                memberID: 42,
                year: 2026,
                month: 8,
                filename: "roster.xlsx",
                data: Data(repeating: 0x41, count: maximum - overhead - 1),
                boundary: boundary
            )
        )
        XCTAssertEqual(bodyBelowLimit.count, maximum - 1)

        let bodyAtLimit = CalendarDutyBatchMultipart.body(
            memberID: 42,
            year: 2026,
            month: 8,
            filename: "roster.xlsx",
            data: Data(repeating: 0x41, count: maximum - overhead),
            boundary: boundary
        )
        XCTAssertNil(bodyAtLimit, "The complete multipart request must remain strictly below 10 MiB")
    }

    func testDutyBatchMultipartBodyRejectsOversizedDataBeforeBuildingTheBody() throws {
        let maximum = AttachmentUploadPolicy.safeMaximumBytes
        let boundary = "DutyparkDuty-fixed"
        let emptyBody = try XCTUnwrap(
            CalendarDutyBatchMultipart.body(
                memberID: 42,
                year: 2026,
                month: 8,
                filename: "roster.xlsx",
                data: Data(),
                boundary: boundary
            )
        )

        XCTAssertNil(
            CalendarDutyBatchMultipart.body(
                memberID: 42,
                year: 2026,
                month: 8,
                filename: "roster.xlsx",
                data: Data(repeating: 0x41, count: maximum - emptyBody.count + 1),
                boundary: boundary
            )
        )
    }

    func testDutyBatchRepositoryRejectsMultipartOverflowBeforeSendingARequest() async {
        CalendarURLProtocolStub.requestCount = 0
        CalendarURLProtocolStub.handler = { request in
            CalendarURLProtocolStub.requestCount += 1
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                Data(#"{"result":true,"workingDays":0,"offDays":0}"#.utf8)
            )
        }
        defer {
            CalendarURLProtocolStub.handler = nil
            CalendarURLProtocolStub.requestCount = 0
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CalendarURLProtocolStub.self]
        let repository = CalendarRepository(
            client: APIClient(
                baseURL: URL(string: "https://dutypark.test/api/")!,
                session: URLSession(configuration: configuration)
            )
        )

        do {
            _ = try await repository.uploadDutyBatch(
                memberID: 42,
                year: 2026,
                month: 8,
                filename: "roster.xlsx",
                data: Data(repeating: 0x41, count: AttachmentUploadPolicy.safeMaximumBytes - 1)
            )
            XCTFail("Multipart overhead should make this request exceed the proxy limit")
        } catch let error as APIError {
            XCTAssertEqual(error, .invalidResponse)
        } catch {
            XCTFail("Unexpected upload error: \(error)")
        }

        XCTAssertEqual(CalendarURLProtocolStub.requestCount, 0)
    }

    func testDutyBatchMultipartFilenameSanitizesQuotedEscapedAndControlCharacters() throws {
        let rawFilename = "roster\"\\night\r\n\u{0000}\u{001F}\u{007F}\u{0085}.xlsx"
        let sanitized = CalendarDutyBatchMultipart.sanitizedFilename(rawFilename)

        XCTAssertFalse(sanitized.contains("\""))
        XCTAssertFalse(sanitized.contains("\\"))
        XCTAssertFalse(
            sanitized.unicodeScalars.contains {
                $0.value <= 0x1F || $0.value == 0x7F || (0x80...0x9F).contains($0.value)
            }
        )
        XCTAssertTrue(sanitized.hasSuffix(".xlsx"))

        let body = try XCTUnwrap(
            CalendarDutyBatchMultipart.body(
                memberID: 42,
                year: 2026,
                month: 8,
                filename: rawFilename,
                data: Data(),
                boundary: "DutyparkDuty-fixed"
            )
        )
        let bodyText = String(decoding: body, as: UTF8.self)
        XCTAssertTrue(bodyText.contains("filename=\"\(sanitized)\""))
    }

    func testDutyBatchUploadPreflightsResourceMetadataBeforeMaterializingData() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Calendar/CalendarViewModel.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        let upload = try Self.declaration(named: "func uploadDutyBatch(url: URL) async", in: source)
        let metadata = try XCTUnwrap(upload.range(of: "url.resourceValues(forKeys: [.fileSizeKey])"))
        let dataRead = try XCTUnwrap(upload.range(of: "Data(contentsOf: url)"))

        XCTAssertLessThan(
            metadata.lowerBound,
            dataRead.lowerBound,
            "The file URL metadata must be checked before Data(contentsOf:)"
        )
        XCTAssertTrue(upload.contains("dutyBatchFileSizeValidation"))
        XCTAssertTrue(upload.contains("dutyBatchDataSizeValidation"))

        let repositoryURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Calendar/CalendarRepository.swift")
        let repository = try String(contentsOf: repositoryURL, encoding: .utf8)
        XCTAssertTrue(
            repository.contains("guard data.count < AttachmentUploadPolicy.safeMaximumBytes"),
            "The multipart request boundary must reject oversized Data even if a caller bypasses the ViewModel"
        )
        XCTAssertTrue(
            repository.contains("CalendarDutyBatchMultipart.body("),
            "The repository must build multipart data through the guarded builder"
        )
        XCTAssertTrue(
            repository.contains("guard let body = CalendarDutyBatchMultipart.body("),
            "The final request boundary must reject multipart overhead overflow"
        )
    }

    func testCalendarUsesTheSameCompactCellMinimumAsMobileWeb() {
        XCTAssertEqual(CalendarVisualLogic.compactCellMinimumHeight, 64)
    }

    func testCalendarOmitsEmptyDutyToolbarAboveMonthGrid() {
        XCTAssertFalse(CalendarMainLayout.shouldShowDutyToolbar(
            hasDutySummary: false,
            hasComparisonAction: false,
            hasQuickEditAction: false,
            hasImportAction: false,
            isQuickDutyEditing: false
        ))
        XCTAssertTrue(CalendarMainLayout.shouldShowDutyToolbar(
            hasDutySummary: true,
            hasComparisonAction: false,
            hasQuickEditAction: false,
            hasImportAction: false,
            isQuickDutyEditing: false
        ))
        XCTAssertTrue(CalendarMainLayout.shouldShowDutyToolbar(
            hasDutySummary: false,
            hasComparisonAction: false,
            hasQuickEditAction: false,
            hasImportAction: false,
            isQuickDutyEditing: true
        ))
        XCTAssertTrue(CalendarMainLayout.shouldShowDutyToolbar(
            hasDutySummary: false,
            hasComparisonAction: true,
            hasQuickEditAction: false,
            hasImportAction: false,
            isQuickDutyEditing: false
        ))
        XCTAssertTrue(CalendarMainLayout.shouldShowDutyToolbar(
            hasDutySummary: false,
            hasComparisonAction: false,
            hasQuickEditAction: true,
            hasImportAction: false,
            isQuickDutyEditing: false
        ))
        XCTAssertTrue(CalendarMainLayout.shouldShowDutyToolbar(
            hasDutySummary: false,
            hasComparisonAction: false,
            hasQuickEditAction: false,
            hasImportAction: true,
            isQuickDutyEditing: false
        ))
    }

    func testCalendarTypographyMatchesReadableMobileWebScale() {
        XCTAssertEqual(CalendarTypography.weekday, 12)
        XCTAssertEqual(CalendarTypography.dayNumber, 13)
        XCTAssertEqual(CalendarTypography.cellContent, 10)
        XCTAssertEqual(CalendarTypography.cellMicro, 9)
        XCTAssertEqual(CalendarTypography.detailTitle, 16)
        XCTAssertEqual(CalendarTypography.detailMetadata, 14)
        XCTAssertGreaterThanOrEqual(CalendarTypography.cellContent, 10)
    }

    func testDutyBackgroundUsesAdaptiveForegroundContrast() {
        XCTAssertTrue(CalendarVisualLogic.usesLightForeground(on: "#111827"))
        XCTAssertTrue(CalendarVisualLogic.usesLightForeground(on: "3B82F6"))
        XCTAssertFalse(CalendarVisualLogic.usesLightForeground(on: "#FCD34D"))
        XCTAssertTrue(CalendarVisualLogic.usesLightForeground(on: "#7F7F7F"))
        XCTAssertFalse(CalendarVisualLogic.usesLightForeground(on: "#808080"))
        XCTAssertFalse(CalendarVisualLogic.usesLightForeground(on: nil))

        let colors: [String?] = ["#111827", "3B82F6", "#FCD34D", "#7F7F7F", "#808080", nil]
        for color in colors {
            XCTAssertEqual(
                DPCalendarCellStyle.usesLightForeground(on: color),
                CalendarVisualLogic.usesLightForeground(on: color),
                "Both calendar grids must use the same duty-color contrast threshold"
            )
        }
    }

    /// Search runs only on submit, so its summary describes the last search that ran,
    /// not whatever is in the field now.
    func testSearchSummaryFollowsTheSubmittedQueryNotTheField() async throws {
        let repository = CalendarRepositoryMock(canManage: true, searchPages: 2)
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12), memberID: 9)
        await model.load()

        model.searchQuery = "dd"
        XCTAssertNil(model.searchedQuery, "Nothing is summarised before the first search")

        await model.search()
        XCTAssertEqual(model.searchedQuery, "dd")
        XCTAssertEqual(model.searchResults.count, 1)

        model.searchQuery = "ddx"
        XCTAssertEqual(model.searchedQuery, "dd", "Typing does not change the summary")
        model.searchQuery = ""
        XCTAssertEqual(model.searchedQuery, "dd", "Clearing the field keeps the last search until the next submit")

        model.searchQuery = "ddx"
        await model.loadMoreSearchResults()
        XCTAssertEqual(model.searchResults.map(\.content), ["dd 0", "dd 1"], "More results continue the submitted search")
        XCTAssertEqual(model.searchedQuery, "dd")

        await model.search()
        XCTAssertEqual(model.searchedQuery, "ddx")
        XCTAssertEqual(model.searchResults.map(\.content), ["ddx 0"])
        let requests = await repository.searchRequests
        XCTAssertEqual(requests, ["dd#0", "dd#1", "ddx#0"])

        let searchView = try Self.declaration(named: "private struct ScheduleSearchView: View", in: Self.calendarViewSource())
        XCTAssertTrue(searchView.contains("if let searchedQuery = model.searchedQuery"), "The summary appears once a search has run")
        XCTAssertTrue(
            searchView.contains("\"calendar.search.summary\", searchedQuery, model.searchResults.count"),
            "The summary names the submitted query"
        )
        XCTAssertFalse(
            searchView.contains("\"calendar.search.summary\", trimmedQuery"),
            "The summary does not follow the live field"
        )
    }

    /// Adding and editing are one editor, so their header badges differ in wording only: both
    /// take the accent, rather than a green "Add" that read as a success state.
    func testScheduleModeBadgesShareTheAccentColour() throws {
        let source = try Self.calendarViewSource()
        let badges = try Self.declaration(named: "private var modalModeBadge: some View", in: source)
        let badge = try Self.declaration(named: "private func modeBadge(", in: source)

        XCTAssertTrue(badges.contains(#"modeBadge("calendar.schedule.add")"#))
        XCTAssertTrue(badges.contains(#"modeBadge("calendar.schedule.edit")"#))
        XCTAssertFalse(badges.contains("DPColor.success"))
        XCTAssertTrue(badge.contains(".foregroundStyle(DPColor.accent)"))
        XCTAssertTrue(badge.contains(".background(DPColor.accent.opacity(0.12))"))
    }

    /// Submitting a search hands the screen to its results, so the keyboard goes away whether
    /// the search was sent from the return key or the button: both go through one submit that
    /// clears the field's focus.
    func testSubmittingASearchDismissesTheKeyboard() throws {
        let searchView = try Self.declaration(named: "private struct ScheduleSearchView: View", in: Self.calendarViewSource())
        let submit = try Self.declaration(named: "private func performSearch()", in: searchView)

        XCTAssertTrue(searchView.contains("@FocusState private var isQueryFocused: Bool"))
        XCTAssertTrue(searchView.contains(".focused($isQueryFocused)"), "The query field's focus is held by the view")
        XCTAssertTrue(searchView.contains(".onSubmit(performSearch)"), "The return key submits")
        XCTAssertTrue(searchView.contains("Button(action: performSearch)"), "The button submits")
        XCTAssertTrue(submit.contains("isQueryFocused = false"), "Submitting clears the focus")
    }

    /// Every way out of the search, including picking a result, starts the next one empty.
    func testClosingTheSearchStartsTheNextOneEmpty() async throws {
        let repository = CalendarRepositoryMock(canManage: true, searchPages: 2)
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12), memberID: 9)
        await model.load()
        model.searchQuery = "dd"
        await model.search()
        XCTAssertTrue(model.canLoadMoreSearchResults)

        model.resetSearch()
        XCTAssertEqual(model.searchQuery, "")
        XCTAssertNil(model.searchedQuery)
        XCTAssertTrue(model.searchResults.isEmpty)
        XCTAssertFalse(model.canLoadMoreSearchResults)
        await model.loadMoreSearchResults()
        XCTAssertTrue(model.searchResults.isEmpty, "Paging does not resume the closed search")

        model.searchQuery = "dd"
        await model.search()
        let requests = await repository.searchRequests
        XCTAssertEqual(requests, ["dd#0", "dd#0"], "The next search starts again from the first page")

        let source = try Self.calendarViewSource()
        XCTAssertTrue(
            source.contains(".onChange(of: isSearchCoverOnScreen) { _, isOnScreen in\n            if !isOnScreen { model.resetSearch() }\n        }"),
            "The search resets once its cover has finished closing, whichever way it closed"
        )
    }

    func testASearchAnsweredAfterTheSearchClosedStaysCleared() async {
        let gate = CalendarTabRefreshGate()
        let repository = CalendarRepositoryMock(canManage: true, searchPages: 2, searchGate: gate)
        let model = CalendarViewModel(repository: repository, now: date(2026, 8, 12), memberID: 9)
        await model.load()
        model.searchQuery = "dd"
        let search = Task { await model.search() }
        await gate.waitForRequest()

        model.resetSearch()
        await gate.release()
        await search.value

        XCTAssertNil(model.searchedQuery)
        XCTAssertTrue(model.searchResults.isEmpty)
        XCTAssertFalse(model.canLoadMoreSearchResults)
        XCTAssertNil(model.errorMessage)
    }

    func testReadOnlyFriendCalendarDoesNotOfferScheduleSearch() async {
        let readOnly = CalendarViewModel(
            repository: CalendarRepositoryMock(canManage: false),
            now: date(2026, 8, 12),
            memberID: 9
        )
        await readOnly.load()
        XCTAssertFalse(readOnly.canSearchSchedules)

        let manager = CalendarViewModel(
            repository: CalendarRepositoryMock(canManage: true),
            now: date(2026, 8, 12),
            memberID: 9
        )
        await manager.load()
        XCTAssertTrue(manager.canSearchSchedules)
    }

    func testDutyMutationIsBlockedWhenMyCalendarHasNoTeam() async {
        let haptics = DPHapticCenter()
        let repository = CalendarRepositoryMock()
        let model = CalendarViewModel(
            repository: repository,
            now: date(2026, 8, 12),
            hapticCenter: haptics
        )

        await model.load()
        let day = model.days[0]
        await model.updateDuty(day: day, dutyTypeID: 1)

        let lastDutyUpdate = await repository.lastDutyUpdate
        XCTAssertNil(lastDutyUpdate)
        XCTAssertEqual(haptics.event?.kind, .warning)
        XCTAssertEqual(
            model.errorMessage,
            CalendarLocalization.text("calendar.duty.noTeam.message")
        )
    }

    func testCalendarSourceConnectsNoTeamDutyNoticeToTeamNavigation() throws {
        let source = try Self.calendarViewSource()

        XCTAssertTrue(source.contains("calendar.duty.noTeam.message"))
        XCTAssertTrue(source.contains("calendar.duty.noTeam.openTeam"))
        XCTAssertTrue(source.contains("onOpenTeam"))
    }

    func testDutyColorParserRejectsMalformedValues() {
        XCTAssertNil(CalendarVisualLogic.rgb(nil))
        XCTAssertNil(CalendarVisualLogic.rgb("#12345"))
        XCTAssertNil(CalendarVisualLogic.rgb("not-a-color"))
    }

    func testDutyColorParserAcceptsHashAndBareHex() {
        let hashed = CalendarVisualLogic.rgb("#3B82F6")
        let bare = CalendarVisualLogic.rgb("3b82f6")

        XCTAssertEqual(hashed?.red, 59)
        XCTAssertEqual(hashed?.green, 130)
        XCTAssertEqual(hashed?.blue, 246)
        XCTAssertEqual(hashed?.red, bare?.red)
        XCTAssertEqual(hashed?.green, bare?.green)
        XCTAssertEqual(hashed?.blue, bare?.blue)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        CalendarDateSupport.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func calendarDuty(color: String) -> DutyDTO {
        DutyDTO(
            year: 2026,
            month: 8,
            day: 12,
            dutyType: "Night",
            dutyColor: color,
            isOff: false,
            dutyTypeId: 7,
            source: .override,
            dutyAbbreviation: "N"
        )
    }

    private static func member(name: String, teamID: TeamID?) -> MemberDTO {
        MemberDTO(
            id: 1,
            name: name,
            email: "test@duty.park",
            teamId: teamID,
            team: teamID == nil ? nil : "Team",
            calendarVisibility: .friends,
            kakaoId: nil,
            naverId: nil,
            hasPassword: true,
            hasProfilePhoto: false,
            profilePhotoVersion: 0
        )
    }
}

private func tagItem(
    id: MemberID,
    name: String,
    team: String?,
    isFamily: Bool = false,
    displayOrder: Int64? = nil
) -> DPFriendTagItem {
    DPFriendTagItem(
        id: id,
        name: name,
        team: team,
        hasProfilePhoto: false,
        profilePhotoVersion: 0,
        isFamily: isFamily,
        displayOrder: displayOrder
    )
}

private actor CalendarRepositoryMock: CalendarRepositoryProtocol {
    var savedSchedule: ScheduleSaveDTO?
    var requestedPreviewMemberID: MemberID?
    var requestedScheduleMemberID: MemberID?
    var requestedDDayMemberID: MemberID?
    var requestedOtherDutyMemberIDs: [MemberID] = []
    var lastDutyUpdate: DutyUpdateDTO?
    var deleteScheduleCount = 0
    var untagCount = 0
    var deleteDDayCount = 0
    var saveDDayCount = 0
    var dutyRequestCount = 0
    var teamRequestCount = 0
    /// Each search request as "query#page".
    var searchRequests: [String] = []
    /// Pages of one result each answered for any query; zero answers an empty page.
    let searchPages: Int
    let searchGate: CalendarTabRefreshGate?
    let canManageValue: Bool
    let cancelMemberLoad: Bool
    let friendValues: [FriendDTO]
    let teamID: TeamID?
    let scheduleOwnerID: MemberID
    let failDestructiveMutations: Bool
    let returnsTaggedSchedule: Bool
    let otherDutyValues: [OtherDutyResponse]
    let monthGate: CalendarMonthRaceGate?
    let teamRefreshGate: CalendarTabRefreshGate?
    let memberValues: [MemberDTO]
    let memberGate: CalendarIdentityRaceGate?
    let saveDDayError: APIError?
    let scheduleCreated: Bool
    private var dutyValues: [DutyDTO]
    private var dutyTypeValues: [DutyTypeDTO]

    init(
        canManage: Bool = false,
        cancelMemberLoad: Bool = false,
        friends: [FriendDTO] = [],
        teamID: TeamID? = nil,
        scheduleOwnerID: MemberID = 1,
        failDestructiveMutations: Bool = false,
        returnsTaggedSchedule: Bool = false,
        otherDuties: [OtherDutyResponse] = [],
        monthGate: CalendarMonthRaceGate? = nil,
        teamRefreshGate: CalendarTabRefreshGate? = nil,
        memberValues: [MemberDTO] = [],
        memberGate: CalendarIdentityRaceGate? = nil,
        saveDDayError: APIError? = nil,
        scheduleCreated: Bool = true,
        duties: [DutyDTO] = [],
        dutyTypes: [DutyTypeDTO] = [],
        searchPages: Int = 0,
        searchGate: CalendarTabRefreshGate? = nil
    ) {
        self.searchPages = searchPages
        self.searchGate = searchGate
        canManageValue = canManage
        self.cancelMemberLoad = cancelMemberLoad
        friendValues = friends
        self.teamID = teamID
        self.scheduleOwnerID = scheduleOwnerID
        self.failDestructiveMutations = failDestructiveMutations
        self.returnsTaggedSchedule = returnsTaggedSchedule
        otherDutyValues = otherDuties
        self.monthGate = monthGate
        self.teamRefreshGate = teamRefreshGate
        self.memberValues = memberValues
        self.memberGate = memberGate
        self.saveDDayError = saveDDayError
        self.scheduleCreated = scheduleCreated
        dutyValues = duties
        dutyTypeValues = dutyTypes
    }

    func member() async throws -> MemberDTO {
        if cancelMemberLoad { throw CancellationError() }
        if !memberValues.isEmpty, let memberGate {
            let requestNumber = await memberGate.registerMemberRequest()
            await memberGate.waitForRelease(requestNumber)
            return memberValues[min(requestNumber - 1, memberValues.count - 1)]
        }
        return MemberDTO(
            id: 1, name: "Tester", email: "test@duty.park", teamId: teamID,
            team: teamID == nil ? nil : "Team",
            calendarVisibility: .friends, kakaoId: nil, naverId: nil, hasPassword: true,
            hasProfilePhoto: false, profilePhotoVersion: 0
        )
    }
    func member(id: MemberID) async throws -> MemberPreviewDTO {
        requestedPreviewMemberID = id
        return MemberPreviewDTO(
            id: id,
            name: "Public member",
            teamId: teamID,
            team: teamID == nil ? "Public team" : "Team",
            hasProfilePhoto: true,
            profilePhotoVersion: 12
        )
    }
    func friends() async throws -> [FriendDTO] { friendValues }
    func team(id: TeamID) async throws -> TeamDTO {
        guard !memberValues.isEmpty || teamID == id else { throw APIError.invalidResponse }
        teamRequestCount += 1
        if teamRequestCount > 1 { await teamRefreshGate?.wait() }
        return TeamDTO(
            id: id,
            name: "Team",
            description: nil,
            dutyTypes: dutyTypeValues,
            members: [],
            createdDate: LocalDateTimeValue(rawValue: "2026-08-12T00:00:00"),
            lastModifiedDate: LocalDateTimeValue(rawValue: "2026-08-12T00:00:00"),
            adminId: 1,
            adminName: "After team",
            dutyBatchTemplate: nil
        )
    }
    func canManage(memberID: MemberID) async throws -> Bool { canManageValue }
    func updateCalendarValues(duties: [DutyDTO], dutyTypes: [DutyTypeDTO]) {
        dutyValues = duties
        dutyTypeValues = dutyTypes
    }
    func refreshRequestCounts() -> (team: Int, duties: Int) {
        (teamRequestCount, dutyRequestCount)
    }
    func calendar(year: Int, month: Int) async throws -> [TeamDayDTO] {
        await monthGate?.wait(year: year, month: month)
        return (1...42).map { TeamDayDTO(year: year, month: month, day: $0) }
    }
    func duties(memberID: MemberID, year: Int, month: Int) async throws -> [DutyDTO] {
        dutyRequestCount += 1
        return dutyValues
    }
    func otherDuties(memberIDs: [MemberID], year: Int, month: Int) async throws -> [OtherDutyResponse] {
        requestedOtherDutyMemberIDs = memberIDs
        return otherDutyValues
    }
    func schedules(memberID: MemberID, year: Int, month: Int) async throws -> [[ScheduleDTO]] {
        requestedScheduleMemberID = memberID
        var result = Array(repeating: [ScheduleDTO](), count: 42)
        result[11] = [schedule(year: year, month: month)]
        return result
    }
    func holidays(year: Int, month: Int) async throws -> [[HolidayDTO]] { Array(repeating: [], count: 42) }
    func dDays(memberID: MemberID, isMine: Bool) async throws -> [DDayDTO] {
        requestedDDayMemberID = memberID
        return []
    }
    func todoBoard() async throws -> TodoBoardDTO {
        TodoBoardDTO(todo: [], inProgress: [], done: [], counts: TodoCountsDTO(todo: 0, inProgress: 0, done: 0, total: 0))
    }
    func saveSchedule(_ request: ScheduleSaveDTO) async throws -> ScheduleSaveResponse {
        savedSchedule = request
        return try JSONDecoder().decode(
            ScheduleSaveResponse.self,
            from: Data("{\"id\":\"\(UUID())\",\"created\":\(scheduleCreated)}".utf8)
        )
    }
    func deleteSchedule(id: ScheduleID) async throws {
        deleteScheduleCount += 1
        if failDestructiveMutations { throw APIError.invalidResponse }
    }
    func untagSelf(scheduleID: ScheduleID) async throws {
        untagCount += 1
        if failDestructiveMutations { throw APIError.invalidResponse }
    }
    func searchSchedules(memberID: MemberID, query: String, page: Int) async throws -> PageResponse<ScheduleSearchResultDTO> {
        searchRequests.append("\(query)#\(page)")
        if let searchGate { await searchGate.wait() }
        guard searchPages > 0 else {
            return try JSONDecoder().decode(PageResponse<ScheduleSearchResultDTO>.self, from: Data(#"{"content":[],"totalPages":0,"totalElements":0,"last":true,"first":true,"size":10,"number":0,"numberOfElements":0,"empty":true}"#.utf8))
        }
        let result = ScheduleSearchResultDTO(
            content: "\(query) \(page)",
            startDateTime: LocalDateTimeValue(rawValue: "2026-08-12T09:00:00"),
            endDateTime: LocalDateTimeValue(rawValue: "2026-08-12T10:00:00"),
            visibility: .privateAccess,
            isTagged: false,
            author: "Tester"
        )
        return PageResponse(
            content: [result],
            totalPages: searchPages,
            totalElements: Int64(searchPages),
            last: page >= searchPages - 1,
            first: page == 0,
            size: 1,
            number: page,
            numberOfElements: 1,
            empty: false
        )
    }
    func scheduleBasic(id: ScheduleID) async throws -> ScheduleBasicInfoDTO {
        ScheduleBasicInfoDTO(id: id, memberId: scheduleOwnerID, memberName: "Tester", startDateTime: LocalDateTimeValue(rawValue: "2026-08-12T00:00:00"), content: "Night duty")
    }
    func updateDuty(_ request: DutyUpdateDTO) async throws { lastDutyUpdate = request }
    func uploadDutyBatch(memberID: MemberID, year: Int, month: Int, filename: String, data: Data) async throws -> DutyBatchUploadResult {
        DutyBatchUploadResult(result: true, errorCode: nil, errorDetails: nil, startDate: nil, endDate: nil, workingDays: 20, offDays: 10)
    }
    func saveDDay(_ request: DDaySaveDTO) async throws -> DDayDTO {
        saveDDayCount += 1
        if let saveDDayError { throw saveDDayError }
        return DDayDTO(id: 1, title: request.title, date: request.date, isPrivate: request.isPrivate, calc: 0, daysLeft: 0)
    }
    func deleteDDay(id: Int64) async throws {
        deleteDDayCount += 1
        if failDestructiveMutations { throw APIError.invalidResponse }
    }

    private func schedule(year: Int, month: Int) -> ScheduleDTO {
        ScheduleDTO(
            id: UUID(), content: "Night duty", description: "", position: 0,
            year: year, month: month, dayOfMonth: 12,
            startDateTime: LocalDateTimeValue(rawValue: String(format: "%04d-%02d-12T00:00:00", year, month)),
            endDateTime: LocalDateTimeValue(rawValue: String(format: "%04d-%02d-12T01:00:00", year, month)),
            isTagged: returnsTaggedSchedule, owner: "Tester", taggedByMember: nil, tags: [], visibility: .friends,
            dateToCompare: DateOnly(rawValue: String(format: "%04d-%02d-12", year, month)), attachments: [],
            startDate: DateOnly(rawValue: String(format: "%04d-%02d-12", year, month)), daysFromStart: 1,
            endDate: DateOnly(rawValue: String(format: "%04d-%02d-12", year, month)),
            curDate: DateOnly(rawValue: String(format: "%04d-%02d-12", year, month)), totalDays: 1
        )
    }
}

private actor CalendarMonthRaceGate {
    private var requested: Set<OfflineMonthKey> = []
    private var requestCounts: [OfflineMonthKey: Int] = [:]
    private var countWaiters: [OfflineMonthKey: [(Int, CheckedContinuation<Void, Never>)]] = [:]
    private var requestWaiters: [OfflineMonthKey: [CheckedContinuation<Void, Never>]] = [:]
    private var releaseWaiters: [OfflineMonthKey: [CheckedContinuation<Void, Never>]] = [:]

    func wait(year: Int, month: Int) async {
        let key = OfflineMonthKey(year: year, month: month)
        requested.insert(key)
        requestCounts[key, default: 0] += 1
        let readyWaiters = countWaiters[key, default: []].filter { $0.0 <= requestCounts[key, default: 0] }
        countWaiters[key] = countWaiters[key, default: []].filter { $0.0 > requestCounts[key, default: 0] }
        readyWaiters.forEach { $0.1.resume() }
        requestWaiters.removeValue(forKey: key)?.forEach { $0.resume() }
        await withCheckedContinuation { continuation in
            releaseWaiters[key, default: []].append(continuation)
        }
    }

    func waitForRequest(_ key: OfflineMonthKey) async {
        guard !requested.contains(key) else { return }
        await withCheckedContinuation { continuation in
            requestWaiters[key, default: []].append(continuation)
        }
    }

    func release(_ key: OfflineMonthKey) {
        releaseWaiters.removeValue(forKey: key)?.forEach { $0.resume() }
    }

    func waitForRequestCount(_ count: Int, key: OfflineMonthKey) async {
        guard requestCounts[key, default: 0] < count else { return }
        await withCheckedContinuation { continuation in
            countWaiters[key, default: []].append((count, continuation))
        }
    }
}

private actor CalendarTabRefreshGate {
    private var requested = false
    private var requestWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiter: CheckedContinuation<Void, Never>?

    func wait() async {
        requested = true
        requestWaiters.forEach { $0.resume() }
        requestWaiters.removeAll()
        await withCheckedContinuation { releaseWaiter = $0 }
    }

    func waitForRequest() async {
        guard !requested else { return }
        await withCheckedContinuation { requestWaiters.append($0) }
    }

    func release() {
        releaseWaiter?.resume()
        releaseWaiter = nil
    }
}

private actor CalendarIdentityRaceGate {
    private var memberRequestCount = 0
    private var requestWaiters: [Int: [CheckedContinuation<Void, Never>]] = [:]
    private var releaseWaiters: [Int: [CheckedContinuation<Void, Never>]] = [:]

    func registerMemberRequest() -> Int {
        memberRequestCount += 1
        let requestNumber = memberRequestCount
        requestWaiters.removeValue(forKey: requestNumber)?.forEach { $0.resume() }
        return requestNumber
    }

    func waitForRequest(_ requestNumber: Int) async {
        guard memberRequestCount >= requestNumber else {
            await withCheckedContinuation { continuation in
                requestWaiters[requestNumber, default: []].append(continuation)
            }
            return
        }
    }

    func waitForRelease(_ requestNumber: Int) async {
        await withCheckedContinuation { continuation in
            releaseWaiters[requestNumber, default: []].append(continuation)
        }
    }

    func release(_ requestNumber: Int) {
        releaseWaiters.removeValue(forKey: requestNumber)?.forEach { $0.resume() }
    }
}

private actor CalendarMonthRaceOutboxStub: OfflineOutboxProviding {
    func enqueueScheduleCreate(
        accountID: MemberID,
        request: ScheduleSaveDTO,
        operationID: UUID,
        now: Date
    ) async throws -> OfflineOutboxEntry {
        fatalError("Not used by the calendar month race test")
    }

    func enqueueTodoCreate(
        accountID: MemberID,
        request: TodoRequest,
        operationID: UUID,
        now: Date
    ) async throws -> OfflineOutboxEntry {
        fatalError("Not used by the calendar month race test")
    }

    func entries(accountID: MemberID) async -> [OfflineOutboxEntry] { [] }
    func pendingEntries(accountID: MemberID, now: Date) async -> [OfflineOutboxEntry] { [] }

    func recordRetry(
        accountID: MemberID,
        operationID: UUID,
        error: OfflineOutboxFailure,
        nextAttemptAt: Date?
    ) async throws {}

    func markPermanentFailure(
        accountID: MemberID,
        operationID: UUID,
        error: OfflineOutboxFailure
    ) async throws {}

    func retryPermanentFailure(
        accountID: MemberID,
        operationID: UUID,
        now: Date
    ) async throws {}

    func markSucceeded(accountID: MemberID, operationID: UUID) async throws {}
    func purge(accountID: MemberID) async throws {}
}

private final class CalendarURLProtocolStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> (HTTPURLResponse, Data))?
    nonisolated(unsafe) static var requestCount = 0

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            fatalError("CalendarURLProtocolStub handler is not set")
        }
        Self.requestCount += 1
        let (response, data) = handler(request)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// A jump to a specific date spotlights it for a moment and then leaves nothing highlighted;
/// only quick duty editing keeps a persistent selection.
@MainActor
final class CalendarDateFlashTests: XCTestCase {
    func testGoingToTodayNeitherHighlightsNorFlashesToday() async throws {
        let clock = CalendarDateFlashClock()
        let haptics = DPHapticCenter()
        let model = makeModel(clock: clock, haptics: haptics)
        await model.load()
        await model.showSearchResult(searchResult(on: "2030-01-15"))
        XCTAssertNotNil(model.dateFlash)

        await model.goToToday()

        XCTAssertNil(model.highlightedDate)
        XCTAssertNil(model.dateFlash, "Going to the current month clears a running flash and adds none")
        XCTAssertEqual(haptics.event?.kind, .routine)
        let navigationEventID = haptics.event?.id

        await model.goToToday()

        XCTAssertNil(model.highlightedDate)
        XCTAssertNil(model.dateFlash)
        XCTAssertEqual(haptics.event?.id, navigationEventID, "Going to the month already shown stays silent")
    }

    func testSearchResultFlashesItsDateThenLeavesNothingHighlighted() async throws {
        let clock = CalendarDateFlashClock()
        let model = makeModel(clock: clock)
        await model.load()

        await model.showSearchResult(searchResult(on: "2026-09-03"))

        XCTAssertEqual(model.year, 2026)
        XCTAssertEqual(model.month, 9)
        XCTAssertEqual(model.dateFlash?.date.rawValue, "2026-09-03")
        XCTAssertNil(model.highlightedDate, "A search result is not a persistent selection")
        await waitUntil { await clock.pendingCount == 1 }
        let requested = await clock.requested
        XCTAssertEqual(requested, [CalendarDateFlash.duration])

        await clock.advanceOldest()
        await waitUntil { model.dateFlash == nil }

        XCTAssertNil(model.dateFlash)
        XCTAssertNil(model.highlightedDate)
    }

    func testFlashingTheSameDateAgainReplaysTheFlash() async throws {
        let clock = CalendarDateFlashClock()
        let model = makeModel(clock: clock)
        await model.load()
        let result = searchResult(on: "2026-08-20")

        await model.showSearchResult(result)
        let first = try XCTUnwrap(model.dateFlash)
        await model.showSearchResult(result)
        let replay = try XCTUnwrap(model.dateFlash)

        XCTAssertEqual(replay.date, first.date)
        XCTAssertNotEqual(replay.id, first.id, "A new flash identity restarts the animation")

        await waitUntil { await clock.pendingCount == 2 }
        await clock.advanceOldest()
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(model.dateFlash, replay, "The earlier flash's timer must not cut the replay short")

        await clock.advanceOldest()
        await waitUntil { model.dateFlash == nil }
        XCTAssertNil(model.dateFlash)
    }

    func testDeepLinkDateFlashesOnceTheMonthIsShownWithoutSelectingIt() async throws {
        let clock = CalendarDateFlashClock()
        let model = makeModel(clock: clock, date: DateOnly(rawValue: "2026-08-20"))

        XCTAssertNil(model.highlightedDate)
        XCTAssertNil(model.dateFlash, "The spotlight waits until the month's days are on screen")

        await model.load()

        XCTAssertEqual(model.dateFlash?.date.rawValue, "2026-08-20")
        XCTAssertNil(model.highlightedDate)
    }

    func testQuickDutySelectionStaysPersistentThroughAFlash() async throws {
        let clock = CalendarDateFlashClock()
        let model = makeModel(clock: clock, repository: CalendarRepositoryMock(teamID: 7))
        await model.load()
        model.setQuickDutyEditing(true, emitFeedback: false)
        let focused = try XCTUnwrap(model.days.first { $0.cell.date.rawValue == "2026-08-12" })

        model.focusQuickDuty(on: focused, emitFeedback: false)

        XCTAssertEqual(model.highlightedDate, focused.cell.date)
        XCTAssertNil(model.dateFlash, "Focusing a quick duty day is a selection, not a flash")

        await model.showSearchResult(searchResult(on: "2026-08-20"))
        await waitUntil { await clock.pendingCount == 1 }
        await clock.advanceOldest()
        await waitUntil { model.dateFlash == nil }

        XCTAssertEqual(model.highlightedDate, focused.cell.date)
        XCTAssertEqual(model.quickDutyDay?.cell.date, focused.cell.date)
    }

    func testEnteringQuickDutyEditingRingsTheDayItWillWrite() async throws {
        let model = makeModel(clock: CalendarDateFlashClock(), repository: CalendarRepositoryMock(teamID: 7))
        await model.load()
        XCTAssertNil(model.highlightedDate)

        model.setQuickDutyEditing(true, emitFeedback: false)

        // The focused day is the one the next duty is written to, so it carries the ring
        // from the start rather than only after the first tap.
        let focused = try XCTUnwrap(model.quickDutyDay)
        XCTAssertEqual(model.highlightedDate, focused.cell.date)
    }

    func testChangingMonthWhileQuickDutyEditingMovesTheRingWithTheFocus() async throws {
        let model = makeModel(clock: CalendarDateFlashClock(), repository: CalendarRepositoryMock(teamID: 7))
        await model.load()
        model.setQuickDutyEditing(true, emitFeedback: false)

        _ = await model.changeMonth(by: 1)

        let focused = try XCTUnwrap(model.quickDutyDay)
        XCTAssertEqual(model.highlightedDate, focused.cell.date)
    }

    func testSearchResultIsSpotlitOnlyOnceTheSearchHasClosed() async throws {
        let clock = CalendarDateFlashClock()
        let model = makeModel(clock: clock)
        await model.load()
        model.setDateSpotlightRevealable(false)

        await model.showSearchResult(searchResult(on: "2026-09-03"))

        XCTAssertEqual(model.month, 9, "The month changes behind the closing search")
        XCTAssertNil(model.dateFlash, "The dim must not fade in under the closing search")
        let requestedWhileCovered = await clock.requested
        XCTAssertTrue(requestedWhileCovered.isEmpty)

        model.setDateSpotlightRevealable(true)

        XCTAssertEqual(model.dateFlash?.date.rawValue, "2026-09-03")
        await waitUntil { await clock.pendingCount == 1 }
        let requested = await clock.requested
        XCTAssertEqual(requested, [CalendarDateFlash.duration])
    }

    func testDeepLinkDateWaitsForTheScreenToFinishAppearing() async throws {
        let clock = CalendarDateFlashClock()
        let model = makeModel(clock: clock, date: DateOnly(rawValue: "2026-08-20"), revealable: false)

        await model.load()

        XCTAssertNil(model.dateFlash, "A push still sliding in would hide the dim arriving")

        model.setDateSpotlightRevealable(true)

        XCTAssertEqual(model.dateFlash?.date.rawValue, "2026-08-20")
    }

    func testScreenThatSettlesBeforeItsMonthLoadsSpotlightsOnceTheDaysAreShown() async throws {
        let clock = CalendarDateFlashClock()
        let model = makeModel(clock: clock, date: DateOnly(rawValue: "2026-08-20"), revealable: false)

        model.setDateSpotlightRevealable(true)

        XCTAssertNil(model.dateFlash, "There is no tile to light before the month loads")

        await model.load()

        XCTAssertEqual(model.dateFlash?.date.rawValue, "2026-08-20")
    }

    func testSettlingAgainDoesNotReplayASpotlightAlreadyShown() async throws {
        let clock = CalendarDateFlashClock()
        let model = makeModel(clock: clock, date: DateOnly(rawValue: "2026-08-20"))
        await model.load()
        let shown = try XCTUnwrap(model.dateFlash)
        await waitUntil { await clock.pendingCount == 1 }
        await clock.advanceOldest()
        await waitUntil { model.dateFlash == nil }

        model.setDateSpotlightRevealable(false)
        model.setDateSpotlightRevealable(true)

        XCTAssertNil(model.dateFlash, "Returning to the screen does not spotlight \(shown.date.rawValue) again")
    }

    func testSpotlightTimelineEasesInHoldsAndEasesOutLikeTheWeb() {
        let steps = CalendarDateFlash.steps

        XCTAssertEqual(CalendarDateFlash.duration, 1.95, accuracy: 0.001)
        XCTAssertEqual(steps.map(\.duration).reduce(0, +), CalendarDateFlash.duration, accuracy: 0.001)
        XCTAssertEqual(steps.map(\.dim), [0.4, 0.4, 0], "One peak at 40% dim, then nothing remains")
        XCTAssertEqual(steps.map(\.curve), [.easeIn, .linear, .easeOut])
        XCTAssertEqual(steps[0].duration, 0.25, accuracy: 0.001, "Eases in over 0.25s")
        XCTAssertEqual(steps[0].duration + steps[1].duration, 1.05, accuracy: 0.001, "Holds until 1.05s")
        XCTAssertEqual(steps[2].duration, 0.9, accuracy: 0.001, "Eases out over 0.9s")
    }

    func testStartingAFlashScrollsItsDayIntoViewAndEndingItScrollsNothing() async throws {
        let clock = CalendarDateFlashClock()
        let model = makeModel(clock: clock)
        await model.load()

        await model.showSearchResult(searchResult(on: "2026-09-03"))

        let target = try XCTUnwrap(CalendarDateFlash.scrollTarget(for: model.dateFlash))
        XCTAssertEqual(target, model.days.first { $0.cell.date.rawValue == "2026-09-03" }?.id)

        await model.goToToday()

        XCTAssertNil(CalendarDateFlash.scrollTarget(for: model.dateFlash), "Going to this month scrolls nothing")
    }

    private func makeModel(
        clock: CalendarDateFlashClock,
        haptics: DPHapticCenter = DPHapticCenter(),
        repository: CalendarRepositoryMock = CalendarRepositoryMock(),
        date: DateOnly? = nil,
        revealable: Bool = true
    ) -> CalendarViewModel {
        let model = CalendarViewModel(
            repository: repository,
            now: Self.date(2026, 8, 12),
            date: date,
            hapticCenter: haptics,
            dateFlashSleeper: { duration in await clock.sleep(duration) }
        )
        model.setDateSpotlightRevealable(revealable)
        return model
    }

    private func searchResult(on date: String) -> ScheduleSearchResultDTO {
        ScheduleSearchResultDTO(
            content: "Search result",
            startDateTime: LocalDateTimeValue(rawValue: "\(date)T09:00:00"),
            endDateTime: LocalDateTimeValue(rawValue: "\(date)T10:00:00"),
            visibility: .privateAccess,
            isTagged: false,
            author: "Tester"
        )
    }

    private func waitUntil(_ condition: @MainActor () async -> Bool) async {
        for _ in 0..<200 {
            if await condition() { return }
            await Task.yield()
        }
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        CalendarDateSupport.calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }
}

/// Holds each flash timer until the test lets the oldest one run out.
private actor CalendarDateFlashClock {
    private(set) var requested: [TimeInterval] = []
    private var waiters: [CheckedContinuation<Void, Never>] = []

    var pendingCount: Int { waiters.count }

    func sleep(_ duration: TimeInterval) async {
        requested.append(duration)
        await withCheckedContinuation { waiters.append($0) }
    }

    func advanceOldest() {
        guard !waiters.isEmpty else { return }
        waiters.removeFirst().resume()
    }
}
