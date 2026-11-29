import Foundation

/// The app's read-only display formats for dates and times (A7):
/// `2026.04.08 (수)`, `09:00` and `2026.04.08 (수) 09:00`. The weekday follows the
/// app language; times never show seconds. Deliberately compact or relative formats
/// (month headers, D-Day counters, "n minutes ago") do not use this.
nonisolated enum DPDisplayDateFormat {
    static func date(_ date: Date) -> String {
        Self.date(date, locale: AppLocalization.locale)
    }

    static func time(_ date: Date) -> String {
        Self.time(date, locale: AppLocalization.locale)
    }

    static func dateTime(_ date: Date) -> String {
        Self.dateTime(date, locale: AppLocalization.locale)
    }

    // Explicit-locale variants keep copy tests independent of the device language.
    static func date(_ date: Date, locale: Locale, timeZone: TimeZone = .current) -> String {
        let components = calendar(timeZone: timeZone).dateComponents([.year, .month, .day], from: date)
        let weekday = weekdayFormatter(locale: locale, timeZone: timeZone).string(from: date)
        return String(
            format: "%04d.%02d.%02d (%@)",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0,
            weekday
        )
    }

    static func time(_ date: Date, locale: Locale, timeZone: TimeZone = .current) -> String {
        let components = calendar(timeZone: timeZone).dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
    }

    static func dateTime(_ date: Date, locale: Locale, timeZone: TimeZone = .current) -> String {
        "\(Self.date(date, locale: locale, timeZone: timeZone)) \(Self.time(date, locale: locale, timeZone: timeZone))"
    }

    private static func calendar(timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = timeZone
        return calendar
    }

    private static func weekdayFormatter(locale: Locale, timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar(timeZone: timeZone)
        formatter.locale = AppLocalization.supportedLocale(languageCode: locale.identifier)
        formatter.timeZone = timeZone
        // `E`: the short weekday, "수" in Korean and "Wed" in English.
        formatter.dateFormat = "E"
        return formatter
    }
}
