import Foundation

/// Keep this file Foundation-only: both the app and the widget extension compile it.
nonisolated struct DutyparkWidgetDay: Codable, Equatable, Sendable, Identifiable {
    /// A local calendar date in `yyyy-MM-dd` form.
    let date: String
    /// Sunday is 1 and Saturday is 7.
    let weekday: Int
    let isCurrentMonth: Bool
    /// The already resolved display label, including explicit server abbreviations.
    let abbreviation: String?
    let colorHex: String?
    let isOff: Bool
    /// The first public holiday returned for this date.
    let holidayName: String?
    /// The day's first schedule, stored in full; `nil` when it has no schedules.
    let scheduleContent: String?
    /// Includes the representative schedule above.
    let scheduleCount: Int

    var id: String { date }

    init(
        date: String,
        weekday: Int,
        isCurrentMonth: Bool,
        abbreviation: String?,
        colorHex: String?,
        isOff: Bool,
        holidayName: String? = nil,
        scheduleContent: String? = nil,
        scheduleCount: Int = 0
    ) {
        self.date = date
        self.weekday = weekday
        self.isCurrentMonth = isCurrentMonth
        self.abbreviation = abbreviation
        self.colorHex = colorHex
        self.isOff = isOff
        self.holidayName = holidayName
        self.scheduleContent = scheduleContent
        self.scheduleCount = scheduleCount
    }

    private enum CodingKeys: String, CodingKey {
        case date
        case weekday
        case isCurrentMonth
        case abbreviation
        case colorHex
        case isOff
        case holidayName
        case scheduleContent
        case scheduleCount
    }

    /// Later fields are optional so an older app version's snapshots stay readable.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        date = try container.decode(String.self, forKey: .date)
        weekday = try container.decode(Int.self, forKey: .weekday)
        isCurrentMonth = try container.decode(Bool.self, forKey: .isCurrentMonth)
        abbreviation = try container.decodeIfPresent(String.self, forKey: .abbreviation)
        colorHex = try container.decodeIfPresent(String.self, forKey: .colorHex)
        isOff = try container.decode(Bool.self, forKey: .isOff)
        holidayName = try container.decodeIfPresent(String.self, forKey: .holidayName)
        scheduleContent = try container.decodeIfPresent(String.self, forKey: .scheduleContent)
        scheduleCount = try container.decodeIfPresent(Int.self, forKey: .scheduleCount) ?? 0
    }
}

nonisolated enum DutyparkWidgetDayNumberStyle: Equatable, Sendable {
    case sundayOrHoliday
    case saturday
    case duty
    case secondary
    case primary

    static func resolve(
        weekday: Int,
        holidayName: String?,
        isCurrentMonth: Bool,
        hasConfiguredDutyColor: Bool
    ) -> DutyparkWidgetDayNumberStyle {
        let hasHolidayName = holidayName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        if weekday == 1 || hasHolidayName { return .sundayOrHoliday }
        if weekday == 7 { return .saturday }
        if hasConfiguredDutyColor { return .duty }
        return isCurrentMonth ? .primary : .secondary
    }
}

