import Foundation
import Testing
@testable import Dutypark

/// One modal month picker for the personal, team and guest calendars.
@MainActor
struct DPMonthPickerModalTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: root.appending(path: path), encoding: .utf8)
    }

    private static func labels() -> DPMonthPickerModal.Labels {
        DPMonthPickerModal.Labels(
            title: "Choose month",
            cancel: "Cancel",
            currentMonth: "This month",
            month: { "M\($0)" }
        )
    }

    @Test
    func keepsTheSelectionAndCapsThePanelHeight() {
        let modal = DPMonthPickerModal(
            selectedYear: 2026,
            selectedMonth: 4,
            availableHeight: 800,
            labels: Self.labels(),
            identifierPrefix: "test.monthPicker",
            onSelect: { _, _ in },
            onCurrentMonth: {},
            dismiss: {}
        )

        #expect(modal.selectedYear == 2026)
        #expect(modal.selectedMonth == 4)
        #expect(DPMonthPickerModal.maximumPanelHeightRatio == 0.9)
        #expect(modal.labels.month(8) == "M8")
    }

    @Test
    func usesTheSharedHeaderAndCancelThisMonthFooter() throws {
        let modal = try Self.source("Dutypark/Components/DPMonthPickerModal.swift")

        #expect(modal.contains("DPModalHeader("))
        #expect(modal.contains(".buttonStyle(DPOutlineButtonStyle())"))
        #expect(modal.contains(".buttonStyle(DPPrimaryButtonStyle())"))
        #expect(modal.contains("if isSelecting { ProgressView()"))
        #expect(modal.contains("DPDateFieldMenu.year("))
        #expect(!modal.contains("yearStep("))
        #expect(!modal.contains("chevron.left"))
        #expect(!modal.contains("chevron.right"))
        #expect(modal.contains("guard !isSelecting, pickerYear != year else { return }"))
        for suffix in ["year", "cancel", "current"] {
            #expect(modal.contains("\"\\(identifierPrefix).\(suffix)\""), "\(suffix)")
        }
        #expect(modal.contains("\"\\(identifierPrefix).month.\\(month)\""))
        // The month grid is silent; the host's committed change owns that feedback.
        #expect(modal.components(separatedBy: "DPHapticCenter.shared.emit(").count == 2)
        #expect(modal.contains("emit(.selection)"))
    }

    @Test
    func calendarAndGuestPresentTheSharedModalInAnOverlay() throws {
        let calendar = try Self.source("Dutypark/Features/Calendar/CalendarView.swift")
        let guest = try Self.source("Dutypark/Features/Guest/GuestPublicCalendarView.swift")

        for (name, host, prefix) in [
            ("calendar", calendar, "calendar.monthPicker"),
            ("guest", guest, "guest.calendar.monthPicker"),
        ] {
            #expect(host.contains("DPMonthPickerModal("), "\(name)")
            #expect(host.contains("identifierPrefix: \"\(prefix)\""), "\(name)")
            #expect(host.contains("onCurrentMonth: { await model.goToToday(emitFeedback: false) }"), "\(name)")
        }
        #expect(!calendar.contains("YearMonthPickerView"))
        #expect(!guest.contains(".sheet(isPresented: $showsMonthPicker)"))
        #expect(guest.contains(".fullScreenCover(isPresented: $showsMonthPicker)"))
        #expect(guest.contains(#"cancel: GuestLocalization.text("guest.cancel")"#))
    }

    @Test
    func guestCancelCopyIsLocalized() throws {
        for (locale, expected) in [("en", "Cancel"), ("ko", "취소")] {
            let url = try #require(Bundle.main.url(forResource: locale, withExtension: "lproj"))
            let bundle = try #require(Bundle(url: url))
            #expect(bundle.localizedString(forKey: "guest.cancel", value: nil, table: "Guest") == expected)
        }
    }
}
