import Foundation
import Testing
@testable import Dutypark

/// Calendar visibility (My Info) and schedule visibility name the same four audiences,
/// so both show the responsive web's labels in every language.
@Suite(.serialized)
@MainActor
struct VisibilityLabelParityTests {
    private let expectedByLanguage: [Locale: [String: String]] = [
        .korean: ["public": "전체 공개", "friends": "친구 공개", "family": "가족 공개", "private": "비공개"],
        .english: ["public": "Public", "friends": "Friends", "family": "Family", "private": "Private"],
    ]

    @Test
    func calendarAndScheduleVisibilityLabelsMatchWeb() {
        for (locale, expectedLabels) in expectedByLanguage {
            for (option, expected) in expectedLabels {
                #expect(SettingsLocalization.string("settings.visibility.\(option)", locale: locale) == expected)
                #expect(CalendarLocalization.text("calendar.visibility.\(option)", locale: locale) == expected)
            }
        }
    }
}
