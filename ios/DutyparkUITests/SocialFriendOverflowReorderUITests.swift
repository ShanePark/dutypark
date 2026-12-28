import XCTest

/// Covers the reported "친구관리" symptom: with more friends than fit on
/// screen the `LazyVStack` publishes drop-target frames only for the rows inside
/// the viewport, so a live reorder must not depend on a complete frame set.
final class SocialFriendOverflowReorderUITests: XCTestCase {
    private let seededOrder = (0..<32).map { String(41 + $0) }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testFriendFixtureOverflowsViewportSoLazyStackDropsDropTargets() {
        let app = launchSocial()

        XCTAssertEqual(persistedOrder(app), seededOrder)
        let publishedTargets = dropTargetCount(app)
        XCTAssertLessThan(
            publishedTargets,
            seededOrder.count,
            "The fixture must overflow the viewport: the LazyVStack published \(publishedTargets) "
                + "of \(seededOrder.count) friend drop targets."
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["social.friend.\(seededOrder[seededOrder.count - 1])"].isHittable,
            "The last friend must be scrolled out of the viewport."
        )
        let onScreen = hittableFriendCount(app)
        XCTAssertLessThan(
            onScreen,
            seededOrder.count / 2,
            "Most friend cards must start off-screen; \(onScreen) are on screen."
        )
        XCTAssertLessThan(
            existingFriendCount(app),
            seededOrder.count,
            "The LazyVStack must leave some friend rows uninstantiated."
        )
        capture("social-overflow-friend-list")
    }

    /// The drag has to reorder and persist even though several friend rows publish no
    /// drop-target frame.
    @MainActor
    func testReorderPersistsWhileFriendRowsAreOutsideTheViewport() {
        let app = launchSocial()
        let before = persistedOrder(app)
        XCTAssertEqual(before, seededOrder)
        XCTAssertLessThan(dropTargetCount(app), before.count)

        let source = app.descendants(matching: .any)["social.friend.41"]
        let target = app.descendants(matching: .any)["social.friend.44"]
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        XCTAssertTrue(target.waitForExistence(timeout: 10))

        source.press(
            forDuration: 0.4,
            thenDragTo: target,
            withVelocity: .slow,
            thenHoldForDuration: 0.2
        )

        let after = persistedOrder(app)
        XCTAssertNotEqual(
            after,
            before,
            "Dragging a friend down must reorder the list even when rows are off-screen. "
                + "Order stayed \(after.joined(separator: ","))."
        )
        XCTAssertEqual(
            app.staticTexts["social.reorder.saveCount"].label,
            "1",
            "The new friend order must be saved exactly once."
        )
        XCTAssertEqual(
            after.firstIndex(of: "41"),
            3,
            "The dragged friend must land on the drop target's slot. Order is "
                + after.joined(separator: ",")
        )
        XCTAssertEqual(Set(after), Set(before))
        XCTAssertFalse(app.descendants(matching: .any)["screen.calendar"].exists)
        capture("social-overflow-reorder-persisted")
    }

