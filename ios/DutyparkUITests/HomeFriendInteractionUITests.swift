import XCTest

final class HomeFriendInteractionUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// A vertical drag that starts on a friend card belongs to the page, not to the
    /// grid and not to the card: it has to scroll the page, leave the grid's
    /// horizontal offset alone and open nothing. The home page only overflows once
    /// its content is tall enough, so this launches at an accessibility text size
    /// to guarantee there is something to scroll.
    @MainActor
    func testVerticalSwipeStartingOnFriendCardScrollsWithoutOpeningCalendar() {
        let app = launchApp(contentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL")
        let home = app.descendants(matching: .any)["screen.home"]
        XCTAssertTrue(home.waitForExistence(timeout: 20))

        let friend = app.buttons["home.friend.21"]
        XCTAssertTrue(friend.waitForExistence(timeout: 10))
        home.swipeUp()
        let initial = friend.frame
        let start = friend.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 220)))

        let moved = friend.frame
        XCTAssertGreaterThan(
            moved.minY,
            initial.minY + 10,
            "A vertical drag from a friend card must scroll the page. Card moved from "
                + "\(initial) to \(moved)"
        )
        XCTAssertEqual(
            moved.minX,
            initial.minX,
            accuracy: 2,
            "A vertical drag must not scroll the friend grid sideways"
        )
        XCTAssertTrue(home.exists)
        XCTAssertFalse(anyCalendar(app).exists)
        attachScreenshot(named: "home-friend-card-vertical-swipe")
    }

    @MainActor
    func testHorizontalSwipeDoesNotMoveTheGridOrOpenCalendar() {
        let app = launchApp(manyFriends: true)
        let home = app.descendants(matching: .any)["screen.home"]
        XCTAssertTrue(home.waitForExistence(timeout: 20))
        let firstFriend = app.buttons["home.friend.31"]
        XCTAssertTrue(firstFriend.waitForExistence(timeout: 10))
        let initialX = firstFriend.frame.minX
        let initialY = firstFriend.frame.minY

        firstFriend.swipeLeft(velocity: .slow)

        XCTAssertEqual(
            firstFriend.frame.minX,
            initialX,
            accuracy: 2,
            "A sideways swipe should not shift the friend grid"
        )
        XCTAssertEqual(
            firstFriend.frame.minY,
            initialY,
            accuracy: 2,
            "A sideways swipe must not move the page"
        )
        XCTAssertTrue(home.exists)
        XCTAssertFalse(anyCalendar(app).exists)
        attachScreenshot(named: "home-friend-grid-horizontal-swipe")
    }

    @MainActor
    func testFriendCardsOpenCalendar() {
        let app = launchApp()
        let home = app.descendants(matching: .any)["screen.home"]
        XCTAssertTrue(home.waitForExistence(timeout: 20))
        home.swipeUp()

        app.buttons["home.friend.21"].tap()
        XCTAssertTrue(
            memberCalendar(app).waitForExistence(timeout: 10),
            "Tapping a friend card must open that friend's calendar"
        )
        attachScreenshot(named: "home-friend-calendar")

        app.buttons.matching(identifier: "tab.home").firstMatch.tap()
        XCTAssertTrue(home.waitForExistence(timeout: 20))
        home.swipeUp()
        app.buttons["home.friend.22"].tap()
        XCTAssertTrue(
            memberCalendar(app).waitForExistence(timeout: 10),
            "Tapping another friend card must open that friend's calendar"
        )
        attachScreenshot(named: "home-friend-calendar-second")
    }

    /// A long press on any home friend card reorders the friend grid.
    @MainActor
    func testLongPressDragOnFriendCardReordersFriends() {
        let app = launchApp(manyFriends: true)
        let home = app.descendants(matching: .any)["screen.home"]
        XCTAssertTrue(home.waitForExistence(timeout: 20))
        let source = app.buttons["home.friend.31"]
        let target = app.buttons["home.friend.33"]
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        XCTAssertTrue(target.waitForExistence(timeout: 10))
        XCTAssertLessThan(source.frame.minY, target.frame.minY)

        source.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.6,
            thenDragTo: target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
            withVelocity: .slow,
            thenHoldForDuration: 0.3
        )

        XCTAssertGreaterThan(
            source.frame.minY,
            target.frame.minY,
            "A long press drag must reorder the home friend grid"
        )
        XCTAssertTrue(home.exists)
        XCTAssertFalse(anyCalendar(app).exists)
        attachScreenshot(named: "home-friend-long-press-reordered")
    }

    /// D1/D7: a friend without a team, or without a duty, still gets a card of the
    /// exact same size, which is what keeps the grid from looking ragged.
    @MainActor
    func testEveryFriendCardHasTheSameSizeRegardlessOfTeamOrDuty() {
        let app = launchApp(manyFriends: true)
        let home = app.descendants(matching: .any)["screen.home"]
        XCTAssertTrue(home.waitForExistence(timeout: 20))
        let reference = app.buttons["home.friend.31"]
        XCTAssertTrue(reference.waitForExistence(timeout: 10))
        let second = app.buttons["home.friend.32"]
        let third = app.buttons["home.friend.33"]
        XCTAssertEqual(reference.frame.minY, second.frame.minY, accuracy: 1)
        XCTAssertLessThan(reference.frame.maxX, second.frame.minX)
        XCTAssertEqual(reference.frame.minX, third.frame.minX, accuracy: 1)
        XCTAssertLessThan(reference.frame.maxY, third.frame.minY)
        let expected = reference.frame.size
        XCTAssertGreaterThan(expected.width, 0)
        XCTAssertGreaterThan(expected.height, 0)

        // 32 has no team, 33 has a team but no duty, 34 has neither, 35 carries a
        // long team name and 36 is off duty.
        for id in [32, 33, 34, 35, 36] {
            let card = app.buttons["home.friend.\(id)"]
            XCTAssertTrue(card.waitForExistence(timeout: 10))
            XCTAssertEqual(
                card.frame.height,
                expected.height,
                accuracy: 1,
                "home.friend.\(id) must be exactly as tall as every other card"
            )
            XCTAssertEqual(
                card.frame.width,
                expected.width,
                accuracy: 1,
                "home.friend.\(id) must be exactly as wide as every other card"
            )
        }
        attachScreenshot(named: "home-friend-grid-uniform-cards")
    }

    /// A friend's calendar is pushed onto the home tab's stack, so it identifies as
    /// the member calendar rather than the calendar tab.
    @MainActor
    private func memberCalendar(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["screen.calendar.member"]
    }

    @MainActor
    private func anyCalendar(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "screen.calendar"))
            .firstMatch
    }

    @MainActor
    private func launchApp(
        manyFriends: Bool = false,
        contentSizeCategory: String? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-dp-theme", "dark",
            "-AppleLanguages", "(ko)",
            "-AppleLocale", "ko_KR",
            "-ui-testing-authenticated",
        ]
        if manyFriends {
            app.launchArguments.append("-ui-testing-home-many-friends")
        }
        if let contentSizeCategory {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", contentSizeCategory]
        }
        app.launch()
        return app
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

}
