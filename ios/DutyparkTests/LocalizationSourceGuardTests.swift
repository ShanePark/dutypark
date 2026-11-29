import Foundation
import Testing

/// Guards that keep UI copy in shared/i18n: every literal key the app looks up must exist in
/// the table its call resolves to, and Korean text must not be hard-coded in the app sources.
struct LocalizationSourceGuardTests {
    /// Sources that may contain Hangul outside comments and `#if DEBUG` fixtures, with the exact
    /// Hangul runs each may contain (`nil`: any). UI copy never belongs here: add it to
    /// shared/i18n/messages/*.json instead (shared/i18n/README.md).
    private static let hangulAllowlist: [String: (reason: String, runs: Set<String>?)] = [
        "Core/ContentFilter/ContentFilterStore.swift": (
            "content-filter word list used when the server list is unavailable", nil
        ),
        "Features/Settings/SettingsViewModel.swift": (
            "endonym: the Korean language option reads 한국어 in every locale", ["한국어"]
        ),
        "Features/Auth/NativeOAuthClient.swift": (
            "matches the Korean cancellation text of system OAuth errors", ["사용자가", "취소했습니다", "취소함"]
        ),
        "Features/Notifications/NotificationPresentation.swift": (
            "Korean grammar: picks the 으로/로 particle to choose between two catalog keys", ["으로", "로"]
        ),
        "Components/DPCalendarSpanRibbon.swift": (
            "hidden sample text that reserves the title's minimum width", ["가나"]
        ),
        "Features/Settings/ProfilePhotoCropView.swift": (
            "TODO(i18n): photo size errors are hard-coded per language; move them to the Settings table",
            ["사진이", "너무", "큽니다", "이하의", "사진을", "선택해", "주세요", "사진", "크기를", "확인하지", "못했습니다", "다른"]
        )
    ]

    /// Literal keys known to be missing from their table, per source. Fix rather than add.
    private static let knownMissingKeys: [String: (reason: String, keys: Set<String>)] = [:]

    /// SwiftUI initializers and modifiers whose first literal argument is a `LocalizedStringKey`.
    private static let swiftUILookups: Set<String> = [
        "Text", "Button", "Label", "Toggle", "TextField", "SecureField", "Picker", "ProgressView",
        "Section", "Menu", "Link", "navigationTitle", "alert", "confirmationDialog",
        "LocalizedStringKey", "LocalizedStringResource"
    ]

