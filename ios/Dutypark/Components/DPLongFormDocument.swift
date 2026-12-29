import Foundation
import SwiftUI

nonisolated struct DPLongFormListItem: Equatable, Sendable {
    let marker: String
    let text: String
}

nonisolated enum DPLongFormBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case orderedList([DPLongFormListItem])
    case unorderedList([DPLongFormListItem])
    case table(headers: [String], rows: [[String]])
    case separator
}

nonisolated enum DPLongFormMarkdownParser {
    static func parse(_ markdown: String) -> [DPLongFormBlock] {
        let lines = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        var blocks: [DPLongFormBlock] = []
        var index = 0

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                index += 1
                continue
            }

            if let heading = heading(from: trimmed) {
                blocks.append(.heading(level: heading.level, text: heading.text))
                index += 1
                continue
            }

            if isSeparator(trimmed) {
                blocks.append(.separator)
                index += 1
                continue
            }

            if index + 1 < lines.count,
               let headers = tableCells(from: trimmed),
               isTableSeparator(lines[index + 1], expectedColumnCount: headers.count) {
                index += 2
                var rows: [[String]] = []
                while index < lines.count,
                      let row = tableCells(from: lines[index]),
                      !row.isEmpty {
                    rows.append(normalized(row, columnCount: headers.count))
                    index += 1
                }
                blocks.append(.table(headers: headers, rows: rows))
                continue
            }

            if orderedItem(from: trimmed) != nil {
                var items: [DPLongFormListItem] = []
                while index < lines.count,
                      let item = orderedItem(
                        from: lines[index].trimmingCharacters(in: .whitespaces)
                      ) {
                    items.append(item)
                    index += 1
                }
                blocks.append(.orderedList(items))
                continue
            }

            if unorderedItem(from: trimmed) != nil {
                var items: [DPLongFormListItem] = []
                while index < lines.count,
                      let item = unorderedItem(
                        from: lines[index].trimmingCharacters(in: .whitespaces)
                      ) {
                    items.append(item)
                    index += 1
                }
                blocks.append(.unorderedList(items))
                continue
            }

            var paragraphLines = [line.trimmingCharacters(in: .whitespaces)]
            index += 1
            while index < lines.count {
                let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                guard !candidate.isEmpty,
                      heading(from: candidate) == nil,
                      !isSeparator(candidate),
                      orderedItem(from: candidate) == nil,
                      unorderedItem(from: candidate) == nil,
                      !startsTable(at: index, lines: lines)
                else { break }
                paragraphLines.append(candidate)
                index += 1
            }
            blocks.append(.paragraph(paragraphLines.joined(separator: "\n")))
        }

        return blocks
    }

    private static func heading(from line: String) -> (level: Int, text: String)? {
        let prefix = line.prefix { $0 == "#" }
        guard (1...6).contains(prefix.count),
              line.dropFirst(prefix.count).first?.isWhitespace == true
        else { return nil }
        let text = line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : (prefix.count, text)
    }

    private static func orderedItem(from line: String) -> DPLongFormListItem? {
        guard let dot = line.firstIndex(of: "."), dot != line.startIndex else { return nil }
        let number = line[..<dot]
        guard number.allSatisfy(\.isNumber) else { return nil }
        let afterDot = line.index(after: dot)
        guard afterDot < line.endIndex, line[afterDot].isWhitespace else { return nil }
        let text = line[line.index(after: afterDot)...].trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : .init(marker: "\(number).", text: text)
    }

    private static func unorderedItem(from line: String) -> DPLongFormListItem? {
        guard line.count > 2,
              ["-", "*", "+"].contains(String(line.first!)),
              line[line.index(after: line.startIndex)].isWhitespace
        else { return nil }
        let text = line.dropFirst(2).trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : .init(marker: "•", text: text)
    }

    private static func isSeparator(_ line: String) -> Bool {
        let compact = line.filter { !$0.isWhitespace }
        guard compact.count >= 3, let first = compact.first, ["-", "*", "_"].contains(first) else {
            return false
        }
        return compact.allSatisfy { $0 == first }
    }

    private static func startsTable(at index: Int, lines: [String]) -> Bool {
        guard index + 1 < lines.count,
              let headers = tableCells(from: lines[index])
        else { return false }
        return isTableSeparator(lines[index + 1], expectedColumnCount: headers.count)
    }

    private static func tableCells(from line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else { return nil }
        let content = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "|"))
        let cells = content
            .split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        return cells.count >= 2 ? cells : nil
    }

    private static func isTableSeparator(_ line: String, expectedColumnCount: Int) -> Bool {
        guard let cells = tableCells(from: line), cells.count == expectedColumnCount else {
            return false
        }
        return cells.allSatisfy { cell in
            let dashes = cell.replacingOccurrences(of: ":", with: "")
            return dashes.count >= 3 && dashes.allSatisfy { $0 == "-" }
        }
    }

    private static func normalized(_ row: [String], columnCount: Int) -> [String] {
        if row.count == columnCount { return row }
        if row.count > columnCount { return Array(row.prefix(columnCount)) }
        return row + Array(repeating: "", count: columnCount - row.count)
    }
}

