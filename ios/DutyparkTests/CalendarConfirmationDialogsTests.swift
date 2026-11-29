import Foundation
import Testing

/// A3 confirmation rules for the Calendar, Guest and Report features: every two-choice
/// confirmation goes through the shared `dpConfirmation` panel, single-OK notices stay
/// native, and the copy names the target with a short confirm verb.
struct CalendarConfirmationDialogsTests {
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

    private static func localized(_ key: String, locale: String) throws -> String {
        let url = try #require(Bundle.main.url(forResource: locale, withExtension: "lproj"))
        let bundle = try #require(Bundle(url: url))
        return bundle.localizedString(forKey: key, value: nil, table: "Calendar")
    }

    @Test
    func handRolledConfirmationPanelsAreGone() throws {
        let calendar = try Self.calendar()

        #expect(!calendar.contains("CalendarDestructiveConfirmationModal"))
        #expect(!calendar.contains("DDayDeleteConfirmationModal"))
        #expect(!calendar.contains("case confirmDelete"))
        // The block confirmation used to repeat the overlay scaffold by hand.
        #expect(!calendar.contains("maximumContentWidth: DPConfirmationPanel.maximumWidth"))
    }

    @Test
    func everyCalendarConfirmationUsesTheSharedPresentation() throws {
        let calendar = try Self.calendar()

        // Block, schedule delete/untag, schedule discard, D-Day delete, D-Day discard.
        #expect(calendar.components(separatedBy: ".dpConfirmation(").count - 1 == 5)
        #expect(!calendar.contains(#".alert(\#n            CalendarLocalization.text("calendar.discard.title")"#))
        #expect(!calendar.contains(#"Button(CalendarLocalization.text("calendar.discard.action")"#))
    }

    @Test
    func scheduleDestructiveConfirmationKeepsTheSpinnerAndDismissalGuard() throws {
        let day = try Self.section(
            of: Self.calendar(),
            from: "private struct DayDetailView: View",
            to: "private struct ScheduleEditorView<Header: View>: View"
        )

        #expect(day.contains("item: $destructiveAction"))
        #expect(day.contains("isWorking: isPerformingDestructiveAction"))
        #expect(day.contains("canDismiss: !isPerformingDestructiveAction"))
        #expect(day.contains("isDestructive: true"))
        // A failure is raised after the panel leaves, so the error alert has a presenter.
        #expect(day.contains("deferredDestructiveErrorMessage"))
    }

    @Test
    func scheduleEditorDiscardStillExitsToTheChosenDestination() throws {
        let editor = try Self.section(
            of: Self.calendar(),
            from: "private struct ScheduleEditorView<Header: View>: View",
            to: "private var editorForm: some View"
        )

        #expect(editor.contains("isPresented: $showsDiscardConfirmation"))
        #expect(editor.contains("discardAndExit(pendingExit)"))
        #expect(editor.contains("copy: CalendarDiscardConfirmation.copy"))
        // The AI consent prompt has three choices, so it stays a native alert.
        #expect(editor.contains(#"CalendarLocalization.text("calendar.aiConsent.prompt.title")"#))
    }

    @Test
    func dDayDeleteConfirmationClosesTheModalOnlyAfterSuccess() throws {
        let modal = try Self.section(
            of: Self.calendar(),
            from: "private struct DDayModalView: View",
            to: "private struct DDayDetailModal: View"
        )

        #expect(modal.contains("isPresented: $isConfirmingDelete"))
        #expect(modal.contains("isWorking: isDeleting"))
        #expect(modal.contains("canDismiss: !isDeleting"))
        #expect(modal.contains("CalendarDDayDeleteSuccessDismissalPolicy.prepareForDismiss("))
        #expect(modal.contains("deferredDeleteErrorMessage"))
    }

    @Test
    func dDayEditorDiscardUsesTheSharedPanel() throws {
        let editor = try Self.section(
            of: Self.calendar(),
            from: "private struct DDayEditorView: View",
            to: "private var dayBinding: Binding<DateOnly>"
        )

        #expect(editor.contains("isPresented: $showsDiscardConfirmation"))
        #expect(editor.contains("performExit(pendingExit)"), "the discard confirmation keeps the chosen exit")
    }

