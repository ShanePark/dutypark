import Foundation
import Testing

/// A4 button roles and styles for the shared button styles and the Calendar, Guest and
/// Report features: primary actions are accent blue, footer cancels are outlined, and a
/// disabled button dims as a whole in its own colour.
struct CalendarButtonRolesTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: root.appending(path: path), encoding: .utf8)
    }

    private static func section(of source: String, from start: String, to end: String) throws -> String {
        let lower = try #require(source.range(of: start))
        let upper = try #require(source.range(of: end, range: lower.upperBound..<source.endIndex))
        return String(source[lower.lowerBound..<upper.lowerBound])
    }

    @Test
    func everyButtonStyleDimsTheWholeButtonWhenDisabled() throws {
        let styles = try Self.source("Dutypark/Components/DPButtonStyles.swift")

        for (name, end) in [
            ("private struct DPSolidButtonStyle", "struct DPPrimaryButtonStyle"),
            ("struct DPSecondaryButtonStyle", "struct DPOutlineButtonStyle"),
            ("struct DPOutlineButtonStyle", "struct DPCardModifier"),
        ] {
            let style = try Self.section(of: styles, from: name, to: end)
            // The opacity follows the background (and border), so it covers the whole button.
            let background = try #require(style.range(of: ".background("))
            let opacity = try #require(style.range(of: ".opacity(isEnabled ? 1 : DPChrome.disabledOpacity)"))
            #expect(background.upperBound < opacity.lowerBound, "\(name)")
            #expect(!style.contains("foregroundStyle(isEnabled"), "\(name) must not dim only its label")
        }
    }

    @Test
    func ownedFeaturesUseNoSuccessOrSystemProminentButtons() throws {
        for path in [
            "Dutypark/Features/Calendar/CalendarView.swift",
            "Dutypark/Features/Guest/GuestPublicCalendarView.swift",
            "Dutypark/Features/Guest/GuestRootView.swift",
            "Dutypark/Features/Guest/GuestPolicyView.swift",
            "Dutypark/Features/Report/ReportSheet.swift",
            "Dutypark/Components/DPYearMonthPicker.swift",
        ] {
            let source = try Self.source(path)
            #expect(!source.contains("DPSuccessButtonStyle"), "\(path)")
            #expect(!source.contains(".borderedProminent"), "\(path)")
            #expect(!source.contains(".buttonStyle(.bordered)"), "\(path)")
        }
    }

    @Test
    func yearMonthPickerCurrentMonthIsAPrimaryButton() throws {
        let picker = try Self.source("Dutypark/Components/DPYearMonthPicker.swift")

        #expect(picker.contains(".buttonStyle(DPPrimaryButtonStyle())"))
    }

    @Test
    func dayDetailAddScheduleIsAPrimaryAction() throws {
        let footer = try Self.section(
            of: Self.source("Dutypark/Features/Calendar/CalendarView.swift"),
            from: "private var modalFooter: some View",
            to: "private func scheduleCard("
        )

        #expect(footer.contains(".buttonStyle(DPPrimaryButtonStyle())"))
    }

    @Test
    func footerCancelButtonsAreOutlined() throws {
        // Filled grey secondary stays valid in content, but not for footer cancels.
        let calendar = try Self.source("Dutypark/Features/Calendar/CalendarView.swift")
        let comparison = try Self.section(
            of: calendar,
            from: "private struct DutyComparisonView: View",
            to: "private struct CalendarMemberAvatar: View"
        )

        #expect(!comparison.contains("DPSecondaryButtonStyle"))
        #expect(!calendar.contains("DPSecondaryButtonStyle"))
    }
}