nonisolated enum DPLongFormDocumentLayout {
    static let horizontalPadding: CGFloat = 20
    static let verticalPadding: CGFloat = 16

    static func categoryHeading(for type: PolicyType, values: [String]) -> String? {
        guard type == .privacy, values.count == 3, let category = values.first, !category.isEmpty else {
            return nil
        }
        return category
    }
}

nonisolated enum DPLongFormDocumentStyle: Equatable, Sendable {
    case regular
    case compact

    var bodySize: CGFloat { self == .regular ? 16 : 13 }
    var lineSpacing: CGFloat { self == .regular ? 6 : 3 }
    var blockSpacing: CGFloat { self == .regular ? 16 : 9 }
    var listSpacing: CGFloat { self == .regular ? 9 : 5 }
    var contentPadding: CGFloat { self == .regular ? 14 : 9 }
}

nonisolated struct DPPolicyOutline {
    nonisolated struct Article: Identifiable {
        let id: Int
        let text: String
    }

    let blocks: ArraySlice<DPLongFormBlock>
    let dateIndex: Int?
    let articles: [Article]

    init(_ policy: PolicyDTO) {
        let parsed = DPLongFormMarkdownParser.parse(policy.content)
        guard policy.policyType == .terms || policy.policyType == .privacy else {
            blocks = parsed[...]
            dateIndex = nil
            articles = []
            return
        }
        // Keep the source positions stable even when a duplicate title is omitted.
        let body = parsed.dropFirst(Self.hasTitle(parsed.first, type: policy.policyType) ? 1 : 0)
        blocks = body
        articles = body.indices.compactMap { index in
            guard case let .heading(2, text) = body[index] else { return nil }
            return Article(id: index, text: text)
        }
        let preamble = body[..<(articles.first?.id ?? body.endIndex)]
        dateIndex = preamble.indices.first { index in
            guard case let .paragraph(line) = preamble[index] else { return false }
            return !line.contains("\n") && line.hasSuffix(policy.effectiveDate.rawValue)
        }
    }

    private static func hasTitle(_ first: DPLongFormBlock?, type: PolicyType) -> Bool {
        let line: String
        switch first {
        case let .paragraph(text), let .heading(1, text): line = text
        default: return false
        }
        // The server can return the Korean original when a translation is unavailable.
        return ["ko", "en"].contains { language in
            let locale = Locale(identifier: language)
            let title = type == .terms
                ? AppLocalization.string("guest.policy.terms", table: "Guest", locale: locale)
                : AppLocalization.string("guest.policy.privacy", table: "Guest", locale: locale)
            let brand = SettingsLocalization.string("settings.notice.title", locale: locale)
            return line == title || line == "\(brand) \(title)"
        }
    }
}

nonisolated struct DPPolicyContentsState {
    private(set) var isExpanded = false
    private(set) var destination: Int?

    mutating func setExpanded(_ expanded: Bool) -> DPHapticKind? {
        guard expanded != isExpanded else { return nil }
        isExpanded = expanded
        destination = nil
        return .selection
    }

    mutating func jump(to index: Int) -> DPHapticKind? {
        guard isExpanded else { return nil }
        isExpanded = false
        destination = index
        return .routine
    }
}

