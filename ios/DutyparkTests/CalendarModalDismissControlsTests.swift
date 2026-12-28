import Foundation
import Testing

/// Modal dismiss rules for the Calendar, Guest and Report modals: each uses the shared
/// `DPModalHeader`; read-only modals dismiss only through its X; form and picker footers
/// offer 취소 rather than 닫기; the nested schedule editor has `<` back and an X that closes
/// the whole Day detail modal.
struct CalendarModalDismissControlsTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: root.appending(path: path), encoding: .utf8)
    }

    private static func calendar() throws -> String {
        try source("Dutypark/Features/Calendar/CalendarView.swift")
    }

    private static func section(of source: String, from start: String, to end: String) throws -> String {
        let lower = try #require(source.range(of: start))
        let upper = try #require(source.range(of: end, range: lower.upperBound..<source.endIndex))
        return String(source[lower.lowerBound..<upper.lowerBound])
    }

    @Test
    func calendarModalsNoLongerOfferAFooterClose() throws {
        let calendar = try Self.calendar()

        #expect(!calendar.contains(#"CalendarLocalization.text("calendar.close")"#))
    }

    @Test
    func dDayDetailShowsAFooterOnlyForManagementActions() throws {
        let modal = try Self.section(
            of: Self.calendar(),
            from: "private struct DDayDetailModal: View",
            to: "/// One row of the flat D-Day list"
        )
        let body = try Self.section(of: modal, from: "var body: some View", to: "private var header: some View")
        let footer = try Self.section(
            of: modal,
            from: "private var footerActions: some View",
            to: "private func detailField("
        )

        #expect(modal.contains("DPModalHeader("))
        #expect(!modal.contains("xmark"))
        #expect(body.contains("if canManage {"))
        #expect(body.components(separatedBy: "footer:").count == 2, "only the managing branch has a footer")
        #expect(footer.contains("calendar.dday.edit.action"))
        #expect(footer.contains("calendar.delete"))
        #expect(!footer.contains("dismiss"))
    }

    @Test
    func monthPickerHeaderClosesAndFooterCancels() throws {
        let picker = try String(
            contentsOf: Self.root.appending(path: "Dutypark/Components/DPMonthPickerModal.swift"),
            encoding: .utf8
        )
        let footer = try Self.section(of: picker, from: "private var footerActions: some View", to: "private func guardedDismiss()")
        let calendar = try Self.calendar()

        #expect(!calendar.contains("private struct YearMonthPickerView"))
        #expect(calendar.contains("DPMonthPickerModal("))
        #expect(calendar.contains(#"cancel: CalendarLocalization.text("calendar.cancel")"#))
        #expect(calendar.contains(#"currentMonth: CalendarLocalization.text("calendar.month.current")"#))
        #expect(picker.contains("DPModalHeader("))
        #expect(picker.contains("onClose: guardedDismiss"))
        #expect(!picker.contains("xmark"))
        #expect(footer.contains("Button(action: guardedDismiss)"))
        #expect(footer.contains("labels.cancel"))
        #expect(footer.contains("labels.currentMonth"))
    }

    @Test
    func dutyComparisonUsesTheSharedHeaderAndKeepsCancel() throws {
        let comparison = try Self.section(
            of: Self.calendar(),
            from: "private struct DutyComparisonView: View",
            to: "private struct CalendarMemberAvatar: View"
        )

        #expect(comparison.contains("DPModalHeader(isCloseDisabled: isApplying, onClose: dismiss)"))
        #expect(!comparison.contains("xmark"))
        #expect(comparison.contains(#"CalendarLocalization.text("calendar.cancel")"#))
    }

    @Test
    func readOnlyDayDetailHasNoFooterAndDutyChipsSitInTheHeaderAccessory() throws {
        let day = try Self.section(
            of: Self.calendar(),
            from: "private struct DayDetailView: View",
            to: "private struct ScheduleEditorView<Header: View>: View"
        )
        let header = try Self.section(of: day, from: "private func modalHeader(", to: "private var modalModeBadge: some View")
        let footer = try Self.section(of: day, from: "private var modalFooter: some View", to: "private func scheduleCard(")

        #expect(header.contains("DPModalHeader("))
        #expect(header.contains("onBack: onBack"))
        #expect(header.contains("isCloseDisabled: !dayModalCanRequestDismissal"))
        #expect(header.contains("modalModeBadge"))
        #expect(header.contains("} accessory: {"))
        #expect(header.contains("model.visibleDutyTypes"))
        #expect(!day.contains("xmark"))
        #expect(day.contains("} else if model.canEdit {"))
        #expect(footer.contains("calendar.schedule.add"))
        #expect(!footer.contains("dismiss"))
    }

    @Test
    func nestedScheduleEditorGoesBackWithChevronAndClosesTheModalWithX() throws {
        let calendar = try Self.calendar()
        let day = try Self.section(
            of: calendar,
            from: "private struct DayDetailView: View",
            to: "private struct ScheduleEditorView<Header: View>: View"
        )
        let editor = try Self.section(
            of: calendar,
            from: "private struct ScheduleEditorView<Header: View>: View",
            to: "private var editorForm: some View"
        )
        let actions = try Self.section(
            of: calendar,
            from: "private var editorActions: some View",
            to: "private var scheduleDateSection: some View"
        )
        let dismissal = try Self.section(
            of: calendar,
            from: "private func requestDismissal(_ exit: ScheduleEditorExit)",
            to: "private var isDirty: Bool"
        )

        #expect(day.contains("onCancel: closeEditor"))
        #expect(day.contains("onClose: dismiss"))
        #expect(day.contains("modalHeader(date: startDay, onBack: actions.back, onClose: actions.close)"))
        #expect(editor.contains("header(startDay, ScheduleEditorHeaderActions("))
        #expect(day.contains("modalHeader(date: day.cell.date, onClose: requestDismissal)"))
        #expect(day.contains("DatePickerGridLogic.fieldLabel(date, locale: CalendarLocalization.selectedLocale)"))
        #expect(editor.contains("back: { requestDismissal(.returnToList) }"))
        #expect(editor.contains("close: { requestDismissal(.closeModal) }"))
        #expect(editor.contains("discardAndExit(pendingExit)"), "the discard confirmation keeps the chosen exit")
        #expect(actions.contains("requestDismissal(.returnToList)"))
        #expect(actions.contains(#"CalendarLocalization.text("calendar.cancel")"#))
        #expect(actions.contains(#"CalendarLocalization.text("calendar.save")"#))
        #expect(dismissal.contains("if isDirty {"), "both exits keep the discard check")
        #expect(dismissal.contains("case .returnToList: onCancel()"))
        #expect(dismissal.contains("case .closeModal: onClose()"))
    }

    /// The D-Day editor nested in the D-Day detail follows the nested schedule editor:
    /// `<` and the footer cancel go back to the detail, the X closes the whole modal, and
    /// both keep the discard check. A new D-Day's editor stands alone and has no `<`.
    @Test
    func dDayEditorGoesBackWithChevronAndClosesTheModalWithX() throws {
        let calendar = try Self.calendar()
        let modal = try Self.section(
            of: calendar,
            from: "private struct DDayModalView: View",
            to: "private struct DDayDetailModal: View"
        )
        let editor = try Self.section(
            of: calendar,
            from: "private struct DDayEditorView: View",
            to: "private var dayBinding: Binding<DateOnly>"
        )
        let footer = try Self.section(
            of: calendar,
            from: "private var footerButtons: some View {\n        HStack(spacing: DPSpacing.small) {\n            Button {\n                requestExit(.back)",
            to: "Button(action: save)"
        )
        let exits = try Self.section(
            of: calendar,
            from: "private func requestExit(_ exit: Exit)",
            to: "private func save()"
        )

        #expect(modal.contains("onCancel: { route = .detail }"))
        #expect(editor.contains("DPModalHeader("))
        #expect(editor.contains("onBack: onCancel == nil ? nil : { requestExit(.back) }"))
        #expect(editor.contains("onClose: { requestExit(.close) }"))
        #expect(editor.contains(".onChange(of: dismissRequest) { _, _ in requestExit(.back) }"))
        #expect(!editor.contains("xmark"))
        #expect(footer.contains(#"CalendarLocalization.text("calendar.cancel")"#))
        #expect(exits.contains("pendingExit = exit"), "both exits keep the discard check")
        #expect(exits.contains("case .back: if let onCancel { onCancel() } else { dismiss() }"))
        #expect(exits.contains("case .close: dismiss()"))
    }

    @Test
    func scheduleSearchUsesTheSharedHeader() throws {
        let search = try Self.section(
            of: Self.calendar(),
            from: "private struct ScheduleSearchView: View",
            to: "private struct DDayModalView: View"
        )

        #expect(search.contains("DPModalHeader(isCloseDisabled: isWorking, onClose: guardedDismiss)"))
        #expect(!search.contains(#"systemName: "xmark")"#))
    }

    @Test
    func guestDayDetailIsReadOnlyWithHeaderCloseOnly() throws {
        let guest = try Self.source("Dutypark/Features/Guest/GuestPublicCalendarView.swift")
        let detail = try Self.section(
            of: guest,
            from: "private struct GuestCalendarDayDetailView: View",
            to: "private func scheduleCard("
        )

        #expect(detail.contains("DPModalHeader(Text(verbatim: formattedDate), onClose: dismiss)"))
        #expect(!detail.contains("footer:"))
        #expect(!detail.contains("xmark"))
    }

    @Test
    func reportSheetUsesTheSharedHeader() throws {
        let report = try Self.source("Dutypark/Features/Report/ReportSheet.swift")
        let header = try Self.section(of: report, from: "private var header: some View", to: "private var form: some View")

        #expect(header.contains("DPModalHeader("))
        #expect(header.contains("isCloseDisabled: model.isSubmitting"))
        #expect(!header.contains("xmark"))
    }
}
