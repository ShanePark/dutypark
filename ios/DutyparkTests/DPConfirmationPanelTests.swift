import SwiftUI
import Testing
import UIKit
@testable import Dutypark

@MainActor
struct DPConfirmationPanelTests {
    @Test
    func actionButtonsExpandAtTheButtonBoundary() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Components/DPConfirmationPanel.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        #expect(
            source.contains(
                ".buttonStyle(DPOutlineButtonStyle())\n        .frame(maxWidth: .infinity)"
            )
        )
        #expect(
            source.contains(
                ".buttonStyle(DPDestructiveButtonStyle())\n            .frame(maxWidth: .infinity)"
            )
        )
        #expect(
            source.contains(
                ".buttonStyle(DPPrimaryButtonStyle())\n            .frame(maxWidth: .infinity)"
            )
        )
    }

    @Test
    func buttonLabelsStayOnOneLineAndShrinkSlightly() throws {
        let source = try panelSource()

        #expect(source.contains(".lineLimit(2)") == false)
        #expect(source.components(separatedBy: ".lineLimit(1)").count - 1 == 2)
        #expect(source.components(separatedBy: ".minimumScaleFactor(0.8)").count - 1 == 2)
    }

    @Test
    func buttonsStackOnlyAtAccessibilityDynamicTypeSizes() throws {
        for size in DynamicTypeSize.allCases {
            #expect(
                DPConfirmationPanel.stacksActionButtons(at: size) == size.isAccessibilitySize,
                "\(size)"
            )
        }

        // The pair never falls back to a stack because a label is long.
        #expect(try panelSource().contains("ViewThatFits") == false)
    }

    @Test
    func longLabelsKeepTheHorizontalPairAtStandardSizes() {
        let pair = fittingSize(
            of: makePanel(confirmTitle: "Delete", cancelTitle: "Cancel"),
            proposedWidth: 1_000
        )
        let longLabels = fittingSize(
            of: makePanel(
                confirmTitle: "Permanently delete everything",
                cancelTitle: "Keep everything as it is"
            ),
            proposedWidth: 1_000
        )

        #expect(longLabels.height == pair.height)
    }

    @Test
    func accessibilitySizesStackTheButtons() {
        let standard = fittingSize(
            of: makePanel()
                .environment(\.dynamicTypeSize, .xxxLarge),
            proposedWidth: 1_000
        )
        let accessibility = fittingSize(
            of: makePanel()
                .environment(\.dynamicTypeSize, .accessibility1),
            proposedWidth: 1_000
        )

        #expect(accessibility.height > standard.height)
    }

    @Test
    func panelUsesTheCompactWebConfirmationWidth() {
        let size = fittingSize(
            of: makePanel(),
            proposedWidth: 1_000
        )

        #expect(size.width == DPConfirmationPanel.maximumWidth)
        #expect(size.width >= DPConfirmationPanel.minimumWidth)
    }

    @Test
    func panelRemainsBoundedWithAccessibilityText() {
        let size = fittingSize(
            of: makePanel()
                .environment(\.dynamicTypeSize, .accessibility3),
            proposedWidth: 1_000
        )

        #expect(size.width == DPConfirmationPanel.maximumWidth)
        #expect(size.height <= 600)
    }

    private func panelSource() throws -> String {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Components/DPConfirmationPanel.swift")
        return try String(contentsOf: sourceURL, encoding: .utf8)
    }

    private func makePanel(
        confirmTitle: String = "Delete",
        cancelTitle: String = "Cancel"
    ) -> some View {
        DPConfirmationPanel(
            title: "Delete pattern",
            message: "Deleting the pattern also removes future duties. This action cannot be undone.",
            confirmTitle: confirmTitle,
            cancelTitle: cancelTitle,
            isDestructive: true,
            maximumHeight: 600,
            cancel: {},
            confirm: {}
        )
    }

    private func fittingSize<V: View>(of view: V, proposedWidth: CGFloat) -> CGSize {
        UIHostingController(rootView: view).sizeThatFits(
            in: CGSize(width: proposedWidth, height: 1_000)
        )
    }
}