/// Cell fills use these values directly, so a team duty color does not change with
/// the system appearance; text contrast is calculated separately.
nonisolated struct DutyparkWidgetColorComponents: Equatable, Sendable {
    let red: UInt8
    let green: UInt8
    let blue: UInt8

    init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init?(hex: String?) {
        guard var value = hex?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let number = UInt32(value, radix: 16) else { return nil }

        self.init(
            red: UInt8((number >> 16) & 0xFF),
            green: UInt8((number >> 8) & 0xFF),
            blue: UInt8(number & 0xFF)
        )
    }

    var usesLightForeground: Bool {
        let luminance = (Double(red) * 299 + Double(green) * 587 + Double(blue) * 114) / 1_000
        return luminance <= 127.5
    }

    func readableForeground(preferred: Self) -> Self {
        guard contrastRatio(with: preferred) < 4.5 else { return preferred }
        let white = Self(red: 255, green: 255, blue: 255)
        let black = Self(red: 0, green: 0, blue: 0)
        return contrastRatio(with: white) >= contrastRatio(with: black) ? white : black
    }

    private func contrastRatio(with other: Self) -> Double {
        let first = relativeLuminance
        let second = other.relativeLuminance
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    private var relativeLuminance: Double {
        func linearized(_ component: UInt8) -> Double {
            let value = Double(component) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearized(red) + 0.7152 * linearized(green) + 0.0722 * linearized(blue)
    }
}

nonisolated enum DutyparkWidgetTodoStatus: String, Codable, Equatable, Sendable {
    case todo = "TODO"
    case inProgress = "IN_PROGRESS"
}

/// Shortens only the label; the persisted schedule content stays whole.
nonisolated enum DutyparkWidgetScheduleText {
    static func shortened(_ content: String) -> String {
        content.count > 5 ? String(content.prefix(5)) + "..." : content
    }
}

/// Completed cards are deliberately not representable in this contract.
nonisolated struct DutyparkWidgetTodoItem: Codable, Equatable, Sendable, Identifiable {
    let id: String
    let title: String
    let status: DutyparkWidgetTodoStatus

    init(id: String, title: String, status: DutyparkWidgetTodoStatus) {
        self.id = id
        self.title = title
        self.status = status
    }

    var isInProgress: Bool { status == .inProgress }
}

typealias DutyparkWidgetTodo = DutyparkWidgetTodoItem

nonisolated struct DutyparkWidgetTodoSnapshot: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let accountID: Int64
    let todos: [DutyparkWidgetTodoItem]
    let updatedAt: Date

    init(
        accountID: Int64,
        todos: [DutyparkWidgetTodoItem],
        updatedAt: Date = .now,
        schemaVersion: Int = currentSchemaVersion
    ) {
        self.schemaVersion = schemaVersion
        self.accountID = accountID
        self.todos = todos
        self.updatedAt = updatedAt
    }

    var isCurrentSchema: Bool {
        schemaVersion == Self.currentSchemaVersion
            && accountID > 0
            && todos.allSatisfy { todo in
                !todo.id.isEmpty
                    && !todo.title.isEmpty
            }
    }
}

/// The app replaces this month after an authenticated refresh, so the widget never
/// needs to hold credentials or call the API.
nonisolated struct DutyparkWidgetSnapshot: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let accountID: Int64
    let year: Int
    let month: Int
    let days: [DutyparkWidgetDay]
    let updatedAt: Date

    init(
        accountID: Int64,
        year: Int,
        month: Int,
        days: [DutyparkWidgetDay],
        updatedAt: Date = .now,
        schemaVersion: Int = currentSchemaVersion
    ) {
        self.schemaVersion = schemaVersion
        self.accountID = accountID
        self.year = year
        self.month = month
        self.days = days
        self.updatedAt = updatedAt
    }

    var isCurrentSchema: Bool {
        schemaVersion == Self.currentSchemaVersion
            && accountID > 0
            && year > 0
            && (1...12).contains(month)
            && days.count == 42
            && days.allSatisfy { day in
                (1...7).contains(day.weekday)
                    && !day.date.isEmpty
                    && day.scheduleCount >= 0
            }
    }
}

/// Shared so the app and extension cannot drift apart when one target is renamed.
nonisolated enum DutyparkWidgetKind {
    static let monthly = "DutyparkMonthlyWidget"
    static let todo = "DutyparkTodoWidget"
}

