import Foundation
import Testing
@testable import Dutypark

struct DPDisplayDateFormatTests {
    private let seoul = TimeZone(identifier: "Asia/Seoul")!

    /// 2026-04-08 09:05:42 in Seoul, a Wednesday; the seconds must never show.
    private var sample: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = seoul
        return calendar.date(from: DateComponents(
            year: 2026, month: 4, day: 8, hour: 9, minute: 5, second: 42
        ))!
    }

    private let korean = Locale(identifier: "ko")
    private let english = Locale(identifier: "en")

    @Test
    func dateShowsPaddedDotsAndTheWeekdayInTheAppLanguage() {
        #expect(DPDisplayDateFormat.date(sample, locale: korean, timeZone: seoul) == "2026.04.08 (수)")
        #expect(DPDisplayDateFormat.date(sample, locale: english, timeZone: seoul) == "2026.04.08 (Wed)")
    }

    @Test
    func timeShowsMinutesOnly() {
        #expect(DPDisplayDateFormat.time(sample, locale: korean, timeZone: seoul) == "09:05")
        #expect(DPDisplayDateFormat.time(sample, locale: english, timeZone: seoul) == "09:05")
    }

    @Test
    func dateTimeJoinsBothWithoutSeconds() {
        #expect(DPDisplayDateFormat.dateTime(sample, locale: korean, timeZone: seoul) == "2026.04.08 (수) 09:05")
        #expect(DPDisplayDateFormat.dateTime(sample, locale: english, timeZone: seoul) == "2026.04.08 (Wed) 09:05")
    }

    @Test
    func regionalLocalesNarrowToTheShippedLanguages() {
        #expect(DPDisplayDateFormat.date(sample, locale: Locale(identifier: "ko_KR"), timeZone: seoul) == "2026.04.08 (수)")
        #expect(DPDisplayDateFormat.date(sample, locale: Locale(identifier: "en_GB"), timeZone: seoul) == "2026.04.08 (Wed)")
    }

    @Test
    func afternoonTimesUseTwentyFourHours() {
        let evening = sample.addingTimeInterval(10 * 3_600)
        #expect(DPDisplayDateFormat.time(evening, locale: english, timeZone: seoul) == "19:05")
    }

    @Test
    func defaultOverloadsFollowTheAppLocale() {
        #expect(DPDisplayDateFormat.date(sample) == DPDisplayDateFormat.date(sample, locale: AppLocalization.locale))
        #expect(DPDisplayDateFormat.dateTime(sample) == DPDisplayDateFormat.dateTime(sample, locale: AppLocalization.locale))
    }
}