struct DPPolicyScrollView<Content: View>: View {
    @ViewBuilder var content: (ScrollViewProxy) -> Content

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView { content(proxy) }
        }
    }
}

struct DPLongFormDocument: View {
    private struct ArticleAnchor: Hashable {
        let index: Int
    }

    let policy: PolicyDTO
    let style: DPLongFormDocumentStyle
    let proxy: ScrollViewProxy?
    private let outline: DPPolicyOutline
    @State private var contents = DPPolicyContentsState()

    init(policy: PolicyDTO, style: DPLongFormDocumentStyle = .regular, proxy: ScrollViewProxy? = nil) {
        self.policy = policy
        self.style = style
        self.proxy = proxy
        self.outline = DPPolicyOutline(policy)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: style.blockSpacing) {
            if outline.dateIndex == nil { contentsMenu }
            ForEach(outline.blocks.indices, id: \.self) { index in
                if index == outline.dateIndex, case let .paragraph(date) = outline.blocks[index] {
                    Label(date, systemImage: "calendar")
                        .font(DPTypography.supporting)
                        .foregroundStyle(DPColor.textSecondary)
                    contentsMenu
                } else {
                    blockView(outline.blocks[index], index: index)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
        .task(id: contents.destination) {
            guard let index = contents.destination else { return }
            // The expanded menu must leave the layout before resolving the heading's position.
            await Task.yield()
            guard !Task.isCancelled else { return }
            proxy?.scrollTo(ArticleAnchor(index: index), anchor: .top)
        }
    }

    @ViewBuilder
    private var contentsMenu: some View {
        if proxy != nil && !outline.articles.isEmpty {
            DisclosureGroup(isExpanded: Binding(
                get: { contents.isExpanded },
                set: { expanded in
                    if let feedback = contents.setExpanded(expanded) {
                        DPHapticCenter.shared.emit(feedback)
                    }
                }
            )) {
                VStack(spacing: 0) {
                    ForEach(outline.articles) { article in
                        Divider()
                        Button {
                            if let feedback = contents.jump(to: article.id) {
                                DPHapticCenter.shared.emit(feedback)
                            }
                        } label: {
                            HStack {
                                articleTitle(article.text, inMenu: true)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(DPColor.textMuted)
                            }
                            .frame(minHeight: DPSize.minimumTouchTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } label: {
                HStack {
                    Image(systemName: "list.bullet").foregroundStyle(DPColor.accent)
                    Text(verbatim: GuestLocalization.text("policy.toc.title"))
                        .font(DPFont.bold(size: 15, relativeTo: .subheadline))
                    Text(verbatim: GuestLocalization.format("policy.toc.count", Int64(outline.articles.count)))
                        .font(DPTypography.caption)
                        .foregroundStyle(DPColor.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: DPSize.minimumTouchTarget)
            }
            .tint(DPColor.textSecondary)
            .padding(.horizontal, DPSpacing.compact)
            .overlay(RoundedRectangle(cornerRadius: DPRadius.standard).stroke(DPColor.borderPrimary))
        }
    }

    private func articleTitle(_ text: String, inMenu: Bool) -> some View {
        var title = inlineMarkdown(text)
        if let digit = title.characters.firstIndex(where: \.isNumber),
           let space = title.characters[digit...].firstIndex(where: \.isWhitespace) {
            var attributes = AttributeContainer()
            attributes.foregroundColor = DPColor.accent
            attributes.font = DPFont.bold(size: inMenu ? 13 : 14, relativeTo: .subheadline)
            title[..<space].mergeAttributes(attributes)
        }
        return Text(title)
            .font(inMenu ? DPFont.bold(size: 14, relativeTo: .subheadline) : DPTypography.sectionTitle)
            .foregroundStyle(DPColor.textPrimary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, DPSpacing.extraSmall)
    }

    @ViewBuilder
    private func blockView(_ block: DPLongFormBlock, index: Int) -> some View {
        switch block {
        case let .heading(2, text) where !outline.articles.isEmpty:
            VStack(alignment: .leading, spacing: DPSpacing.medium) {
                Divider()
                articleTitle(text, inMenu: false)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("dp.longForm.heading.\(index)")
            }
            .id(ArticleAnchor(index: index))

        case let .heading(level, text):
            Text(inlineMarkdown(text))
                .font(headingFont(level: level))
                .foregroundStyle(DPColor.textPrimary)
                .lineSpacing(style.lineSpacing / 2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("dp.longForm.heading.\(index)")

        case let .paragraph(text):
            readableText(text)
                .accessibilityIdentifier("dp.longForm.paragraph.\(index)")

        case let .orderedList(items), let .unorderedList(items):
            Grid(
                alignment: .leading,
                horizontalSpacing: style == .regular ? 8 : 5,
                verticalSpacing: style.listSpacing
            ) {
                ForEach(Array(items.enumerated()), id: \.offset) { itemIndex, item in
                    listRow(item)
                        .accessibilityIdentifier("dp.longForm.list.\(index).\(itemIndex)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

        case let .table(headers, rows):
            VStack(alignment: .leading, spacing: style.listSpacing) {
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    tableRow(headers: headers, values: row)
                        .accessibilityIdentifier("dp.longForm.table.\(index).row.\(rowIndex)")
                }
            }

        case .separator:
            Divider().overlay(DPColor.borderPrimary)
        }
    }

    private func readableText(_ text: String) -> some View {
        Text(inlineMarkdown(text))
            .font(bodyFont)
            .foregroundStyle(DPColor.textSecondary)
            .lineSpacing(style.lineSpacing)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func listRow(_ item: DPLongFormListItem) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(item.marker)
                .font(bodyFont)
                .foregroundStyle(DPColor.textMuted)
                .gridColumnAlignment(.trailing)
                .accessibilityHidden(true)
            readableText(item.text)
                .gridColumnAlignment(.leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.marker) \(plainText(item.text))")
    }

    private func tableRow(headers: [String], values: [String]) -> some View {
        let heading = DPLongFormDocumentLayout.categoryHeading(for: policy.policyType, values: values)
        return VStack(alignment: .leading, spacing: style.listSpacing) {
            if let heading {
                Text(inlineMarkdown(heading))
                    .font(DPFont.bold(size: style.bodySize, relativeTo: .body))
                    .foregroundStyle(DPColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, DPSpacing.small)
                    .overlay(alignment: .leading) {
                        Capsule().fill(DPColor.accent).frame(width: 3)
                    }
                    .accessibilityLabel(Text(verbatim: [plainText(headers[0]), plainText(heading)].joined(separator: " ")))
                Divider()
            }
            ForEach(headers.indices.dropFirst(heading == nil ? 0 : 1), id: \.self) { column in
                let value = column < values.count ? values[column] : ""
                if !value.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(inlineMarkdown(headers[column]))
                            .font(tableLabelFont)
                            .foregroundStyle(DPColor.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        readableText(value)
                    }
                }
            }
        }
        .padding(style.contentPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DPColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.standard)
                .stroke(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
        }
        .accessibilityElement(children: .combine)
    }

    private var bodyFont: Font {
        style == .regular
            ? DPFont.light(size: style.bodySize, relativeTo: .body)
            : DPFont.light(size: style.bodySize, relativeTo: .caption)
    }

    private var tableLabelFont: Font {
        style == .regular
            ? DPFont.bold(size: 12, relativeTo: .caption)
            : DPFont.bold(size: 11, relativeTo: .caption2)
    }

    private func headingFont(level: Int) -> Font {
        if style == .compact {
            return DPFont.bold(size: level <= 2 ? 14 : 13, relativeTo: .subheadline)
        }
        switch level {
        case 1: return DPTypography.sectionTitle
        case 2: return DPTypography.heading
        default: return DPFont.bold(size: 16, relativeTo: .body)
        }
    }

    private func inlineMarkdown(_ value: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        return (try? AttributedString(markdown: value, options: options)) ?? AttributedString(value)
    }

    private func plainText(_ value: String) -> String {
        String(inlineMarkdown(value).characters)
    }
}
