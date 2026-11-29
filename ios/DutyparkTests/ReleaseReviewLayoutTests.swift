import SwiftUI
import Testing
import UIKit
@testable import Dutypark

/// Layout and colour guards from the release review: each one pins a defect seen on screen.
@MainActor
struct ReleaseReviewLayoutTests {
    // MARK: Team shifts

    /// Like the web, a duty with nobody on it draws no card, so no empty band sits under
    /// its header.
    @Test
    func teamShiftListShowsOnlyDutiesWithMembers() {
        let off = DutyTypeDTO(id: 1, teamId: 7, name: "OFF", position: 0, color: "#F2B6BE", hidden: false)
        let day = DutyTypeDTO(id: 2, teamId: 7, name: "Day", position: 1, color: "#9FDCE0", hidden: false)
        let member = MemberPreviewDTO(
            id: 3, name: "Park", teamId: 7, team: "Ops", hasProfilePhoto: false, profilePhotoVersion: 0
        )
        let shifts = [
            DutyByShiftDTO(dutyType: off, members: []),
            DutyByShiftDTO(dutyType: day, members: [member]),
        ]

        #expect(TeamShiftListPolicy.visibleShifts(shifts) == [DutyByShiftDTO(dutyType: day, members: [member])])
        #expect(TeamShiftListPolicy.visibleShifts([DutyByShiftDTO(dutyType: off, members: [])]).isEmpty)
    }

    // MARK: To-do assignee pills

    /// Selecting a pill must not widen it: a wider pill re-flows the rows and moves the
    /// other pills out from under the finger.
    @Test
    func assigneePillKeepsItsWidthWhenSelected() {
        let candidate = TodoAssigneeCandidate(id: 11, name: "이동현")
        func width(selected: Bool) -> CGFloat {
            let picker = TodoAssigneePicker(
                candidates: [candidate],
                selectedIDs: selected ? [candidate.id] : [],
                accountID: nil,
                disabled: false,
                onToggle: { _, _ in }
            )
            return UIHostingController(rootView: picker.fixedSize())
                .sizeThatFits(in: CGSize(width: 320, height: 1_000)).width
        }

        #expect(width(selected: false) == width(selected: true))
    }

    /// The pills keep a 44pt touch target around a shorter capsule, so the flow adds no
    /// spacing of its own between rows; the target's slack alone separates them.
    @Test
    func wrappedAssigneeRowsSitOnlyTheTouchSlackApart() {
        let candidates = (1...12).map { TodoAssigneeCandidate(id: MemberID($0), name: "이름\($0)") }
        let picker = TodoAssigneePicker(
            candidates: candidates,
            selectedIDs: [],
            accountID: nil,
            disabled: false,
            onToggle: { _, _ in }
        )
        let height = UIHostingController(rootView: picker)
            .sizeThatFits(in: CGSize(width: 300, height: 2_000)).height
        let rows = (height / DPSize.minimumTouchTarget).rounded()

        #expect(rows >= 2)
        #expect(height == rows * DPSize.minimumTouchTarget)
    }

    // MARK: Contrast

    @Test
    func ddayTodayChipTextClearsAAInBothThemes() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let ratio = Self.contrastRatio(
                DDayQuickDateChipStyle.todayForeground(for: Self.colorScheme(style)),
                on: DDayQuickDateChipStyle.todayBackground,
                style: style
            )
            #expect(ratio >= 4.5, "style \(style.rawValue): \(ratio):1")
        }
    }

    @Test
    func overdueDueDatePillTextClearsAAInDarkMode() {
        let ratio = Self.contrastRatio(
            TodoDueDatePillStyle.foreground(isOverdue: true, colorScheme: .dark),
            on: TodoDueDatePillStyle.background(isOverdue: true),
            style: .dark
        )
        #expect(ratio >= 4.5, "\(ratio):1")
        // Light mode keeps the web's danger text, unchanged by this fix.
        #expect(TodoDueDatePillStyle.foreground(isOverdue: true, colorScheme: .light) == DPColor.danger)
        #expect(TodoDueDatePillStyle.foreground(isOverdue: false, colorScheme: .dark) == DPColor.textSecondary)
    }

    // MARK: Helpers

    private static func colorScheme(_ style: UIUserInterfaceStyle) -> ColorScheme {
        style == .dark ? .dark : .light
    }

    private static func contrastRatio(_ foreground: Color, on background: Color, style: UIUserInterfaceStyle) -> Double {
        let traits = UITraitCollection(userInterfaceStyle: style)
        let first = luminance(of: UIColor(foreground).resolvedColor(with: traits))
        let second = luminance(of: UIColor(background).resolvedColor(with: traits))
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    private static func luminance(of color: UIColor) -> Double {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: nil)
        func linear(_ channel: CGFloat) -> Double {
            let value = Double(channel)
            return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}
