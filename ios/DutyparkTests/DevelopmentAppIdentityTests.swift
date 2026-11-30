import Foundation
import XCTest

/// Debug builds install beside the TestFlight / App Store app, so every identity value
/// that would otherwise collide comes from the Debug build settings. The unit tests run
/// on the Debug app, which makes its built bundles the evidence.
final class DevelopmentAppIdentityTests: XCTestCase {
    func testDebugAppUsesTheDevelopmentIdentity() {
        let info = Bundle.main
        XCTAssertEqual(info.bundleIdentifier, "io.github.shanepark.dutypark.dev")
        XCTAssertEqual(info.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, "Dutypark Dev")
        XCTAssertEqual(
            info.object(forInfoDictionaryKey: "DutyparkAppGroupIdentifier") as? String,
            "group.io.github.shanepark.dutypark.dev"
        )
    }

    func testDebugWidgetExtensionUsesTheDevelopmentIdentity() throws {
        let pluginsURL = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let widgets = try XCTUnwrap(Bundle(url: pluginsURL.appending(path: "DutyparkWidgets.appex")))

        XCTAssertEqual(widgets.bundleIdentifier, "io.github.shanepark.dutypark.dev.widgets")
        XCTAssertEqual(widgets.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, "Dutypark Dev")
        XCTAssertEqual(
            widgets.object(forInfoDictionaryKey: "DutyparkAppGroupIdentifier") as? String,
            "group.io.github.shanepark.dutypark.dev"
        )
    }

    /// One `APP_GROUP_ID` setting feeds both entitlements and both Info.plists, so the
    /// group string is never written out in a source file.
    func testAppGroupComesOnlyFromTheBuildSetting() throws {
        for path in ["Dutypark/Dutypark.entitlements", "DutyparkWidgets/DutyparkWidgets.entitlements"] {
            let source = try Self.source(path)
            XCTAssertTrue(source.contains("<string>$(APP_GROUP_ID)</string>"), path)
            XCTAssertFalse(source.contains("group.io.github"), path)
        }
        for path in ["Dutypark/Info.plist", "DutyparkWidgets/Info.plist"] {
            let source = try Self.source(path)
            XCTAssertTrue(
                source.range(
                    of: #"<key>DutyparkAppGroupIdentifier</key>\s*<string>\$\(APP_GROUP_ID\)</string>"#,
                    options: .regularExpression
                ) != nil,
                path
            )
        }
        XCTAssertFalse(try Self.source("DutyparkWidgetShared/DutyparkWidgetSnapshot.swift").contains("group.io.github"))
    }

    func testNaverURLSchemeIsDerivedFromTheBundleIdentifier() throws {
        let plist = try Self.source("Dutypark/Info.plist")
        XCTAssertTrue(plist.contains("<string>$(PRODUCT_BUNDLE_IDENTIFIER).naver</string>"))
    }

    private static func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appending(path: path), encoding: .utf8)
    }
}
