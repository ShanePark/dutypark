import Foundation
import Testing
@testable import Dutypark

struct DPModalHeaderTests {
    @Test
    func idleHeaderShowsAnEnabledCloseButtonAndNoBackButton() {
        let state = DPModalHeaderControlState(
            hasBack: false,
            isBackDisabled: false,
            isCloseDisabled: false,
            isWorking: false
        )

        #expect(!state.showsBack)
        #expect(!state.showsProgress)
        #expect(state.isCloseEnabled)
    }

    @Test
    func backHandlerShowsTheBackButton() {
        let state = DPModalHeaderControlState(
            hasBack: true,
            isBackDisabled: false,
            isCloseDisabled: false,
            isWorking: false
        )

        #expect(state.showsBack)
        #expect(state.isBackEnabled)
    }

    @Test
    func disabledFlagsDisableTheirOwnControlOnly() {
        let closeDisabled = DPModalHeaderControlState(
            hasBack: true,
            isBackDisabled: false,
            isCloseDisabled: true,
            isWorking: false
        )
        let backDisabled = DPModalHeaderControlState(
            hasBack: true,
            isBackDisabled: true,
            isCloseDisabled: false,
            isWorking: false
        )

        #expect(!closeDisabled.isCloseEnabled)
        #expect(closeDisabled.isBackEnabled)
        #expect(backDisabled.isCloseEnabled)
        #expect(!backDisabled.isBackEnabled)
    }

    @Test
    func workingReplacesCloseWithProgressAndLocksNavigation() {
        let state = DPModalHeaderControlState(
            hasBack: true,
            isBackDisabled: false,
            isCloseDisabled: false,
            isWorking: true
        )

        #expect(state.showsProgress)
        #expect(!state.isCloseEnabled)
        #expect(state.showsBack)
        #expect(!state.isBackEnabled)
    }

    /// A subtitle reads as part of the title: it sits a few points under it, in the column
    /// beside the close button, rather than under the whole 44pt control row.
    @Test @MainActor
    func accessorySitsUnderTheTitleBesideTheControls() throws {
        #expect(DPModalHeaderLayout.titleAccessorySpacing == DPSpacing.extraSmall)

        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appending(path: "Dutypark/Components/DPModalHeader.swift"),
            encoding: .utf8
        )
        let bodyStart = try #require(source.range(of: "var body: some View"))
        let bodyEnd = try #require(source.range(of: "private var backButton: some View"))
        let body = String(source[bodyStart.lowerBound..<bodyEnd.lowerBound])
        let column = try #require(body.range(of: "VStack(alignment: .leading, spacing: DPModalHeaderLayout.titleAccessorySpacing)"))
        let accessory = try #require(body.range(of: "if hasAccessory {"))
        let close = try #require(body.range(of: "trailingControl"))
        #expect(column.lowerBound < accessory.lowerBound)
        #expect(accessory.lowerBound < close.lowerBound, "The accessory shares the title's column")
    }
}
