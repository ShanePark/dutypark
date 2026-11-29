import SwiftUI
import UIKit

/// One person, drawn as a tag: their photo and their name.
///
/// A tag names somebody, and a bare name is slow to recognise among several. Every
/// other surface that names a person shows their face, so tags carry one too, and
/// they carry the same one everywhere — a member reads identically in a calendar
/// cell, on a to-do card and in a detail sheet.
nonisolated struct DPMemberTagItem: Identifiable, Equatable, Sendable {
    let memberID: MemberID?
    let name: String
    let hasProfilePhoto: Bool
    let profilePhotoVersion: Int64
    let isAuthor: Bool
    /// A role that sets this member apart among the others, such as a to-do's assignee:
    /// the chip wears a check badge and the role is spoken after the name. `nil` for a plain tag.
    let highlightRole: String?

    /// Tags can arrive without a member id — a schedule remembers who tagged it by
    /// name once that account is gone — so identity falls back to the name.
    var id: String { memberID.map(String.init) ?? "name:\(name)" }

    init(
        memberID: MemberID?,
        name: String,
        hasProfilePhoto: Bool = false,
        profilePhotoVersion: Int64 = 0,
        isAuthor: Bool = false,
        highlightRole: String? = nil
    ) {
        self.memberID = memberID
        self.name = name
        self.hasProfilePhoto = hasProfilePhoto
        self.profilePhotoVersion = profilePhotoVersion
        self.isAuthor = isAuthor
        self.highlightRole = highlightRole
    }

    init(_ member: MemberDTO) {
        self.init(
            memberID: member.id,
            name: member.name,
            hasProfilePhoto: member.hasProfilePhoto,
            profilePhotoVersion: member.profilePhotoVersion
        )
    }

    init(_ member: MemberPreviewDTO) {
        self.init(
            memberID: member.id,
            name: member.name,
            hasProfilePhoto: member.hasProfilePhoto,
            profilePhotoVersion: member.profilePhotoVersion
        )
    }
}

/// How much room the surface can spare for a tag.
nonisolated enum DPMemberTagSize: Sendable {
    /// A calendar month cell: a few points of height, several tags competing for it.
    case micro
    /// A list card, where a tag sits beside other supporting text.
    case compact
    /// A detail sheet, where the tag is content rather than a hint.
    case regular

    var avatarDiameter: CGFloat {
        switch self {
        case .micro: 12
        case .compact: 16
        case .regular: 20
        }
    }

    var fontSize: CGFloat {
        switch self {
        case .micro: 9
        case .compact: 11
        case .regular: 12
        }
    }

    var relativeTextStyle: Font.TextStyle {
        switch self {
        case .micro: .caption2
        case .compact: .caption2
        case .regular: .caption
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .micro: 3
        case .compact: 5
        case .regular: 6
        }
    }

    var verticalPadding: CGFloat {
        switch self {
        case .micro: 1
        case .compact: 2
        case .regular: 3
        }
    }

    var spacing: CGFloat {
        switch self {
        case .micro: 2
        case .compact: 3
        case .regular: 4
        }
    }

    /// A month cell cannot hold a full name next to two others, so it shows just
    /// enough of one to tell the tags apart. Wider surfaces show the whole name.
    var nameCharacterLimit: Int? {
        switch self {
        case .micro: 2
        case .compact, .regular: nil
        }
    }
}

nonisolated enum DPMemberTagPresentation {
    /// Shortens a name only when it would not fit, so a name already short enough
    /// never gains an ellipsis it does not need. A name too long for the limit shows its
    /// initials when it has them, as the web's `calendarTagLabel` does.
    static func displayName(_ name: String, limit: Int?) -> String {
        guard let limit, limit > 0 else { return name }
        let characters = Array(name)
        guard characters.count > limit + 1 else { return name }
        return MemberNameInitials.initials(for: name) ?? String(characters.prefix(limit)) + "…"
    }

    static func accessibilityLabel(for item: DPMemberTagItem, locale: Locale? = nil) -> String {
        let name = item.isAuthor
            ? AppLocalization.format("memberTag.author", table: "Localizable", arguments: [item.name], locale: locale)
            : item.name
        guard let role = item.highlightRole else { return name }
        return AppLocalization.format("todo.chip.accessibilityLabel", table: "Todo", arguments: [name, role], locale: locale)
    }

    /// The photo the tag draws, versioned so a changed photo defeats the year-long
    /// cache the endpoint asks for.
    static func profilePhotoURL(memberID: MemberID, version: Int64) -> URL {
        AppConfiguration.apiBaseURL
            .appending(path: "members/\(memberID)/profile-photo")
            .appending(queryItems: [
                URLQueryItem(name: "thumbnail", value: "true"),
                URLQueryItem(name: "v", value: String(version)),
            ])
    }
}

