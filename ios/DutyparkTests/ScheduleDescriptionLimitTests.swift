import Foundation
import XCTest
@testable import Dutypark

final class ScheduleDescriptionLimitTests: XCTestCase {
    func testLimitCountsUTF16CodeUnitsLikeTheServer() {
        XCTAssertEqual(ScheduleDescriptionPolicy.maximumLength, 5_000)
        XCTAssertTrue(ScheduleDescriptionPolicy.isWithinLimit(""))
        XCTAssertTrue(ScheduleDescriptionPolicy.isWithinLimit(String(repeating: "a", count: 5_000)))
        XCTAssertFalse(ScheduleDescriptionPolicy.isWithinLimit(String(repeating: "a", count: 5_001)))
        // One emoji is one Character but two UTF-16 code units.
        XCTAssertTrue(ScheduleDescriptionPolicy.isWithinLimit(String(repeating: "😀", count: 2_500)))
        XCTAssertFalse(ScheduleDescriptionPolicy.isWithinLimit(String(repeating: "😀", count: 2_500) + "a"))
    }

    func testLengthErrorUsesTheSharedErrorsKey() {
        XCTAssertEqual(ScheduleDescriptionPolicy.lengthErrorKey, "schedule.description.length")
    }

    func testTeamScheduleDraftIsInvalidWhenTheDescriptionExceedsTheLimit() {
        let day = Date(timeIntervalSince1970: 0)
        var draft = TeamScheduleDraft(
            id: nil,
            content: "Meeting",
            description: String(repeating: "a", count: 5_000),
            startDate: day,
            endDate: day
        )
        XCTAssertTrue(draft.isValid)
        XCTAssertFalse(draft.isDescriptionTooLong)

        draft.description += "a"
        XCTAssertFalse(draft.isValid)
        XCTAssertTrue(draft.isDescriptionTooLong)
    }
}
