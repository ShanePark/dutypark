import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import Dutypark

/// Today's red date circle stands the same distance inside its lifted card on every
/// column and row, so it clears the 1.5pt selection stroke and never pokes past a card
/// that stands in from the grid's edge (columns 0 and 6, first and last rows).
struct DPCalendarTodayCircleInsetTests {
    /// The circle's laid-out frame in the unlifted tile: the tile's 1.5pt leading padding
    /// less its 1pt overhang, and the 4pt top padding less its 1pt overhang.
    private let circle = CGRect(
        x: DPCalendarCellStyle.cellHorizontalPadding - 1,
        y: DPCalendarCellStyle.cellTopPadding - 1,
        width: DPCalendarCellStyle.todayCircleDiameter,
        height: DPCalendarCellStyle.todayCircleDiameter
    )

    @Test
    func theCircleStandsEquallyInsideTheCardOnEveryColumnAndRow() {
        let scale = DPCalendarTodayLift.scale
        let expected = DPCalendarTodayLift.circleInset * scale
        for size in [CGSize(width: 52.4, height: 64), CGSize(width: 47, height: 140), CGSize(width: 110, height: 90)] {
            let tile = CGRect(origin: .zero, size: size)
            for column in 0..<7 {
                for (first, last) in [(false, false), (true, false), (false, true)] {
                    let placement = DPCalendarTodayLift.placement(column: column, isFirstRow: first, isLastRow: last)
                    let offset = DPCalendarTodayLift.circleOffset(circle: circle, tileSize: size, placement: placement)
                    let drawn = lifted(circle.offsetBy(dx: offset.width, dy: offset.height), in: tile, by: placement)
                    let card = DPCalendarTodayLift.liftedFrame(tile, placement: placement)
                    let at = "\(size), column \(column), first \(first), last \(last)"

                    #expect(abs((drawn.minX - card.minX) - expected) < 0.0001, "\(at) leading inset")
                    #expect(abs((drawn.minY - card.minY) - expected) < 0.0001, "\(at) top inset")
                    #expect(drawn.minX - card.minX > DPCalendarTileRing.highlightWidth, "\(at) clears the stroke")
                    #expect(offset.width >= 0 && offset.height >= 0, "\(at) never moves up or left")
                }
            }
        }
    }

    @Test
    func aMidGridCircleMovesOnlyToClearTheStroke() {
        let placement = DPCalendarTodayLift.placement(column: 3, isFirstRow: false, isLastRow: false)
        let offset = DPCalendarTodayLift.circleOffset(
            circle: circle,
            tileSize: CGSize(width: 52.4, height: 64),
            placement: placement
        )

        // A mid-grid card's unlifted outline is the tile, so only the leading 0.5pt grows.
        #expect(abs(offset.width - (DPCalendarTodayLift.circleInset - circle.minX)) < 0.0001)
        #expect(abs(offset.height) < 0.0001)
    }

    @Test
    func theDateNumberAppliesTheInsetWithoutChangingTheRowLayout() throws {
        let style = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appending(path: "Dutypark/Components/DPCalendarCellStyle.swift"),
            encoding: .utf8
        )

        #expect(style.contains(".modifier(DPCalendarTodayCircleInset())"))
        #expect(style.contains("content.visualEffect { content, proxy in"), "A visual effect keeps the layout")
        #expect(style.contains("@Environment(\\.dpCalendarTodayLift) private var lift"))
    }

    /// Where `rect` in the unlifted tile at `frame` is drawn once the tile is lifted.
    private func lifted(_ rect: CGRect, in frame: CGRect, by lift: DPCalendarTodayLift.Placement) -> CGRect {
        let scale = DPCalendarTodayLift.scale
        let pivot = CGPoint(x: frame.minX + frame.width * lift.anchor.x, y: frame.minY + frame.height * lift.anchor.y)
        return CGRect(
            x: pivot.x + (rect.minX - pivot.x) * scale + lift.shift.width,
            y: pivot.y + (rect.minY - pivot.y) * scale + lift.shift.height,
            width: rect.width * scale,
            height: rect.height * scale
        )
    }
}