    @Test
    func literalLocalizationKeysExistInTheirTables() throws {
        let catalogs = try loadCatalogKeys()
        let sources = try loadSources()
        let helpers = discoverHelpers(in: sources)
        #expect(helpers.count >= 30, "Expected to discover the app's localization helpers")

        var missing: [String] = []
        var knownStillMissing = Set<String>()
        var checked = 0
        for source in sources {
            for use in keyUses(in: source, helpers: helpers) {
                checked += 1
                guard let keys = catalogs[use.table] else {
                    missing.append("\(source.path):\(use.line) \"\(use.key)\" names unknown table \(use.table)")
                    continue
                }
                guard !keys.contains(use.key) else { continue }
                if Self.knownMissingKeys[source.path]?.keys.contains(use.key) == true {
                    knownStillMissing.insert("\(source.path): \(use.key)")
                } else {
                    missing.append("\(source.path):\(use.line) \"\(use.key)\" is missing from \(use.table)")
                }
            }
        }

        #expect(checked > 900, "The scan found only \(checked) literal keys")
        #expect(
            missing.isEmpty,
            "Add these keys to shared/i18n/messages/*.json and run `npm run i18n`:\n\(missing.sorted().joined(separator: "\n"))"
        )
        let stale = Self.knownMissingKeys.flatMap { path, entry in entry.keys.map { "\(path): \($0)" } }
            .filter { !knownStillMissing.contains($0) }
        #expect(stale.isEmpty, "Remove these from knownMissingKeys: \(stale.sorted())")
    }

    @Test
    func hardCodedKoreanAppearsOnlyInAllowlistedSources() throws {
        var failures: [String] = []
        var found: [String: Set<String>] = [:]
        for source in try loadSources() {
            let allowed = Self.hangulAllowlist[source.path]
            for (line, runs) in hangulRuns(in: source) {
                found[source.path, default: []].formUnion(runs)
                guard let allowed else {
                    failures.append("\(source.path):\(line) \(runs.joined(separator: " "))")
                    continue
                }
                let unexpected = allowed.runs.map { set in runs.filter { !set.contains($0) } } ?? []
                if !unexpected.isEmpty {
                    failures.append("\(source.path):\(line) \(unexpected.joined(separator: " "))")
                }
            }
        }

        #expect(
            failures.isEmpty,
            "Move UI copy to shared/i18n/messages/*.json (shared/i18n/README.md):\n\(failures.joined(separator: "\n"))"
        )
        let stale = Self.hangulAllowlist.flatMap { path, entry -> [String] in
            let runs = found[path] ?? []
            guard let allowed = entry.runs else { return runs.isEmpty ? [path] : [] }
            return allowed.subtracting(runs).map { "\(path): \($0)" }
        }
        #expect(stale.isEmpty, "Remove these from hangulAllowlist: \(stale.sorted())")
    }

    @Test
    func scannerSkipsCommentsDynamicKeysAndDebugFixtures() throws {
        let source = SwiftSource(path: "Sample.swift", text: #"""
        func sampleLocalized(_ key: String) -> String {
            AppLocalization.string(key, table: "Home")
        }
        enum SampleLocalization {
            static func text(_ key: String) -> String { sampleLocalized(key) }
            static let a = text("sample.inType")
        }
        let b = sampleLocalized("sample.literal") // sampleLocalized("sample.lineComment") 가
        /* sampleLocalized("sample.blockComment") /* nested */ 나 */
        let c = SampleLocalization.text(flag ? "sample.yes" : "sample.no")
        let d = sampleLocalized("sample.\(name)") + sampleLocalized("sample." + name)
        let e = Text("sample.text", tableName: "Team") + Text("sample.default") + Text("Hello")
        let f = "다\(sampleLocalized("sample.interpolated"))라"
        #if DEBUG
        let g = "마"
        #else
        let h = "바"
        #endif
        """#)
        let helpers = discoverHelpers(in: [source])
        #expect(helpers.map(\.name).sorted() == ["sampleLocalized", "text"])
        #expect(helpers.allSatisfy { $0.table == "Home" })

        let uses = keyUses(in: source, helpers: helpers).map { "\($0.table)/\($0.key)" }
        #expect(uses == [
            "Home/sample.inType",
            "Home/sample.literal",
            "Home/sample.yes",
            "Home/sample.no",
            "Team/sample.text",
            "Localizable/sample.default",
            "Home/sample.interpolated"
        ])
        #expect(hangulRuns(in: source).map(\.runs) == [["다", "라"], ["바"]])
    }

    // MARK: - Key uses

    private struct KeyUse {
        let key: String
        let table: String
        let line: Int
    }

    private func keyUses(in source: SwiftSource, helpers: [Helper]) -> [KeyUse] {
        // A call, or a modifier chained after `)` or a line break; `value.name(` is never a helper.
        let call = regex(#"(?<![\w$.])(\.?)((?:[A-Z]\w*\.)*[A-Za-z_]\w*)\(\s*"#)
        let literal = regex(#"^(?:localized:\s*)?"([^"\\\n]*)"\s*[,)]"#)
        let ternary = regex(#"^[^"()?\n]+\?\s*"([^"\\\n]*)"\s*:\s*"([^"\\\n]*)"\s*[,)]"#)
        let tableArgument = regex(#"\btable:\s*"(\w+)""#)
        let tableNameArgument = regex(#"\btableName:\s*"(\w+)""#)
        let keyShaped = regex(#"^[a-z][A-Za-z0-9]*(?:\.[A-Za-z0-9_]+)+$"#)
        let code = source.code as NSString
        var uses: [KeyUse] = []

        for match in call.matches(in: source.code, range: NSRange(location: 0, length: code.length)) {
            let hasDot = match.range(at: 1).length > 0
            let callee = code.substring(with: match.range(at: 2))
            let argumentStart = match.range.upperBound
            let rest = code.substring(with: NSRange(location: argumentStart, length: min(code.length - argumentStart, 400)))
            let restRange = NSRange(location: 0, length: (rest as NSString).length)
            let keys: [String]
            if let found = literal.firstMatch(in: rest, range: restRange) {
                keys = [(rest as NSString).substring(with: found.range(at: 1))]
            } else if let found = ternary.firstMatch(in: rest, range: restRange) {
                keys = [1, 2].map { (rest as NSString).substring(with: found.range(at: $0)) }
            } else {
                continue
            }
            let arguments = source.callArguments(from: argumentStart)
            let explicitTable = firstCapture(of: tableArgument, in: arguments)
            let line = source.line(at: argumentStart)
            let name = callee.split(separator: ".").last.map(String.init) ?? callee
            let table: String?

            let takesTable = name == "LocalizedStringResource" || callee == "String" && rest.hasPrefix("localized:")
            if let tableName = firstCapture(of: tableNameArgument, in: arguments) {
                table = tableName
            } else if takesTable, let explicitTable {
                table = explicitTable
            } else if Self.swiftUILookups.contains(name) || takesTable {
                // Without a table the key resolves in Localizable; literal text that is not key-shaped is verbatim copy.
                table = keys.allSatisfy { firstCapture(of: keyShaped, in: $0, group: 0, whole: true) != nil }
                    ? "Localizable"
                    : nil
            } else if callee == "AppLocalization.string" || callee == "AppLocalization.format" {
                table = explicitTable
            } else if !hasDot, let helper = resolve(callee, in: source, at: argumentStart, helpers: helpers) {
                table = helper.overridable ? explicitTable ?? helper.table : helper.table
            } else {
                table = nil
            }
            guard let table else { continue }
            uses += keys.map { KeyUse(key: $0, table: table, line: line) }
        }
        return uses
    }

    // MARK: - Helpers

    /// A function whose first parameter (`_ key: String`) is a key it looks up in one fixed table.
    private struct Helper {
        let path: String
        let typeName: String?
        let name: String
        let isPrivate: Bool
        let table: String
        /// The helper takes a `table:` argument with a default.
        let overridable: Bool
    }

    private struct HelperDeclaration {
        let path: String
        let typeName: String?
        let name: String
        let parameter: String
        let isPrivate: Bool
        let signature: String
        let body: String
        let offset: Int
    }

    private func discoverHelpers(in sources: [SwiftSource]) -> [Helper] {
        let declaration = regex(#"(?m)^([^\n]*?)\bfunc\s+(\w+)\s*(?:<[^>{]*>)?\(\s*_\s+(\w+)\s*:\s*String\s*[,)]"#)
        let defaultTable = regex(#"\btable:\s*String\s*=\s*"(\w+)""#)
        let staticTable = regex(#"\bstatic\s+let\s+table\s*=\s*"(\w+)""#)

        var declarations: [HelperDeclaration] = []
        for source in sources {
            let code = source.code as NSString
            for match in declaration.matches(in: source.code, range: NSRange(location: 0, length: code.length)) {
                guard let (signature, body) = source.signatureAndBody(from: match.range.upperBound) else { continue }
                let modifiers = code.substring(with: match.range(at: 1))
                declarations.append(HelperDeclaration(
                    path: source.path,
                    typeName: source.enclosingTypes(at: match.range.location).first,
                    name: code.substring(with: match.range(at: 2)),
                    parameter: code.substring(with: match.range(at: 3)),
                    isPrivate: modifiers.contains("private"),
                    signature: signature,
                    body: body,
                    offset: match.range.location
                ))
            }
        }

        var helpers: [Helper] = []
        var pending = declarations
        // Helpers may delegate to other helpers, so resolve until nothing changes.
        while true {
            var unresolved: [HelperDeclaration] = []
            for item in pending {
                let source = sources.first { $0.path == item.path }
                let lookup = #"AppLocalization\.(?:string|format)\(\s*"# + item.parameter + #"\s*,\s*table:\s*"#
                var table: String?
                var overridable = false
                if let direct = firstCapture(of: regex(lookup + #""(\w+)""#), in: item.body) {
                    table = direct
                } else if firstCapture(of: regex(lookup + #"table\b"#), in: item.body, group: 0) != nil {
                    if let fallback = firstCapture(of: defaultTable, in: item.signature) {
                        table = fallback
                        overridable = true
                    } else if let source {
                        table = firstCapture(of: staticTable, in: source.code)
                    }
                } else if let source {
                    let delegation = regex(#"(?<![\w$.])((?:[A-Z]\w*\.)*[a-z]\w*)\(\s*"# + item.parameter + #"\s*[,)]"#)
                    let body = item.body as NSString
                    table = delegation.matches(in: item.body, range: NSRange(location: 0, length: body.length))
                        .lazy
                        .compactMap { self.resolve(body.substring(with: $0.range(at: 1)), in: source, at: item.offset, helpers: helpers) }
                        .first?.table
                }
                if let table {
                    helpers.append(Helper(
                        path: item.path, typeName: item.typeName, name: item.name,
                        isPrivate: item.isPrivate, table: table, overridable: overridable
                    ))
                } else {
                    unresolved.append(item)
                }
            }
            if unresolved.count == pending.count { break }
            pending = unresolved
        }
        return helpers
    }

    /// Resolves a call the way Swift would for these helpers: `Type.name` by type, a bare name
    /// by the enclosing types, then the file, then a unique global function.
    private func resolve(_ callee: String, in source: SwiftSource, at offset: Int, helpers: [Helper]) -> Helper? {
        var parts = callee.split(separator: ".").map(String.init)
        let name = parts.removeLast()
        let enclosing = source.enclosingTypes(at: offset)
        let named = helpers.filter { $0.name == name }
        var candidates: [Helper] = []
        if let qualifier = parts.last {
            let typeName = qualifier == "Self" ? enclosing.first : qualifier
            candidates = named.filter { $0.typeName == typeName }
        } else {
            for type in enclosing where candidates.isEmpty {
                candidates = named.filter { $0.typeName == type }
            }
            if candidates.isEmpty {
                candidates = named.filter { $0.typeName == nil && $0.path == source.path }
            }
            if candidates.isEmpty {
                candidates = named.filter { $0.typeName == nil && !$0.isPrivate }
            }
        }
        guard let first = candidates.first,
              candidates.allSatisfy({ $0.table == first.table && $0.overridable == first.overridable })
        else { return nil }
        return first
    }

    // MARK: - Hangul

    private func hangulRuns(in source: SwiftSource) -> [(line: Int, runs: [String])] {
        source.code.components(separatedBy: "\n").enumerated().compactMap { index, text in
            let line = index + 1
            guard !source.debugLines.contains(line) else { return nil }
            var runs: [String] = []
            var current = ""
            for scalar in text.unicodeScalars {
                if Self.isHangul(scalar) {
                    current.unicodeScalars.append(scalar)
                } else if !current.isEmpty {
                    runs.append(current)
                    current = ""
                }
            }
            if !current.isEmpty { runs.append(current) }
            return runs.isEmpty ? nil : (line, runs)
        }
    }

    private static func isHangul(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7A3: true
        default: false
        }
    }

    // MARK: - Loading

    private static let appDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "Dutypark", directoryHint: .isDirectory)

    private func loadSources() throws -> [SwiftSource] {
        let paths = try FileManager.default.subpathsOfDirectory(atPath: Self.appDirectory.path)
            .filter { $0.hasSuffix(".swift") }
            .sorted()
        #expect(paths.count > 100, "Expected the app sources in \(Self.appDirectory.path)")
        return try paths.map { path in
            SwiftSource(path: path, text: try String(contentsOf: Self.appDirectory.appending(path: path), encoding: .utf8))
        }
    }

    private func loadCatalogKeys() throws -> [String: Set<String>] {
        let paths = try FileManager.default.subpathsOfDirectory(atPath: Self.appDirectory.path)
            .filter { $0.hasSuffix(".xcstrings") }
        var tables: [String: Set<String>] = [:]
        for path in paths {
            let url = Self.appDirectory.appending(path: path)
            let root = try #require(
                JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any],
                "Invalid catalog root: \(path)"
            )
            let strings = try #require(root["strings"] as? [String: Any], "Missing strings object: \(path)")
            tables[url.deletingPathExtension().lastPathComponent] = Set(strings.keys)
        }
        #expect(tables.count >= 15)
        return tables
    }

    // MARK: - Regex utilities

    private func regex(_ pattern: String) -> NSRegularExpression {
        // The patterns are constants; an invalid one is a bug in this file.
        try! NSRegularExpression(pattern: pattern)
    }

    private func firstCapture(
        of expression: NSRegularExpression,
        in text: String,
        group: Int = 1,
        whole: Bool = false
    ) -> String? {
        let string = text as NSString
        let range = NSRange(location: 0, length: string.length)
        guard let match = expression.firstMatch(in: text, range: range) else { return nil }
        if whole && match.range != range { return nil }
        return string.substring(with: match.range(at: group))
    }
}

/// A Swift source with comments blanked out (`code`) and, additionally, string contents blanked
/// out (`skeleton`, for matching braces and parentheses). Both keep every UTF-16 offset and line.
private struct SwiftSource {
    let path: String
    let code: String
    let skeleton: String
    /// 1-based lines inside an active `#if DEBUG` branch: fixtures and previews that never ship.
    let debugLines: Set<Int>
    private let skeletonUnits: [UInt16]
    private let lineStarts: [Int]
    private let typeRanges: [(name: String, range: Range<Int>)]

    init(path: String, text: String) {
        self.path = path
        var lexer = SwiftLexer(units: Array(text.utf16))
        lexer.lexCode(stopAtUnmatchedParenthesis: false)
        code = String(decoding: lexer.code, as: UTF16.self)
        skeleton = String(decoding: lexer.skeleton, as: UTF16.self)
        skeletonUnits = lexer.skeleton

        var starts = [0]
        for (index, unit) in lexer.code.enumerated() where unit == 0x0A { starts.append(index + 1) }
        lineStarts = starts

        var debugLines = Set<Int>()
        var branches: [Bool] = []
        for (index, line) in code.components(separatedBy: "\n").enumerated() {
            let directive = line.trimmingCharacters(in: .whitespaces)
            if directive.hasPrefix("#if ") {
                branches.append(directive.dropFirst(4).trimmingCharacters(in: .whitespaces) == "DEBUG")
            } else if directive.hasPrefix("#elseif"), !branches.isEmpty {
                branches[branches.count - 1] = false
            } else if directive.hasPrefix("#else"), !branches.isEmpty {
                branches[branches.count - 1] = false
            } else if directive.hasPrefix("#endif"), !branches.isEmpty {
                branches.removeLast()
            } else if branches.contains(true) {
                debugLines.insert(index + 1)
            }
        }
        self.debugLines = debugLines

        let header = try! NSRegularExpression(
            pattern: #"\b(?:enum|struct|class|actor|extension|protocol)\s+([A-Za-z_][\w.]*)"#
        )
        let skeletonString = skeleton as NSString
        var ranges: [(String, Range<Int>)] = []
        for match in header.matches(in: skeleton, range: NSRange(location: 0, length: skeletonString.length)) {
            let name = skeletonString.substring(with: match.range(at: 1))
            guard !["func", "var", "let"].contains(name),
                  let open = Self.firstOpeningBrace(in: lexer.skeleton, from: match.range.upperBound),
                  let close = Self.matchingClose(in: lexer.skeleton, from: open)
            else { continue }
            ranges.append((String(name.split(separator: ".").last ?? ""), open..<close))
        }
        typeRanges = ranges
    }

    func line(at offset: Int) -> Int {
        var low = 0
        var high = lineStarts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if lineStarts[mid] <= offset { low = mid } else { high = mid - 1 }
        }
        return low + 1
    }

    /// Enclosing type names, innermost first.
    func enclosingTypes(at offset: Int) -> [String] {
        typeRanges.filter { $0.range.contains(offset) }
            .sorted { $0.range.count < $1.range.count }
            .map(\.name)
    }

    /// The text of a call's arguments, from just after its `(` to the matching `)`.
    func callArguments(from offset: Int) -> String {
        var depth = 0
        var index = offset
        while index < skeletonUnits.count {
            switch skeletonUnits[index] {
            case 0x28: depth += 1
            case 0x29:
                if depth == 0 { return substring(from: offset, to: index) }
                depth -= 1
            default: break
            }
            index += 1
        }
        return substring(from: offset, to: skeletonUnits.count)
    }

    /// For a function declared just before `offset`: its remaining signature and its body.
    func signatureAndBody(from offset: Int) -> (signature: String, body: String)? {
        guard let open = Self.firstOpeningBrace(in: skeletonUnits, from: offset),
              let close = Self.matchingClose(in: skeletonUnits, from: open)
        else { return nil }
        return (substring(from: offset, to: open), substring(from: open, to: close))
    }

    private func substring(from start: Int, to end: Int) -> String {
        (code as NSString).substring(with: NSRange(location: start, length: end - start))
    }

    private static func firstOpeningBrace(in units: [UInt16], from offset: Int) -> Int? {
        var depth = 0
        for index in offset..<units.count {
            switch units[index] {
            case 0x28: depth += 1
            case 0x29: depth -= 1
            case 0x7B where depth <= 0: return index
            case 0x3B where depth <= 0: return nil
            default: break
            }
        }
        return nil
    }

    private static func matchingClose(in units: [UInt16], from open: Int) -> Int? {
        var depth = 0
        for index in open..<units.count {
            if units[index] == 0x7B { depth += 1 }
            if units[index] == 0x7D {
                depth -= 1
                if depth == 0 { return index }
            }
        }
        return nil
    }
}

/// Blanks comments in `code`, and comments plus string contents in `skeleton`. Interpolated
/// code inside strings stays in the skeleton so its parentheses still balance.
private struct SwiftLexer {
    let units: [UInt16]
    var code: [UInt16]
    var skeleton: [UInt16]
    var index = 0

    init(units: [UInt16]) {
        self.units = units
        code = units
        skeleton = units
    }

    private static let space: UInt16 = 0x20
    private static let newline: UInt16 = 0x0A
    private static let quote: UInt16 = 0x22
    private static let hash: UInt16 = 0x23
    private static let slash: UInt16 = 0x2F
    private static let star: UInt16 = 0x2A
    private static let backslash: UInt16 = 0x5C
    private static let openParenthesis: UInt16 = 0x28
    private static let closeParenthesis: UInt16 = 0x29

    private func unit(_ offset: Int = 0) -> UInt16? {
        index + offset < units.count ? units[index + offset] : nil
    }

    private mutating func blankComment(_ position: Int) {
        guard units[position] != Self.newline else { return }
        code[position] = Self.space
        skeleton[position] = Self.space
    }

    private mutating func blankString(_ position: Int) {
        guard units[position] != Self.newline else { return }
        skeleton[position] = Self.space
    }

    mutating func lexCode(stopAtUnmatchedParenthesis: Bool) {
        var depth = 0
        while let current = unit() {
            if current == Self.slash, unit(1) == Self.slash {
                while let next = unit(), next != Self.newline {
                    blankComment(index)
                    index += 1
                }
            } else if current == Self.slash, unit(1) == Self.star {
                var nesting = 0
                repeat {
                    if unit() == Self.slash, unit(1) == Self.star {
                        nesting += 1
                        blankComment(index)
                        blankComment(index + 1)
                        index += 2
                    } else if unit() == Self.star, unit(1) == Self.slash {
                        nesting -= 1
                        blankComment(index)
                        blankComment(index + 1)
                        index += 2
                    } else {
                        blankComment(index)
                        index += 1
                    }
                } while nesting > 0 && unit() != nil
            } else if current == Self.hash, rawStringStart() != nil {
                lexRawString()
            } else if current == Self.quote {
                lexString()
            } else if stopAtUnmatchedParenthesis, current == Self.openParenthesis {
                depth += 1
                index += 1
            } else if stopAtUnmatchedParenthesis, current == Self.closeParenthesis {
                if depth == 0 { return }
                depth -= 1
                index += 1
            } else {
                index += 1
            }
        }
    }

    private func isTripleQuote(at offset: Int = 0) -> Bool {
        unit(offset) == Self.quote && unit(offset + 1) == Self.quote && unit(offset + 2) == Self.quote
    }

    private mutating func lexString() {
        let multiline = isTripleQuote()
        index += multiline ? 3 : 1
        while let current = unit() {
            if current == Self.backslash {
                if unit(1) == Self.openParenthesis {
                    blankString(index)
                    index += 2
                    lexCode(stopAtUnmatchedParenthesis: true)
                    index += 1
                } else {
                    blankString(index)
                    if index + 1 < units.count { blankString(index + 1) }
                    index += 2
                }
            } else if multiline ? isTripleQuote() : current == Self.quote {
                index += multiline ? 3 : 1
                return
            } else if !multiline && current == Self.newline {
                return
            } else {
                blankString(index)
                index += 1
            }
        }
    }

    /// The number of `#` before an opening quote, when a raw string starts here.
    private func rawStringStart() -> Int? {
        var count = 0
        while unit(count) == Self.hash { count += 1 }
        return unit(count) == Self.quote ? count : nil
    }

    private mutating func lexRawString() {
        guard let hashes = rawStringStart() else { return }
        index += hashes
        let multiline = isTripleQuote()
        index += multiline ? 3 : 1
        while unit() != nil {
            let closes = multiline ? isTripleQuote() : unit() == Self.quote
            let quoteLength = multiline ? 3 : 1
            if closes, (0..<hashes).allSatisfy({ unit(quoteLength + $0) == Self.hash }) {
                index += quoteLength + hashes
                return
            }
            blankString(index)
            index += 1
        }
    }
}
