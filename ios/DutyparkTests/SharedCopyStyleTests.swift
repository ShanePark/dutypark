import Foundation
import Testing

/// The shared copy style in docs/design/shared-i18n.md ("Copy style") for the Home, Social,
/// Todo, Settings, Support, Notifications, OAuth, Attachments, Errors and root catalogs: every locale
/// keeps straight quotes and the single-character ellipsis; Korean also asks with `~할까요?`,
/// spaces `해 주세요` and follows the standard spacing.
struct SharedCopyStyleTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    @Test(arguments: [
        "Dutypark/Features/Home/Home.xcstrings",
        "Dutypark/Features/Support/Support.xcstrings",
        "Dutypark/Features/Todo/Todo.xcstrings",
        "Dutypark/Resources/Social.xcstrings",
        "Dutypark/Resources/Settings.xcstrings",
        "Dutypark/Resources/Notifications.xcstrings",
        "Dutypark/Resources/OAuth.xcstrings",
        "Dutypark/Resources/Attachments.xcstrings",
        "Dutypark/Resources/Localizable.xcstrings",
        "Dutypark/Resources/Errors.xcstrings"
    ])
    func catalogFollowsTheSharedCopyStyle(path: String) throws {
        let catalog = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: Self.root.appending(path: path))) as? [String: Any]
        )
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        func values(_ localization: Any?) -> [String] {
            guard let localization = localization as? [String: Any] else { return [] }
            if let unit = localization["stringUnit"] as? [String: Any], let value = unit["value"] as? String {
                return [value]
            }
            let variations = localization["variations"] as? [String: Any] ?? [:]
            return variations.values.flatMap { ($0 as? [String: Any] ?? [:]).values.flatMap { values($0) } }
        }
        let shared = ["...", "\u{201C}", "\u{201D}", "\u{2018}", "\u{2019}", "[%"]
        let koreanOnly = ["시겠습니까", "할일", "진행중", "이번달", "전체공개", "변경사항", "친구관리", "해보세요"]
        for (key, entry) in strings {
            let localizations = entry["localizations"] as? [String: Any] ?? [:]
            for value in values(localizations["ko"]) {
                for banned in shared + koreanOnly {
                    #expect(!value.contains(banned), "\(key) ko: \(value)")
                }
                // `주세요` is an auxiliary verb and stands apart: `확인해 주세요`, `알려 주세요`.
                #expect(value.range(of: "[가-힣]주세요", options: .regularExpression) == nil, "\(key) ko: \(value)")
            }
            for value in values(localizations["en"]) {
                for banned in shared {
                    #expect(!value.contains(banned), "\(key) en: \(value)")
                }
            }
        }
    }

    /// Korean names a task `할 일`, as the web does; only the server-rendered notification
    /// templates keep `TODO`.
    @Test(arguments: [
        "Dutypark/Features/Todo/Todo.xcstrings",
        "Dutypark/Features/Calendar/Calendar.xcstrings"
    ])
    func koreanCallsATaskHalIl(path: String) throws {
        let catalog = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: Self.root.appending(path: path))) as? [String: Any]
        )
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        for (key, entry) in strings {
            let ko = (entry["localizations"] as? [String: Any])?["ko"] as? [String: Any]
            guard let value = (ko?["stringUnit"] as? [String: Any])?["value"] as? String else { continue }
            #expect(value.range(of: "todo", options: .caseInsensitive) == nil, "\(key) ko: \(value)")
        }
    }
}
