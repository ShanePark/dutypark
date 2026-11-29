import Foundation
import Testing

private final class LocalizationCatalogBundleMarker: NSObject {}

struct LocalizationCatalogTests {
    private static let locales = ["en", "ko"]
    /// A count that falls in each plural category for both supported locales.
    private static let pluralSamples: [String: Int64] = ["one": 1, "other": 7]
    private static let expectedCatalogNames: Set<String> = [
        "Attachments.xcstrings",
        "Calendar.xcstrings",
        "Errors.xcstrings",
        "Guest.xcstrings",
        "Home.xcstrings",
        "InfoPlist.xcstrings",
        "Localizable.xcstrings",
        "Notifications.xcstrings",
        "OAuth.xcstrings",
        "Report.xcstrings",
        "Settings.xcstrings",
        "Social.xcstrings",
        "Support.xcstrings",
        "Team.xcstrings",
        "Todo.xcstrings"
    ]

    @Test
    func catalogsAreCompleteAndMatchCompiledResources() throws {
        let catalogs = try loadCatalogs()
        let tables = catalogs.map(\.table)
        #expect(Set(tables).count == tables.count, "Every catalog must compile to a unique table")
        #expect(catalogs.allSatisfy { !$0.strings.isEmpty }, "Every catalog must contain keys")

        var tableKeys = Set<String>()
        var translatableTableKeys = Set<String>()
        var excludedTableKeys = Set<String>()

        for catalog in catalogs {
            for (key, entry) in catalog.strings {
                let tableKey = "\(catalog.table).\(key)"
                #expect(tableKeys.insert(tableKey).inserted, "Duplicate localization key \(tableKey)")

                guard entry.shouldTranslate != false else {
                    excludedTableKeys.insert(tableKey)
                    continue
                }

                translatableTableKeys.insert(tableKey)
                for locale in Self.locales {
                    let localization = try #require(
                        entry.localizations[locale],
                        "Missing \(locale) translation for \(tableKey)"
                    )
                    for (category, stringUnit) in localization.units {
                        let label = category.map { "\(locale) \($0)" } ?? locale
                        #expect(
                            stringUnit.state == "translated",
                            "Untranslated \(label) value for \(tableKey)"
                        )
                        #expect(
                            !stringUnit.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                            "Empty \(label) value for \(tableKey)"
                        )
                        #expect(
                            stringUnit.value != key,
                            "Localization falls back to its key for \(tableKey) [\(label)]"
                        )
                    }
                }

                // Every form a locale can produce, plain or plural, takes the same arguments.
                let english = try #require(entry.localizations["en"]?.primaryValue)
                let englishSignature = try printfSignature(in: english)
                for locale in Self.locales {
                    for value in entry.localizations[locale]?.units.values.map(\.value) ?? [] {
                        #expect(
                            try printfSignature(in: value) == englishSignature,
                            "Printf placeholders differ for \(tableKey) [\(locale)]"
                        )
                    }
                }
            }
        }

        #expect(!tableKeys.isEmpty)
        #expect(translatableTableKeys.isDisjoint(with: excludedTableKeys))
        #expect(
            tableKeys == translatableTableKeys.union(excludedTableKeys),
            "Every shouldTranslate=false entry must be counted separately"
        )

        let resourceBundle = try appResourceBundle()
        for locale in Self.locales {
            let localizedBundle = try #require(
                resourceBundle.url(forResource: locale, withExtension: "lproj").flatMap(Bundle.init(url:)),
                "Missing compiled \(locale).lproj in \(resourceBundle.bundleURL.path)"
            )

            for catalog in catalogs {
                for (key, entry) in catalog.strings where entry.shouldTranslate != false {
                    let localization = try #require(
                        entry.localizations[locale],
                        "Missing source \(locale) value for \(catalog.table).\(key)"
                    )
                    let compiledValue = localizedBundle.localizedString(
                        forKey: key,
                        value: key,
                        table: catalog.table
                    )
                    guard localization.isPlural else {
                        #expect(
                            compiledValue == localization.primaryValue,
                            "Compiled \(locale) value differs for \(catalog.table).\(key)"
                        )
                        continue
                    }
                    // A plural entry compiles to a rule, not a string: check that it formats
                    // each category's sample count the way the source variant does.
                    let signature = try printfSignature(in: localization.primaryValue)
                    #expect(
                        signature.count == 1 && ["d", "ld", "lld"].contains(signature[0].type),
                        "Plural \(catalog.table).\(key) must take exactly one integer argument"
                    )
                    for (category, stringUnit) in localization.units {
                        let sample = try #require(
                            category.flatMap { Self.pluralSamples[$0] },
                            "Unsupported plural category for \(catalog.table).\(key) [\(locale)]"
                        )
                        let formatLocale = Locale(identifier: locale)
                        #expect(
                            String(format: compiledValue, locale: formatLocale, sample)
                                == String(format: stringUnit.value, locale: formatLocale, sample),
                            "Compiled \(locale) \(category ?? "") value differs for \(catalog.table).\(key)"
                        )
                    }
                }
            }
        }

        #expect(
            try printfSignature(in: "%2$lld / %1$@ / 100%% / %3$.2f") == [
                PrintfArgument(position: 1, type: "@"),
                PrintfArgument(position: 2, type: "lld"),
                PrintfArgument(position: 3, type: "f")
            ]
        )
        #expect(
            try printfSignature(in: "%@ %d %ld %lld %f") == [
                PrintfArgument(position: 1, type: "@"),
                PrintfArgument(position: 2, type: "d"),
                PrintfArgument(position: 3, type: "ld"),
                PrintfArgument(position: 4, type: "lld"),
                PrintfArgument(position: 5, type: "f")
            ]
        )
    }

    @Test
    func directSwiftUILocalizationKeysUseMatchingCatalogs() throws {
        let catalogs = try loadCatalogs()
        let tablesByKey = Dictionary(grouping: catalogs.flatMap { catalog in
            catalog.strings.keys.map { (key: $0, table: catalog.table) }
        }, by: \.key)
        let sourceDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark", directoryHint: .isDirectory)
        let sourceURLs = try FileManager.default.subpathsOfDirectory(atPath: sourceDirectory.path)
            .filter { $0.hasSuffix(".swift") }
            .map { sourceDirectory.appending(path: $0) }
        let expression = try NSRegularExpression(
            pattern: #"\b(?:Text|Button|Label|ProgressView|TextField|SecureField|navigationTitle|alert)\(\s*\"([^\"]+)\"([^\n]*)"#
        )

        for sourceURL in sourceURLs {
            let source = try String(contentsOf: sourceURL, encoding: .utf8)
            let range = NSRange(source.startIndex..<source.endIndex, in: source)
            for match in expression.matches(in: source, range: range) {
                let key = try substring(for: match.range(at: 1), in: source)
                guard let entries = tablesByKey[key] else { continue }
                let tables = Set(entries.map(\.table))
                guard !tables.contains("Localizable") else { continue }

                let callSuffix = try substring(for: match.range(at: 2), in: source)
                let hasMatchingTable = tables.contains { table in
                    callSuffix.contains(#"tableName: "\#(table)""#)
                }
                #expect(
                    hasMatchingTable,
                    "\(sourceURL.lastPathComponent) uses \(key) without its localization table \(tables.sorted())"
                )
            }
        }
    }

    private func loadCatalogs() throws -> [Catalog] {
        // Catalogs live in Resources and next to their features, so search the whole app.
        let appDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark", directoryHint: .isDirectory)
        let catalogURLs = try FileManager.default.subpathsOfDirectory(atPath: appDirectory.path)
            .filter { $0.hasSuffix(".xcstrings") }
            .map { appDirectory.appending(path: $0) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        #expect(Set(catalogURLs.map(\.lastPathComponent)) == Self.expectedCatalogNames)

        return try catalogURLs.map { url in
            let root = try #require(
                JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any],
                "Invalid catalog root: \(url.lastPathComponent)"
            )
            let rawStrings = try #require(
                root["strings"] as? [String: Any],
                "Missing strings object: \(url.lastPathComponent)"
            )
            var strings: [String: CatalogEntry] = [:]

            for (key, rawEntry) in rawStrings {
                let entry = try #require(
                    rawEntry as? [String: Any],
                    "Invalid entry: \(url.lastPathComponent):\(key)"
                )
                let rawLocalizations = entry["localizations"] as? [String: Any] ?? [:]
                var localizations: [String: Localization] = [:]

                for (locale, rawLocalization) in rawLocalizations {
                    guard let localization = rawLocalization as? [String: Any] else { continue }
                    if let stringUnit = Self.stringUnit(in: localization) {
                        localizations[locale] = Localization(units: [nil: stringUnit])
                        continue
                    }
                    let rawPlural = (localization["variations"] as? [String: Any])?["plural"]
                        as? [String: Any] ?? [:]
                    var units: [String?: StringUnit] = [:]
                    for (category, rawVariant) in rawPlural {
                        guard
                            let variant = rawVariant as? [String: Any],
                            let stringUnit = Self.stringUnit(in: variant)
                        else { continue }
                        units[category] = stringUnit
                    }
                    // CLDR requires `other` in every plural rule; without it the entry is incomplete.
                    guard units["other"] != nil else { continue }
                    localizations[locale] = Localization(units: units)
                }

                strings[key] = CatalogEntry(
                    shouldTranslate: entry["shouldTranslate"] as? Bool,
                    localizations: localizations
                )
            }

            return Catalog(
                table: url.deletingPathExtension().lastPathComponent,
                strings: strings
            )
        }
    }

    private static func stringUnit(in localization: [String: Any]) -> StringUnit? {
        guard
            let rawStringUnit = localization["stringUnit"] as? [String: Any],
            let state = rawStringUnit["state"] as? String,
            let value = rawStringUnit["value"] as? String
        else {
            return nil
        }
        return StringUnit(state: state, value: value)
    }

    private func appResourceBundle() throws -> Bundle {
        let testBundle = Bundle(for: LocalizationCatalogBundleMarker.self)
        if testBundle.url(forResource: "en", withExtension: "lproj") != nil {
            return testBundle
        }
        #expect(Bundle.main.url(forResource: "en", withExtension: "lproj") != nil)
        return Bundle.main
    }

    private func printfSignature(in format: String) throws -> [PrintfArgument] {
        let pattern = #"%(?:(\d+)\$)?[-+ #0']*(?:\d+)?(?:\.\d+)?(hh|h|ll|l|q|L|z|t|j)?([@diuoxXfFeEgGaAcCsSpn%])"#
        let expression = try NSRegularExpression(pattern: pattern)
        let range = NSRange(format.startIndex..<format.endIndex, in: format)
        var nextImplicitPosition = 1
        var arguments: [PrintfArgument] = []

        for match in expression.matches(in: format, range: range) {
            let conversion = try substring(for: match.range(at: 3), in: format)
            guard conversion != "%" else { continue }

            let positionRange = match.range(at: 1)
            let position: Int
            if positionRange.location != NSNotFound {
                position = try #require(Int(try substring(for: positionRange, in: format)))
            } else {
                position = nextImplicitPosition
                nextImplicitPosition += 1
            }

            let lengthRange = match.range(at: 2)
            let length = lengthRange.location == NSNotFound
                ? ""
                : try substring(for: lengthRange, in: format)
            arguments.append(PrintfArgument(position: position, type: length + conversion))
        }

        return arguments.sorted {
            ($0.position, $0.type) < ($1.position, $1.type)
        }
    }

    private func substring(for range: NSRange, in string: String) throws -> String {
        let swiftRange = try #require(Range(range, in: string))
        return String(string[swiftRange])
    }
}

private struct Catalog {
    let table: String
    let strings: [String: CatalogEntry]
}

private struct CatalogEntry {
    let shouldTranslate: Bool?
    let localizations: [String: Localization]
}

/// A plain translation is the single unit keyed by `nil`; a plural one has a unit per
/// CLDR category and always includes `other`.
private struct Localization {
    let units: [String?: StringUnit]

    var isPlural: Bool { units[nil] == nil }

    /// The plain value, or the `other` form of a plural.
    var primaryValue: String { (units[nil] ?? units["other"])?.value ?? "" }
}

private struct StringUnit {
    let state: String
    let value: String
}

private struct PrintfArgument: Equatable {
    let position: Int
    let type: String
}
