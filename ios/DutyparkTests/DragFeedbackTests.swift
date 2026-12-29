import Foundation
import XCTest
@testable import Dutypark

final class DragFeedbackTests: XCTestCase {
    func testLiftFiresOnceWhenACardIsPickedUp() {
        let none: MemberID? = nil
        let held: MemberID? = 31

        XCTAssertTrue(DPDragFeedback.firesOnLift(previous: none, next: held))
    }

    func testLiftDoesNotFireWhileTheDragContinues() {
        let held: MemberID? = 31

        XCTAssertFalse(DPDragFeedback.firesOnLift(previous: held, next: held))
    }

    /// A plain tap never assigns the held card, so the trigger stays `nil` and the
    /// pick-up haptic must stay silent.
    func testLiftDoesNotFireForATapThatNeverHoldsACard() {
        let none: MemberID? = nil

        XCTAssertFalse(DPDragFeedback.firesOnLift(previous: none, next: none))
        XCTAssertFalse(DPDragFeedback.firesOnDrop(previous: none, next: none))
    }

    func testDropFiresWhenTheCardIsReleased() {
        let held: MemberID? = 31
        let none: MemberID? = nil

        XCTAssertTrue(DPDragFeedback.firesOnDrop(previous: held, next: none))
        XCTAssertFalse(DPDragFeedback.firesOnLift(previous: held, next: none))
    }

    func testEachDragInASequenceFiresExactlyOneLiftAndOneDrop() {
        let states: [MemberID?] = [nil, 31, 31, 31, nil, 32, nil]

        var lifts = 0
        var drops = 0
        for (previous, next) in zip(states, states.dropFirst()) {
            if DPDragFeedback.firesOnLift(previous: previous, next: next) { lifts += 1 }
            if DPDragFeedback.firesOnDrop(previous: previous, next: next) { drops += 1 }
        }

        XCTAssertEqual(lifts, 2)
        XCTAssertEqual(drops, 2)
    }

    /// A board card is keyed by UUID rather than by member, so the same edge rule
    /// has to hold for the todo board.
    func testTheSameEdgeRuleAppliesToTheTodoBoard() {
        let todoID: TodoID? = UUID()

        XCTAssertTrue(DPDragFeedback.firesOnLift(previous: nil as TodoID?, next: todoID))
        XCTAssertTrue(DPDragFeedback.firesOnDrop(previous: todoID, next: nil as TodoID?))
        XCTAssertFalse(DPDragFeedback.firesOnLift(previous: todoID, next: todoID))
    }

    /// The lift and the drop have to be two different haptics. Asserting that
    /// directly matters more than the exact values: the previous `impact(weight:)`
    /// pair looked different in source but collapsed to the same light tap at
    /// runtime, so the drag had one indistinguishable buzz for both edges.
    func testDragLiftIsFirmerThanTheDropSettle() {
        XCTAssertNotEqual(DPDragFeedback.lift, DPDragFeedback.drop)
        XCTAssertEqual(DPDragFeedback.lift, .impact(flexibility: .solid, intensity: 0.8))
        XCTAssertEqual(DPDragFeedback.drop, .impact(flexibility: .soft, intensity: 0.5))
    }

    /// The pick-up is meant to read as firmer than a routine button press, which
    /// only holds if the two are actually distinct values.
    func testDragLiftIsDistinctFromTheRoutineButtonTick() {
        XCTAssertNotEqual(DPDragFeedback.lift, DPButtonFeedback.feedback(for: .primary))
    }

    /// Every drag surface routes its held-card state through the shared feedback
    /// modifier instead of firing haptics from inside a gesture callback, which is
    /// what keeps a lift to one haptic instead of one per drag update.
    func testEveryDragSurfaceUsesTheSharedFeedbackModifier() throws {
        let expectations = [
            "Dutypark/Features/Home/HomeView.swift": "dpDragFeedback(dragID: draggedFriendID)",
            "Dutypark/Features/Social/SocialView.swift": "dpDragFeedback(dragID: draggedFriendID)",
            "Dutypark/Features/Todo/TodoView.swift": "dpDragFeedback(dragID: draggedTodoID)"
        ]

        for (path, expected) in expectations {
            let source = try Self.projectSource(at: path)
            XCTAssertTrue(source.contains(expected), "\(path) should apply \(expected)")
        }

    }

    func testReorderingCannotTriggerFriendButtonsOnRelease() throws {
        let social = try Self.projectSource(at: "Dutypark/Features/Social/SocialView.swift")
        let card = try XCTUnwrap(social.range(of: "private func friendCard("))
        let button = try XCTUnwrap(social.range(of: "Button {", range: card.upperBound..<social.endIndex))
        let handle = social[card.upperBound..<button.lowerBound]
        XCTAssertTrue(handle.contains("FriendOrderGrip()"))
        XCTAssertTrue(handle.contains(".modifier(friendReorderGesture("))
        XCTAssertFalse(handle.contains("onOpenCalendar("))
        XCTAssertFalse(handle.contains("friendManagementButton("))
        let end = try XCTUnwrap(social.range(of: "private func friendIdentity("))
        let rest = social[button.lowerBound..<end.lowerBound]
        XCTAssertFalse(rest.contains(".modifier(friendReorderGesture("))
        // Disabling the buttons would dim every row, the lifted card included, during a drag.
        XCTAssertTrue(rest.contains(".allowsHitTesting(draggedFriendID == nil)"))
        let more = try XCTUnwrap(social.range(of: "private func friendManagementButton("))
        let moreEnd = try XCTUnwrap(social.range(of: "private func isFriendReorderEnabled("))
        let management = social[more.lowerBound..<moreEnd.lowerBound]
        XCTAssertTrue(management.contains(".disabled(isMutationInFlight)"))
        XCTAssertTrue(management.contains(".allowsHitTesting(draggedFriendID == nil)"))
        XCTAssertNil(social.range(of: #"\.disabled\([^)]*draggedFriendID"#, options: .regularExpression))

        // Home still lets a press on a calendar button start a drag.
        let home = try Self.projectSource(at: "Dutypark/Features/Home/HomeView.swift")
        XCTAssertTrue(home.contains("consumeDragSuppression"))
    }

    private static func projectSource(at path: String) throws -> String {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: path)
        return try String(contentsOf: sourceURL, encoding: .utf8)
    }
}
