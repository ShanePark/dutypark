import Foundation
import Testing

struct TodoBoardColumnHeightTests {
    @Test
    func mobileBoardColumnsTakeTheMeasuredBoardHeight() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appending(path: "Dutypark/Features/Todo/TodoView.swift"),
            encoding: .utf8
        )
        let boardStart = try #require(source.range(of: "let columnWidth = TodoBoardLayout.mobileColumnWidth(in: proxy.size.width)"))
        let boardEnd = try #require(source.range(of: ".scrollTargetLayout()", range: boardStart.upperBound..<source.endIndex))
        let board = source[boardStart.upperBound..<boardEnd.lowerBound]

        // containerRelativeFrame resolved against the horizontal scroll view during the first
        // passes (679 -> 532 -> 615 pt on iPhone 13 mini) and sometimes kept the tab-bar inset
        // twice, leaving a short board and stale card pixels under the column's bottom edge.
        #expect(board.contains(".frame(height: proxy.size.height)"))
        #expect(!board.contains(".containerRelativeFrame(.vertical)"))
    }
}