/// Tag colours. A calendar duty fill is the same in light and dark, so a chip drawn on
/// it uses fixed colours (the web's `rgba(255,255,255,.72)` / `#374151`).
///
/// The surface is the web's "A" gloss: a gradient lit slightly from above, a hairline top
/// highlight and a faint shadow just below.
nonisolated enum DPMemberTagPalette {
    /// Averages the web's flat `rgba(255,255,255,.72)`, so the fill contract holds.
    static let fillGradientTop = Color(white: 1, opacity: 0.84)
    static let fillGradientBottom = Color(white: 1, opacity: 0.62)
    static let fillBorder = Color(red: 31 / 255, green: 41 / 255, blue: 55 / 255).opacity(0.14)
    static let fillForeground = Color(red: 55 / 255, green: 65 / 255, blue: 81 / 255)
    static let fillHighlight = Color(white: 1, opacity: 0.95)

    /// `--dp-bg-card` in light at the top, 5% toward `#0F172A` at the bottom; in dark,
    /// 12% toward white at the top and the card itself at the bottom.
    private static let themeGradientTop = cardMix(light: nil, dark: (UIColor.white, 0.12))
    private static let themeGradientBottom = cardMix(
        light: (UIColor(red: 15 / 255, green: 23 / 255, blue: 42 / 255, alpha: 1), 0.05),
        dark: nil
    )
    private static let themeHighlight = Color(uiColor: UIColor { traits in
        UIColor(white: 1, alpha: traits.userInterfaceStyle == .dark ? 0.10 : 0.95)
    })

    static func gradient(onCalendarFill: Bool) -> (top: Color, bottom: Color) {
        onCalendarFill ? (fillGradientTop, fillGradientBottom) : (themeGradientTop, themeGradientBottom)
    }

    static func highlight(onCalendarFill: Bool) -> Color {
        onCalendarFill ? fillHighlight : themeHighlight
    }

    /// The web's soft `0 1px 2px` shadow drawn as an unblurred capsule a point lower, so a
    /// month of chips costs no blur passes.
    static let shadow = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 0, alpha: 0.35)
            : UIColor(red: 15 / 255, green: 23 / 255, blue: 42 / 255, alpha: 0.10)
    })
    static let shadowOffset: CGFloat = 1

    /// A translucent chip on a duty fill would show the shadow through itself, and a month
    /// cell has neither the room nor the budget for one.
    static func castsShadow(size: DPMemberTagSize, onCalendarFill: Bool) -> Bool {
        !onCalendarFill && size != .micro
    }

    private static func cardMix(light: (UIColor, CGFloat)?, dark: (UIColor, CGFloat)?) -> Color {
        Color(uiColor: UIColor { traits in
            let card = UIColor(DPColor.backgroundCard).resolvedColor(with: traits)
            guard let (other, amount) = traits.userInterfaceStyle == .dark ? dark : light else { return card }
            var cardRed: CGFloat = 0, cardGreen: CGFloat = 0, cardBlue: CGFloat = 0
            var otherRed: CGFloat = 0, otherGreen: CGFloat = 0, otherBlue: CGFloat = 0
            card.getRed(&cardRed, green: &cardGreen, blue: &cardBlue, alpha: nil)
            other.getRed(&otherRed, green: &otherGreen, blue: &otherBlue, alpha: nil)
            return UIColor(
                red: cardRed * (1 - amount) + otherRed * amount,
                green: cardGreen * (1 - amount) + otherGreen * amount,
                blue: cardBlue * (1 - amount) + otherBlue * amount,
                alpha: 1
            )
        })
    }

    private static let authorBorder = Color(uiColor: UIColor { traits in
        let accent = UIColor(DPColor.accentBorder).resolvedColor(with: traits)
        let text = UIColor(DPColor.textSecondary).resolvedColor(with: traits)
        var accentRed: CGFloat = 0, accentGreen: CGFloat = 0, accentBlue: CGFloat = 0
        var textRed: CGFloat = 0, textGreen: CGFloat = 0, textBlue: CGFloat = 0
        accent.getRed(&accentRed, green: &accentGreen, blue: &accentBlue, alpha: nil)
        text.getRed(&textRed, green: &textGreen, blue: &textBlue, alpha: nil)
        // Match the web's 70/30 accent-border/text-secondary mix, including theme changes.
        return UIColor(
            red: accentRed * 0.7 + textRed * 0.3,
            green: accentGreen * 0.7 + textGreen * 0.3,
            blue: accentBlue * 0.7 + textBlue * 0.3,
            alpha: 1
        )
    })

    static func border(onCalendarFill: Bool, isAuthor: Bool = false) -> Color {
        if isAuthor { return authorBorder }
        return onCalendarFill ? fillBorder : DPColor.borderPrimary
    }

    static func foreground(onCalendarFill: Bool) -> Color {
        onCalendarFill ? fillForeground : DPColor.textSecondary
    }
}

