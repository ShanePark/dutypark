import SwiftUI
import Testing
import UIKit
@testable import Dutypark

@MainActor
struct DPInlineErrorMessageTests {
    private func source() throws -> String {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Components/DPInlineErrorMessage.swift")
        return try String(contentsOf: sourceURL, encoding: .utf8)
    }

    @Test
    func keepsTheMessageAndUsesTheDangerIcon() {
        let view = DPInlineErrorMessage("Could not save.")

        #expect(view.message == "Could not save.")
        #expect(DPInlineErrorMessage.systemImage == "exclamationmark.circle.fill")
    }

    @Test
    func usesDangerSupportingTextLeadingAlignedAndAnnounced() throws {
        let source = try source()

        #expect(source.contains(".font(DPTypography.supporting)"))
        #expect(source.contains(".foregroundStyle(DPColor.danger)"))
        #expect(source.contains(".frame(maxWidth: .infinity, alignment: .leading)"))
        #expect(source.contains("AccessibilityNotification.Announcement("))
        #expect(source.contains(".lineLimit(") == false)
    }

    @Test
    func longMessagesWrapInsteadOfWidening() {
        let short = fittingSize(of: DPInlineErrorMessage("Error"), width: 280)
        let long = fittingSize(
            of: DPInlineErrorMessage(
                "The schedule could not be saved because the network connection was lost. Try again."
            ),
            width: 280
        )

        #expect(long.width <= 280)
        #expect(long.height > short.height)
    }

    private func fittingSize<V: View>(of view: V, width: CGFloat) -> CGSize {
        UIHostingController(rootView: view.frame(width: width)).sizeThatFits(
            in: CGSize(width: width, height: 1_000)
        )
    }
}
