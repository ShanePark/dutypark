import SwiftUI
import Testing
import UIKit
@testable import Dutypark

@MainActor
struct DPDestructiveOutlineButtonStyleTests {
    @Test
    func theOutlineMeetsTheMinimumTouchTarget() {
        for view in [
            AnyView(Button("I") {}.buttonStyle(DPDestructiveOutlineButtonStyle())),
            AnyView(Button {} label: { Image(systemName: "trash") }.buttonStyle(DPDestructiveOutlineButtonStyle()))
        ] {
            let size = UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 320, height: 1_000))
            #expect(size.width >= DPSize.minimumTouchTarget)
            #expect(size.height >= DPSize.minimumTouchTarget)
        }
    }

    @Test
    func theOutlineKeepsTheDestructiveWarningAndTheDangerColours() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appending(path: "Dutypark/Components/DPDestructiveOutlineButtonStyle.swift"),
            encoding: .utf8
        )

        #expect(source.contains("DPButtonFeedback.feedback(for: .destructive)"))
        #expect(source.contains(".foregroundStyle(DPColor.danger)"))
        #expect(source.contains(".stroke(DPColor.dangerBorder"))
        // A red fill is reserved for the final, confirming action.
        #expect(source.contains(".fill(DPColor.danger)") == false)
    }
}