/// Trims only the rows rendered by the widget; snapshots keep their six-week shape.
nonisolated enum DutyparkWidgetMonthGridLayout {
    static let daysPerWeek = 7
    static let maximumWeekCount = 6

    static func visibleDayRange(isCurrentMonth: [Bool]) -> Range<Int> {
        guard isCurrentMonth.count == daysPerWeek * maximumWeekCount,
              let firstMonthDayIndex = isCurrentMonth.firstIndex(of: true),
              let lastMonthDayIndex = isCurrentMonth.lastIndex(of: true)
        else {
            return 0..<(daysPerWeek * maximumWeekCount)
        }

        let firstVisibleDayIndex = firstMonthDayIndex / daysPerWeek * daysPerWeek
        let endOfLastVisibleWeek = min(
            isCurrentMonth.count,
            (lastMonthDayIndex / daysPerWeek + 1) * daysPerWeek
        )
        return firstVisibleDayIndex..<endOfLastVisibleWeek
    }
}

/// Separate from account snapshots so the widget follows per-app language settings.
nonisolated final class DutyparkWidgetLanguageStore: @unchecked Sendable {
    static let shared = DutyparkWidgetLanguageStore()

    private static let fileName = "language.json"
    private let rootURL: URL?
    private let fileManager: FileManager
    private let lock = NSLock()

    init(
        rootURL: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.rootURL = rootURL ?? DutyparkWidgetSnapshotStore.defaultRootURL(fileManager: fileManager)
        self.fileManager = fileManager
    }

    /// Returns true only when the value changed and was written successfully.
    @discardableResult
    func saveLanguageCode(_ languageCode: String) -> Bool {
        guard let normalized = Self.normalizedLanguageCode(languageCode),
              let url = languageURL
        else {
            return false
        }

        lock.lock()
        defer { lock.unlock() }
        guard loadLanguageCodeUnlocked() != normalized else { return false }

        do {
            let data = try JSONEncoder().encode(StoredLanguage(languageCode: normalized))
            try fileManager.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(
                to: url,
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            )
            return true
        } catch {
            return false
        }
    }

    /// Returns `ko` or `en` when a supported language has been published.
    func loadLanguageCode() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return loadLanguageCodeUnlocked()
    }

    private var languageURL: URL? {
        rootURL?.appendingPathComponent(Self.fileName, isDirectory: false)
    }

    private func loadLanguageCodeUnlocked() -> String? {
        guard let languageURL,
              let data = try? Data(contentsOf: languageURL),
              let stored = try? JSONDecoder().decode(StoredLanguage.self, from: data)
        else {
            return nil
        }
        return Self.normalizedLanguageCode(stored.languageCode)
    }

    private static func normalizedLanguageCode(_ languageCode: String) -> String? {
        let normalized = languageCode
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let primaryLanguage = normalized.split(whereSeparator: { $0 == "-" || $0 == "_" }).first
        switch primaryLanguage {
        case "ko": return "ko"
        case "en": return "en"
        default: return nil
        }
    }

    private struct StoredLanguage: Codable {
        let languageCode: String
    }
}