/// The check badge an assignee's chip wears on its top-right corner, matching the web's
/// `.member-tag-chip--assignee::after`: an accent circle overhanging the corner, ringed in
/// the card colour so it reads as cut out of the card.
nonisolated enum DPMemberTagBadge {
    static let diameter: CGFloat = 14
    static let ringWidth: CGFloat = 2
    static let topOverhang: CGFloat = 5
    static let trailingOverhang: CGFloat = 1
    static let glyphSize: CGFloat = 8
    /// How far the badge, ring included, reaches in from the chip's trailing edge.
    static var nameClearance: CGFloat { diameter - trailingOverhang + ringWidth }
}

nonisolated extension DPMemberTagSize {
    /// A card chip is only 20pt tall, so the badge sits beside the name rather than above
    /// it; a badged chip pads its name clear of the badge instead of letting it cover the
    /// last letters.
    func trailingPadding(badged: Bool) -> CGFloat {
        badged ? max(horizontalPadding, DPMemberTagBadge.nameClearance) : horizontalPadding
    }
}

/// A member's photo, circular, falling back to the shared profile asset.
struct DPMemberAvatar: View {
    let item: DPMemberTagItem
    var diameter: CGFloat

    var body: some View {
        DPProfileAvatar(
            memberID: item.memberID,
            hasProfilePhoto: item.hasProfilePhoto,
            profilePhotoVersion: item.profilePhotoVersion,
            size: diameter
        )
        .accessibilityHidden(true)
    }
}

/// The capsule behind a member tag: the gradient, its top highlight just inside the
/// border, and the hard shadow when the chip casts one. The border stays with the chip.
struct DPMemberTagSurface: View {
    var onCalendarFill = false
    var castsShadow = false

    var body: some View {
        let fill = DPMemberTagPalette.gradient(onCalendarFill: onCalendarFill)
        let highlight = DPMemberTagPalette.highlight(onCalendarFill: onCalendarFill)
        Capsule()
            .fill(LinearGradient(colors: [fill.top, fill.bottom], startPoint: .top, endPoint: .bottom))
            .overlay {
                Capsule()
                    .inset(by: DPChrome.borderWidth / 2)
                    .strokeBorder(
                        LinearGradient(colors: [highlight, highlight.opacity(0)], startPoint: .top, endPoint: .center),
                        lineWidth: 0.5
                    )
            }
            .background {
                if castsShadow {
                    Capsule()
                        .fill(DPMemberTagPalette.shadow)
                        .offset(y: DPMemberTagPalette.shadowOffset)
                }
            }
    }
}

/// A single member tag.
struct DPMemberTagChip: View {
    let item: DPMemberTagItem
    var size: DPMemberTagSize = .regular
    /// On a calendar duty fill the chip keeps fixed colours, identical in light and dark.
    var onCalendarFill = false