    @Test
    func singleOKNoticesStayNative() throws {
        let calendar = try Self.calendar()
        let report = try Self.source("Dutypark/Features/Report/ReportSheet.swift")

        #expect(calendar.contains(#".alert(CalendarLocalization.text("calendar.duty.excel.title")"#))
        #expect(report.contains(#"ReportLocalization.text("report.success.title")"#))
        // A5: a failed report is told inline above the footer, not in an alert.
        #expect(report.contains("DPInlineErrorMessage(errorMessage)"))
        #expect(report.contains(#"ReportLocalization.text("report.error.title")"#) == false)
    }

    @Test
    func confirmationCopyNamesTheTargetWithAShortVerb() throws {
        let expected: [(key: String, ko: String, en: String)] = [
            ("calendar.schedule.delete.confirm.title", "일정을 삭제할까요?", "Delete schedule?"),
            ("calendar.schedule.untag.confirm.title", "내 태그를 해제할까요?", "Remove your tag?"),
            ("calendar.schedule.untag.confirm.action", "해제", "Remove"),
            ("calendar.dday.delete.confirm.title", "D-Day를 삭제할까요?", "Delete D-Day?"),
            ("calendar.discard.title", "변경 사항을 버릴까요?", "Discard changes?"),
            ("calendar.discard.action", "버리기", "Discard"),
            ("calendar.block.confirm.title", "이 사용자를 차단할까요?", "Block this user?"),
            ("calendar.block.confirm.action", "차단", "Block"),
            ("calendar.delete", "삭제", "Delete"),
            ("calendar.cancel", "취소", "Cancel"),
        ]

        for entry in expected {
            #expect(try Self.localized(entry.key, locale: "ko") == entry.ko, "\(entry.key) ko")
            #expect(try Self.localized(entry.key, locale: "en") == entry.en, "\(entry.key) en")
        }
    }

    /// A confirmation names its target in straight double quotes (U+0022), the style the
    /// other features match, rather than curly or corner quotes.
    @Test(arguments: [
        "calendar.schedule.delete.confirm.message",
        "calendar.schedule.untag.confirm.message",
        "calendar.dday.delete.confirm.message"
    ])
    func confirmationsQuoteTheNameWithStraightDoubleQuotes(key: String) throws {
        for locale in ["ko", "en"] {
            let message = try Self.localized(key, locale: locale)
            #expect(message.contains("\u{22}%@\u{22}"), "\(key) \(locale)")
            #expect(message.rangeOfCharacter(from: CharacterSet(charactersIn: "\u{201C}\u{201D}\u{2018}\u{2019}\u{300C}\u{300D}")) == nil)
        }
    }

    /// The shared copy style in docs/design/shared-i18n.md ("Copy style"): every locale keeps
    /// straight quotes and the single-character ellipsis; Korean also asks with `~할까요?`,
    /// spaces `해 주세요` and follows the standard spacing.
    @Test(arguments: [
        "Dutypark/Features/Calendar/Calendar.xcstrings",
        "Dutypark/Features/Guest/Guest.xcstrings",
        "Dutypark/Features/Report/Report.xcstrings"
    ])
    func catalogFollowsTheSharedCopyStyle(path: String) throws {
        let catalog = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: Self.root.appending(path: path))) as? [String: Any]
        )
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        func values(_ localization: Any?) -> [String] {
            guard let localization = localization as? [String: Any] else { return [] }
            if let unit = localization["stringUnit"] as? [String: Any], let value = unit["value"] as? String {
                return [value]
            }
            let variations = localization["variations"] as? [String: Any] ?? [:]
            return variations.values.flatMap { ($0 as? [String: Any] ?? [:]).values.flatMap { values($0) } }
        }
        let shared = ["...", "\u{201C}", "\u{201D}", "\u{2018}", "\u{2019}", "[%"]
        let koreanOnly = ["하시겠습니까", "할일", "진행중", "이번달", "전체공개", "변경사항"]
        for (key, entry) in strings {
            let localizations = entry["localizations"] as? [String: Any] ?? [:]
            for value in values(localizations["ko"]) {
                for banned in shared + koreanOnly {
                    #expect(!value.contains(banned), "\(key) ko: \(value)")
                }
                // `주세요` is an auxiliary verb and stands apart: `확인해 주세요`, `알려 주세요`.
                #expect(value.range(of: "[가-힣]주세요", options: .regularExpression) == nil, "\(key) ko: \(value)")
            }
            for value in values(localizations["en"]) {
                for banned in shared {
                    #expect(!value.contains(banned), "\(key) en: \(value)")
                }
            }
        }
    }
}