    /// The drag surface spans the identity and trailing handle.
    @MainActor
    func testReorderDragStartingOnTheHandleReorders() {
        let app = launchSocial()
        let before = persistedOrder(app)
        XCTAssertEqual(before, seededOrder)
        XCTAssertLessThan(dropTargetCount(app), before.count)

        let source = app.descendants(matching: .any)["social.friend.41"]
        let target = app.descendants(matching: .any)["social.friend.44"]
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        XCTAssertTrue(target.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["social.friend.41.more"].exists)

        // The handle fills the trailing 44 points, next to the VoiceOver move actions.
        let grab = CGPoint(x: source.frame.maxX + 22, y: source.frame.midY)
        XCTAssertFalse(source.frame.contains(grab), "Grab point must be outside the identity.")
        XCTAssertEqual(grab.y, source.frame.midY, accuracy: 2, "Grab point must be on the source card.")

        let start = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: grab.x, dy: grab.y))
        let end = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: grab.x, dy: target.frame.midY))

        start.press(
            forDuration: 0.4,
            thenDragTo: end,
            withVelocity: .slow,
            thenHoldForDuration: 0.2
        )

        let after = persistedOrder(app)
        XCTAssertNotEqual(
            after,
            before,
            "A drag started on the card outside the identity must reorder. "
                + "Order stayed \(after.joined(separator: ","))."
        )
        XCTAssertEqual(app.staticTexts["social.reorder.saveCount"].label, "1")
        XCTAssertEqual(
            after.firstIndex(of: "41"),
            3,
            "The dragged friend must land on the drop target's slot. Order is "
                + after.joined(separator: ",")
        )
        XCTAssertFalse(app.descendants(matching: .any)["screen.calendar"].exists)
        capture("social-overflow-reorder-card-surface")
    }

    /// The reorder must also work upwards, from a row that was scrolled into view
    /// while the rows it moves past have left the viewport.
    @MainActor
    func testReorderUpwardsAfterScrollingWithEarlierRowsOutsideTheViewport() {
        let app = launchSocial()
        let before = persistedOrder(app)
        XCTAssertEqual(before, seededOrder)

        let list = app.descendants(matching: .any)["social.list"]
        let source = app.descendants(matching: .any)["social.friend.56"]
        let target = app.descendants(matching: .any)["social.friend.53"]
        for _ in 0..<8 where !(source.exists && target.exists && source.isHittable && target.isHittable) {
            list.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(source.isHittable)
        XCTAssertTrue(target.isHittable)
        XCTAssertLessThan(dropTargetCount(app), before.count)
        XCTAssertGreaterThan(source.frame.minY, target.frame.minY)

        source.press(
            forDuration: 0.4,
            thenDragTo: target,
            withVelocity: .slow,
            thenHoldForDuration: 0.2
        )

        let after = persistedOrder(app)
        XCTAssertNotEqual(
            after,
            before,
            "Dragging upwards must reorder while earlier rows are off-screen. "
                + "Order stayed \(after.joined(separator: ","))."
        )
        XCTAssertEqual(app.staticTexts["social.reorder.saveCount"].label, "1")
        XCTAssertEqual(
            after.firstIndex(of: "56"),
            12,
            "The dragged friend must land on the drop target's slot. Order is "
                + after.joined(separator: ",")
        )
        XCTAssertEqual(Set(after), Set(before))
        capture("social-overflow-reorder-upwards")
    }

    @MainActor
    private func hittableFriendCount(_ app: XCUIApplication) -> Int {
        seededOrder.filter { app.descendants(matching: .any)["social.friend.\($0)"].isHittable }.count
    }

    @MainActor
    private func existingFriendCount(_ app: XCUIApplication) -> Int {
        seededOrder.filter { app.descendants(matching: .any)["social.friend.\($0)"].exists }.count
    }

    @MainActor
    private func persistedOrder(_ app: XCUIApplication) -> [String] {
        let probe = app.staticTexts["social.reorder.persistedOrder"]
        XCTAssertTrue(probe.waitForExistence(timeout: 10))
        return probe.label.split(separator: ",").map(String.init)
    }

    @MainActor
    private func dropTargetCount(_ app: XCUIApplication) -> Int {
        let probe = app.staticTexts["social.reorder.dropTargetCount"]
        XCTAssertTrue(probe.waitForExistence(timeout: 10))
        return Int(probe.label) ?? -1
    }

    @MainActor
    private func launchSocial() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-dp-theme", "dark",
            "-AppleLanguages", "(ko)",
            "-AppleLocale", "ko_KR",
            "-ui-testing-authenticated",
            "-ui-testing-social-reorder-overflow",
        ]
        app.launch()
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
        let toggle = app.buttons["social.reorder.toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        toggle.tap()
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
