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

    // MARK: Release note footer

    /// A narrow footer squeezed "PR #449" onto two lines; the link keeps its label on one.
    @Test
    func releaseNotePRLinkNeverWraps() throws {
        let url = try #require(URL(string: "https://github.com/example/pull/449"))
        func height(width: CGFloat) -> CGFloat {
            UIHostingController(rootView: PublicReleaseNotePRLink(url: url, text: "PR #449"))
                .sizeThatFits(in: CGSize(width: width, height: 1_000)).height
        }

        #expect(height(width: 24) == height(width: 1_000))
    }

    /// The areas list takes a line of its own under the date, category and PR link, so a
    /// long list wraps across the card's width instead of squeezing into the gap between them.
    @Test
    func releaseNoteAreasSitOnTheirOwnLine() {
        func height(areas: [String]) -> CGFloat {
            let note = PublicReleaseNote(
                id: "2026.11.28.05",
                version: "2026.11.28.05",
                date: "2026-11-28",
                pr: 449,
                url: "https://github.com/example/pull/449",
                category: "improvement",
                areas: areas,
                title: "Title",
                summary: "Summary",
                changes: []
            )
            let labels = PublicReleaseNoteLabels(
                title: "Release notes",
                count: "{count} release notes",
                loadMore: "Load more",
                latest: "Latest",
                pr: "PR #{number}",
                areas: "Areas",
                categoryLabels: ["improvement": "Improvement"],
                areaLabels: ["calendar": "Calendar"]
            )
            return UIHostingController(rootView: PublicReleaseNoteFooter(note: note, labels: labels))
                .sizeThatFits(in: CGSize(width: 311, height: 1_000)).height
        }

        #expect(height(areas: ["calendar"]) > height(areas: []))
    }

    // MARK: Navigation titles

    /// "친구 관리" fitted between the back button and the two bar buttons, so UIKit centred
    /// it, while "Manage friends" did not and fell back to a leading title.
    @Test
    func friendsTitleStaysCentredBesideItsBarButtons() throws {
        let social = try Self.source("Dutypark/Features/Social/SocialView.swift")
        let start = try #require(social.range(of: "private var headerActions"))
        let end = try #require(social.range(of: "private var requestsPanel", range: start.upperBound..<social.endIndex))
        let actions = social[start.lowerBound..<end.lowerBound]

        #expect(social.contains(".dpCenteredNavigationTitle(social(\"social.title\"))"))
        #expect(!social.contains(".navigationTitle("))
        // The bar item already supplies the 44pt target; a frame inside it pads the item twice.
        #expect(!actions.contains(".frame(minWidth"))
        #expect(actions.contains("DPHelpButton(label: social(\"social.help.open\"), inNavigationBar: true)"))
    }

    /// The guest calendar's title is a member's name of up to 20 characters. The centred
    /// title's width cap truncated a long name, so it keeps the system title, which shows
    /// the whole name beside the back button.
    @Test
    func guestCalendarTitleShowsTheWholeMemberName() throws {
        let guest = try Self.source("Dutypark/Features/Guest/GuestPublicCalendarView.swift")
        #expect(!guest.contains(".dpCenteredNavigationTitle("))
        #expect(guest.contains(".navigationTitle(model.member?.name"))
        #expect(guest.contains(".navigationBarTitleDisplayMode(.inline)"))
    }

    @Test
    func navigationTitleShrinksToTheCentredWidthOnOneLine() {
        func size(_ title: String) -> CGSize {
            UIHostingController(rootView: DPNavigationTitle(title: title))
                .sizeThatFits(in: CGSize(width: 375, height: 200))
        }
        let long = size("Manage friends")

        #expect(long.width <= DPNavigationTitleChrome.maximumWidth)
        // Shrunk to fit rather than wrapped onto a second line.
        #expect(long.height <= size("Friends").height)
    }

    // MARK: Multi-line placeholders

    /// A `TextEditor` placeholder in the muted text colour read as entered text next to the
    /// lighter `TextField` prompts.
    @Test
    func textPlaceholderMatchesTheTextFieldPromptInBothThemes() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            #expect(
                Self.components(UIColor(DPColor.textPlaceholder).resolvedColor(with: traits))
                    == Self.components(UIColor.placeholderText.resolvedColor(with: traits)),
                "style \(style.rawValue)"
            )
        }
    }

    @Test
    func textEditorPlaceholdersUseThePlaceholderColour() throws {
        let paths = [
            "Dutypark/Features/Todo/TodoView.swift",
            "Dutypark/Features/Team/TeamView.swift",
            "Dutypark/Features/Support/SupportView.swift",
            "Dutypark/Features/Report/ReportSheet.swift",
        ]
        for path in paths {
            let source = try Self.source(path)
            var editors = 0
            var searchStart = source.startIndex
            while let editor = source.range(of: "TextEditor(", range: searchStart..<source.endIndex) {
                let end = try #require(
                    source.range(of: ".allowsHitTesting(false)", range: editor.upperBound..<source.endIndex),
                    "\(path) has a TextEditor without an overlaid placeholder"
                )
                let block = source[editor.lowerBound..<end.upperBound]
                #expect(block.contains("DPColor.textPlaceholder"), "\(path)")
                #expect(!block.contains("DPColor.textMuted"), "\(path)")
                editors += 1
                searchStart = end.upperBound
            }
            #expect(editors > 0, "\(path)")
        }
    }

    // MARK: Helpers

    private static func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appending(path: path), encoding: .utf8)
    }

    private static func components(_ color: UIColor) -> [CGFloat] {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return [red, green, blue, alpha].map { ($0 * 255).rounded() }
    }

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
