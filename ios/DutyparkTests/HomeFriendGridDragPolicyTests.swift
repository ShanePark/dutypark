import CoreGraphics
import Testing
@testable import Dutypark

struct HomeFriendGridDragPolicyTests {
    @Test
    func onlyVerticalMovementAtTheTopOrBottomTriggersScrolling() {
        let viewport = CGRect(x: 40, y: 100, width: 320, height: 580)
        func direction(_ x: CGFloat, _ y: CGFloat, from startY: CGFloat = 300) -> HomeFriendGridAutoScrollDirection? {
            HomeFriendGridDragPolicy.autoScrollDirection(
                location: CGPoint(x: x, y: y),
                initialLocation: CGPoint(x: 200, y: startY),
                viewport: viewport
            )
        }
        #expect(direction(200, 105) == .backward)
        #expect(direction(200, 675) == .forward)
        #expect(direction(200, 300) == nil)
        #expect(direction(45, 300) == nil)
        #expect(direction(355, 300) == nil)
        #expect(direction(200, 675, from: 675) == nil)
        #expect(direction(200, 675, from: 680) == nil)
        #expect(direction(200, 105, from: 103) == nil)
    }

    private let order: [MemberID] = [31, 32, 33, 34, 35, 36, 37]
    private let grid = CGRect(x: 16, y: 100, width: 330, height: 390)

    private func move(_ x: CGFloat, _ y: CGFloat, columns: Int = 2, scroll: CGFloat = 0) -> [MemberID] {
        HomeFriendGridDragPolicy.reordered(
            order,
            draggedID: 32,
            previewFrame: CGRect(x: x, y: y, width: 160, height: 90),
            grid: grid.offsetBy(dx: 0, dy: -scroll),
            columns: columns,
            spacing: 10
        )
    }

    @Test
    func reorderFollowsBothAxesWithoutMovingOnSmallJitter() {
        #expect(move(177, 105) == order)
        #expect(move(16, 100) == [32, 31, 33, 34, 35, 36, 37])
        #expect(move(16, 200) == [31, 33, 32, 34, 35, 36, 37])
        #expect(move(186, 200) == [31, 33, 34, 32, 35, 36, 37])
        #expect(move(186, 400) == [31, 33, 34, 35, 36, 37, 32])
    }

    @Test
    func accessibilityLayoutUsesOneSlotPerRow() {
        #expect(move(186, 200, columns: 1) == order)
        #expect(move(16, 300, columns: 1) == [31, 33, 32, 34, 35, 36, 37])
    }

    @Test
    func scrollingChangesTheRowWithoutShiftingTheColumn() {
        #expect(move(186, 100, scroll: 100) == move(186, 200))
        #expect(move(16, 100, scroll: 200) == [31, 33, 34, 35, 32, 36, 37])
    }

    @Test
    func autoScrollTargetsOneMoreRowAndStopsAtBothBoundaries() {
        func target(_ offset: CGFloat, _ direction: HomeFriendGridAutoScrollDirection) -> MemberID? {
            HomeFriendGridDragPolicy.scrollTarget(
                order: order, direction: direction,
                viewport: CGRect(x: 0, y: 100, width: 362, height: 190),
                grid: grid.offsetBy(dx: 0, dy: -offset),
                cardHeight: 90, columns: 2, spacing: 10
            )
        }
        #expect(target(0, .backward) == nil)
        #expect(target(0, .forward) == 35)
        #expect(target(70, .forward) == 35)
        #expect(target(100, .forward) == 37)
        #expect(target(200, .forward) == nil)
        #expect(target(200, .backward) == 33)
        #expect(target(100, .backward) == 31)
    }
}
