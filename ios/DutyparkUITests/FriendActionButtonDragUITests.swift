import XCTest

/// The leading drag handle and trailing action button must never activate each other.
final class FriendActionButtonDragUITests: XCTestCase {
    private let removeFriendLabel = "친구 삭제"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testSocialReorderDragStartingOnTheHandleDoesNotOpenTheActionMenu() {
        let app = launchSocial()
        let before = persistedOrder(app)
        XCTAssertEqual(before, ["31", "32", "33", "34", "35", "36"])

        let more = app.buttons["social.friend.31.more"]
        let identity = app.buttons["social.friend.31"]
        let handle = app.descendants(matching: .any)["social.friend.31.handle"]
        let destination = app.descendants(matching: .any)["social.friend.34.handle"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        XCTAssertTrue(handle.waitForExistence(timeout: 10))
        XCTAssertTrue(destination.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(handle.frame.maxX, identity.frame.minX + 1)
        XCTAssertLessThanOrEqual(identity.frame.maxX, more.frame.minX + 1)
        handle.press(
            forDuration: 0.4,
            thenDragTo: destination,
            withVelocity: .slow,
            thenHoldForDuration: 0.2
        )

        XCTAssertFalse(
            app.buttons[removeFriendLabel].exists,
            "A drag started on the handle must not open the friend action menu."
        )
        let after = persistedOrder(app)
        XCTAssertEqual(Set(after), Set(before))
        XCTAssertNotEqual(
            after,
            before,
            "A drag started on the handle must still reorder. Order stayed "
                + after.joined(separator: ",")
        )
        capture("social-handle-drag-reorders")
    }

    @MainActor
    func testSocialMoreButtonStillRespondsToPlainTap() {
        let app = launchSocial()
        app.buttons["social.friend.31.more"].tap()
        XCTAssertTrue(
            app.buttons[removeFriendLabel].waitForExistence(timeout: 10),
            "A tap on More must open the friend action menu."
        )
        capture("social-action-buttons-plain-taps")
    }

    /// A drag that starts on a Home friend card must reorder the grid without
    /// opening the friend's calendar when the finger lifts elsewhere.
    @MainActor
    func testHomeDragStartingOnTheFriendCardReordersWithoutOpeningCalendar() {
        let app = launchHome()
        let home = app.descendants(matching: .any)["screen.home"]
        XCTAssertTrue(home.waitForExistence(timeout: 20))

        let source = app.buttons["home.friend.31"]
        let target = app.buttons["home.friend.33"]
        for _ in 0..<6 where !(source.isHittable && target.isHittable) {
            home.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(source.isHittable)
        XCTAssertTrue(target.isHittable)
        XCTAssertLessThan(source.frame.minY, target.frame.minY)

        source.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.4,
            thenDragTo: target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
            withVelocity: .slow,
            thenHoldForDuration: 0.2
        )

        XCTAssertGreaterThan(
            app.buttons["home.friend.31"].frame.minY,
            app.buttons["home.friend.33"].frame.minY,
            "The home grid must reorder the friend card."
        )
        XCTAssertFalse(
            app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH %@", "screen.calendar"))
                .firstMatch
                .exists,
            "A drag started on the friend card must not open the friend's calendar."
        )
        capture("home-friend-card-drag-reorders")
    }

    @MainActor
    private func persistedOrder(_ app: XCUIApplication) -> [String] {
        let probe = app.staticTexts["social.reorder.persistedOrder"]
        XCTAssertTrue(probe.waitForExistence(timeout: 10))
        return probe.label.split(separator: ",").map(String.init)
    }

    @MainActor
    private func launchSocial() -> XCUIApplication {
        let app = launch(extraArguments: ["-ui-testing-social-reorder"])
        XCTAssertTrue(
            app.descendants(matching: .any)["screen.home"].waitForExistence(timeout: 20)
        )
        let moreTab = app.buttons.matching(identifier: "tab.more").firstMatch
        XCTAssertTrue(moreTab.waitForExistence(timeout: 10))
        moreTab.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["screen.more"].waitForExistence(timeout: 10)
        )
        let friendManagement = app.buttons["more.friends"].firstMatch
        XCTAssertTrue(friendManagement.waitForExistence(timeout: 10))
        friendManagement.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["social.list"].waitForExistence(timeout: 10)
        )
        return app
    }

    @MainActor
    private func launchHome() -> XCUIApplication {
        launch(extraArguments: ["-ui-testing-home-many-friends"])
    }

    @MainActor
    private func launch(extraArguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-dp-theme", "dark",
            "-AppleLanguages", "(ko)",
            "-AppleLocale", "ko_KR",
            "-ui-testing-authenticated",
        ] + extraArguments
        app.launch()
        return app
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