/// `activate` binds the store to a session generation that every save must pass.
/// `clear` invalidates it before removing files, so a late request from a prior
/// account or session cannot recreate widget data after logout.
nonisolated final class DutyparkWidgetSnapshotStore: @unchecked Sendable {
    static let appGroupIdentifierInfoKey = "DutyparkAppGroupIdentifier"
    /// The Release and Debug apps have different groups. Without a usable value the
    /// stores stay empty rather than fall back to the other app's group.
    static let appGroupIdentifier = appGroupIdentifier(infoDictionary: Bundle.main.infoDictionary)
    private static let accountsDirectoryName = "accounts"
    private static let activeAccountFileName = "active-account.json"

    static let shared = DutyparkWidgetSnapshotStore()

    private let rootURL: URL?
    private let fileManager: FileManager
    private static let todoFileName = "todo.json"
    private let lock = NSLock()
    private var activeAccountID: Int64?
    private var activeSessionGeneration: UInt64?

    init(
        rootURL: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.rootURL = rootURL ?? Self.defaultRootURL(fileManager: fileManager)
        self.fileManager = fileManager
    }

    nonisolated static func defaultRootURL(
        fileManager: FileManager = .default
    ) -> URL? {
        appGroupIdentifier.flatMap {
            fileManager.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }
    }

    nonisolated static func appGroupIdentifier(infoDictionary: [String: Any]?) -> String? {
        guard let value = (infoDictionary?[appGroupIdentifierInfoKey] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !value.isEmpty,
            !value.contains("$(")
        else {
            return nil
        }
        return value
    }

    /// Binds future writes to the authenticated account/session. Existing data for
    /// another account is removed before the new session becomes active.
    func activate(accountID: Int64, sessionGeneration: UInt64) {
        guard accountID > 0 else { return }
        lock.lock()
        defer { lock.unlock() }

        if let existingAccountID = readActiveAccountIDUnlocked(), existingAccountID != accountID {
            removeAccountUnlocked(existingAccountID)
        }
        activeAccountID = accountID
        activeSessionGeneration = sessionGeneration
        writeActiveAccountIDUnlocked(accountID)
    }

    /// Invalidates writes from the previous session but keeps the last snapshot:
    /// session cleanup decides whether it belongs to the next account.
    func invalidateSession() {
        lock.lock()
        activeSessionGeneration = nil
        lock.unlock()
    }

    /// Reports whether the caller is still current before a network request; `save`
    /// repeats the guard when the response returns.
    func isActive(accountID: Int64, sessionGeneration: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return activeAccountID == accountID
            && activeSessionGeneration == sessionGeneration
    }

    /// The result is false when the app-group store is missing or the caller belongs
    /// to an obsolete session.
    @discardableResult
    func save(
        _ snapshot: DutyparkWidgetSnapshot,
        sessionGeneration: UInt64
    ) -> Bool {
        save(
            snapshot,
            sessionGeneration: sessionGeneration,
            onlyIfMissing: false
        )
    }

    /// Saves a cache migration only when this month has no valid widget
    /// snapshot. Network refreshes should use `save` so they can replace it.
    @discardableResult
    func saveIfMissing(
        _ snapshot: DutyparkWidgetSnapshot,
        sessionGeneration: UInt64
    ) -> Bool {
        save(
            snapshot,
            sessionGeneration: sessionGeneration,
            onlyIfMissing: true
        )
    }

    @discardableResult
    func saveTodo(
        _ snapshot: DutyparkWidgetTodoSnapshot,
        sessionGeneration: UInt64
    ) -> Bool {
        saveTodo(
            snapshot,
            sessionGeneration: sessionGeneration,
            onlyIfMissing: false
        )
    }

    /// A cached board must not replace a newer online publish.
    @discardableResult
    func saveTodoIfMissing(
        _ snapshot: DutyparkWidgetTodoSnapshot,
        sessionGeneration: UInt64
    ) -> Bool {
        saveTodo(
            snapshot,
            sessionGeneration: sessionGeneration,
            onlyIfMissing: true
        )
    }

    @discardableResult
    private func saveTodo(
        _ snapshot: DutyparkWidgetTodoSnapshot,
        sessionGeneration: UInt64,
        onlyIfMissing: Bool
    ) -> Bool {
        guard snapshot.isCurrentSchema else { return false }
        lock.lock()
        defer { lock.unlock() }
        guard let activeAccountID,
              activeAccountID == snapshot.accountID,
              let activeSessionGeneration,
              activeSessionGeneration == sessionGeneration,
              let snapshotURL = todoURLUnlocked(accountID: snapshot.accountID)
        else { return false }

        do {
            if let existingSnapshot = readTodoUnlocked(from: snapshotURL) {
                let matchesSnapshot = existingSnapshot.isCurrentSchema
                    && existingSnapshot.accountID == snapshot.accountID
                if onlyIfMissing, matchesSnapshot {
                    return false
                }
                if matchesSnapshot,
                   existingSnapshot.updatedAt > snapshot.updatedAt {
                    return false
                }
            }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .millisecondsSince1970
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(snapshot)
            try fileManager.createDirectory(
                at: snapshotURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(
                to: snapshotURL,
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            )
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    private func save(
        _ snapshot: DutyparkWidgetSnapshot,
        sessionGeneration: UInt64,
        onlyIfMissing: Bool
    ) -> Bool {
        guard snapshot.isCurrentSchema else { return false }
        lock.lock()
        defer { lock.unlock() }
        guard let activeAccountID,
              activeAccountID == snapshot.accountID,
              let activeSessionGeneration,
              activeSessionGeneration == sessionGeneration,
              let snapshotURL = monthURLUnlocked(
                  accountID: snapshot.accountID,
                  year: snapshot.year,
                  month: snapshot.month
              )
        else { return false }

        do {
            if let existing = readStoredSnapshotUnlocked(from: snapshotURL) {
                let existingSnapshot = existing.snapshot
                let matchesSnapshot = existingSnapshot.isCurrentSchema
                    && existingSnapshot.accountID == snapshot.accountID
                    && existingSnapshot.year == snapshot.year
                    && existingSnapshot.month == snapshot.month
                if onlyIfMissing, matchesSnapshot, existing.hasScheduleFields {
                    return false
                }
                if matchesSnapshot,
                   existingSnapshot.updatedAt > snapshot.updatedAt {
                    return false
                }
            }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .millisecondsSince1970
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(snapshot)
            try fileManager.createDirectory(
                at: snapshotURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: snapshotURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            return false
        }
    }

    /// Reads a valid snapshot synchronously for WidgetKit's non-async timeline API.
    func load() -> DutyparkWidgetSnapshot? {
        let components = Calendar.current.dateComponents([.year, .month], from: .now)
        return load(
            year: components.year ?? 1970,
            month: components.month ?? 1
        )
    }

    /// Reads a particular month for timeline entries that cross a calendar boundary.
    func load(year: Int, month: Int) -> DutyparkWidgetSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        guard let activeAccountID = readActiveAccountIDUnlocked(),
              let snapshotURL = monthURLUnlocked(
                  accountID: activeAccountID,
                  year: year,
                  month: month
              ),
              let snapshot = readUnlocked(from: snapshotURL),
              snapshot.accountID == activeAccountID,
              snapshot.year == year,
              snapshot.month == month,
              snapshot.isCurrentSchema
        else {
            return nil
        }
        return snapshot
    }

    /// WidgetKit calls the static form directly from the extension process,
    /// which has no authenticated app session to activate first.
    static func load() -> DutyparkWidgetSnapshot? {
        shared.load()
    }

    static func load(year: Int, month: Int) -> DutyparkWidgetSnapshot? {
        shared.load(year: year, month: month)
    }

    func loadTodo() -> DutyparkWidgetTodoSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        guard let activeAccountID = readActiveAccountIDUnlocked(),
              let snapshotURL = todoURLUnlocked(accountID: activeAccountID),
              let snapshot = readTodoUnlocked(from: snapshotURL),
              snapshot.accountID == activeAccountID,
              snapshot.isCurrentSchema
        else {
            return nil
        }
        return snapshot
    }

    static func loadTodo() -> DutyparkWidgetTodoSnapshot? {
        shared.loadTodo()
    }

    /// An old cleanup callback with another account ID must not erase a new account.
    func clear(accountID: Int64? = nil) {
        lock.lock()
        defer { lock.unlock() }

        let persistedAccountID = readActiveAccountIDUnlocked()
        if let accountID {
            if let activeAccountID, activeAccountID != accountID {
                return
            }
            if activeAccountID == nil, persistedAccountID != accountID {
                return
            }
            removeAccountUnlocked(accountID)
        } else {
            removeAllAccountsUnlocked()
        }
        activeAccountID = nil
        activeSessionGeneration = nil
        removeActiveAccountFileUnlocked()
    }

    private func readUnlocked(from snapshotURL: URL) -> DutyparkWidgetSnapshot? {
        readStoredSnapshotUnlocked(from: snapshotURL)?.snapshot
    }

    private func readStoredSnapshotUnlocked(
        from snapshotURL: URL
    ) -> (snapshot: DutyparkWidgetSnapshot, hasScheduleFields: Bool)? {
        guard let data = try? Data(contentsOf: snapshotURL) else { return nil }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        guard let snapshot = try? decoder.decode(DutyparkWidgetSnapshot.self, from: data) else {
            return nil
        }
        return (
            snapshot: snapshot,
            hasScheduleFields: Self.hasScheduleFields(in: data)
        )
    }

    private static func hasScheduleFields(in data: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let payload = object as? [String: Any],
              let days = payload["days"] as? [[String: Any]]
        else { return false }
        return days.contains { day in
            day["scheduleContent"] != nil || day["scheduleCount"] != nil
        }
    }

    private func readTodoUnlocked(from snapshotURL: URL) -> DutyparkWidgetTodoSnapshot? {
        guard let data = try? Data(contentsOf: snapshotURL) else { return nil }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try? decoder.decode(DutyparkWidgetTodoSnapshot.self, from: data)
    }

    private func activeAccountURLUnlocked() -> URL? {
        rootURL?.appendingPathComponent(Self.activeAccountFileName, isDirectory: false)
    }

    private func accountsURLUnlocked() -> URL? {
        rootURL?.appendingPathComponent(Self.accountsDirectoryName, isDirectory: true)
    }

    private func accountURLUnlocked(_ accountID: Int64) -> URL? {
        accountsURLUnlocked()?.appendingPathComponent(String(accountID), isDirectory: true)
    }

    private func monthURLUnlocked(accountID: Int64, year: Int, month: Int) -> URL? {
        guard accountID > 0, year > 0, (1...12).contains(month) else { return nil }
        return accountURLUnlocked(accountID)?
            .appendingPathComponent("months", isDirectory: true)
            .appendingPathComponent(
                String(format: "%04d-%02d.json", year, month),
                isDirectory: false
            )
    }

    private func todoURLUnlocked(accountID: Int64) -> URL? {
        accountURLUnlocked(accountID)?.appendingPathComponent(
            Self.todoFileName,
            isDirectory: false
        )
    }

    private func readActiveAccountIDUnlocked() -> Int64? {
        if let activeAccountID { return activeAccountID }
        guard let activeAccountURL = activeAccountURLUnlocked(),
              let data = try? Data(contentsOf: activeAccountURL),
              let value = try? JSONDecoder().decode(ActiveAccount.self, from: data),
              value.accountID > 0
        else { return nil }
        return value.accountID
    }

    private func writeActiveAccountIDUnlocked(_ accountID: Int64) {
        guard let activeAccountURL = activeAccountURLUnlocked() else { return }
        do {
            let data = try JSONEncoder().encode(ActiveAccount(accountID: accountID))
            try fileManager.createDirectory(
                at: activeAccountURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(
                to: activeAccountURL,
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            )
        } catch {
            // Snapshot writes remain guarded by the in-memory account binding. A
            // malformed pointer is treated as a widget cache miss next process.
        }
    }

    private func removeAccountUnlocked(_ accountID: Int64) {
        guard let accountURL = accountURLUnlocked(accountID) else { return }
        try? fileManager.removeItem(at: accountURL)
    }

    private func removeAllAccountsUnlocked() {
        guard let accountsURL = accountsURLUnlocked() else { return }
        try? fileManager.removeItem(at: accountsURL)
    }

    private func removeActiveAccountFileUnlocked() {
        guard let activeAccountURL = activeAccountURLUnlocked() else { return }
        try? fileManager.removeItem(at: activeAccountURL)
    }

    private struct ActiveAccount: Codable, Sendable {
        let accountID: Int64
    }
}