    var body: some View {
        HStack(spacing: size.spacing) {
            DPMemberAvatar(item: item, diameter: size.avatarDiameter)

            Text(DPMemberTagPresentation.displayName(item.name, limit: size.nameCharacterLimit))
                .font(DPFont.light(size: size.fontSize, relativeTo: size.relativeTextStyle))
                .foregroundStyle(DPMemberTagPalette.foreground(onCalendarFill: onCalendarFill))
                .lineLimit(1)
        }
        .padding(.leading, size.verticalPadding)
        .padding(.trailing, size.trailingPadding(badged: item.highlightRole != nil))
        .padding(.vertical, size.verticalPadding)
        .background {
            DPMemberTagSurface(
                onCalendarFill: onCalendarFill,
                castsShadow: DPMemberTagPalette.castsShadow(size: size, onCalendarFill: onCalendarFill)
            )
        }
        .overlay {
            Capsule().stroke(
                DPMemberTagPalette.border(onCalendarFill: onCalendarFill, isAuthor: item.isAuthor && size == .regular),
                lineWidth: DPChrome.borderWidth
            )
        }
        // An overlay leaves the chip's size alone, so the badge overhangs the corner the
        // way the web's ::after does instead of pushing its neighbours aside.
        .overlay(alignment: .topTrailing) {
            if item.highlightRole != nil {
                DPMemberTagCheckBadge()
                    .offset(
                        x: DPMemberTagBadge.trailingOverhang + DPMemberTagBadge.ringWidth,
                        y: -(DPMemberTagBadge.topOverhang + DPMemberTagBadge.ringWidth)
                    )
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(DPMemberTagPresentation.accessibilityLabel(for: item))
    }
}

/// The assignee check: white on an accent circle, ringed in the card colour.
private struct DPMemberTagCheckBadge: View {
    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: DPMemberTagBadge.glyphSize, weight: .bold))
            .foregroundStyle(DPColor.textOnDark)
            .frame(width: DPMemberTagBadge.diameter, height: DPMemberTagBadge.diameter)
            .background(DPColor.accent, in: Circle())
            .padding(DPMemberTagBadge.ringWidth)
            .background(DPColor.backgroundCard, in: Circle())
            .accessibilityHidden(true)
    }
}

/// Lays tags out in rows, wrapping onto the next one when a tag will not fit.
///
/// A calendar cell is 47pt wide on the smallest phone — narrower than two tags side by
/// side — so a row that cannot wrap either spills over the neighbouring day or loses
/// the tags to a clip. The web wraps in that same cell, pushing each row to its
/// trailing edge, and this reads the same.
struct DPMemberTagFlow: Layout {
    let spacing: CGFloat
    var alignment: HorizontalAlignment = .leading

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(ofWidth: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + CGFloat(max(0, rows.count - 1)) * spacing
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(ofWidth: bounds.width, subviews: subviews) {
            var x = alignment == .trailing ? bounds.maxX - row.width : bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                    proposal: .unspecified
                )
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(ofWidth availableWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()

        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let widthWithTag = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            // A tag wider than the whole row still gets a row of its own rather than
            // being dropped, so an over-long name spills rather than vanishing.
            if !row.indices.isEmpty, widthWithTag > availableWidth {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }

        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}

/// Member tags, wrapping across rows and trailing a `+N` once the count is capped.
struct DPMemberTagChips: View {
    let items: [DPMemberTagItem]
    var size: DPMemberTagSize = .regular
    /// How many tags to draw before collapsing the rest into a count. `nil` draws all.
    var limit: Int?
    var alignment: HorizontalAlignment = .leading
    var onCalendarFill = false

    var body: some View {
        DPMemberTagFlow(spacing: size.spacing, alignment: alignment) {
            ForEach(visibleItems) { item in
                DPMemberTagChip(item: item, size: size, onCalendarFill: onCalendarFill)
            }

            if hiddenCount > 0 {
                Text(verbatim: "+\(hiddenCount)")
                    .font(DPFont.bold(size: size.fontSize, relativeTo: size.relativeTextStyle))
                    .foregroundStyle(DPMemberTagPalette.foreground(onCalendarFill: onCalendarFill))
                    .padding(.horizontal, size.horizontalPadding)
                    .padding(.vertical, size.verticalPadding + size.avatarDiameter / 2 - size.fontSize / 2)
                    .background {
                        DPMemberTagSurface(
                            onCalendarFill: onCalendarFill,
                            castsShadow: DPMemberTagPalette.castsShadow(size: size, onCalendarFill: onCalendarFill)
                        )
                    }
                    .overlay { Capsule().stroke(DPMemberTagPalette.border(onCalendarFill: onCalendarFill), lineWidth: DPChrome.borderWidth) }
                    .accessibilityLabel(Text(verbatim: "+\(hiddenCount)"))
            }
        }
    }

    private var visibleItems: [DPMemberTagItem] {
        guard let limit, items.count > limit else { return items }
        return Array(items.prefix(limit))
    }

    private var hiddenCount: Int {
        guard let limit, items.count > limit else { return 0 }
        return items.count - limit
    }
}
