import Foundation
import Testing
@testable import Dutypark

@Suite("Long-form policy documents")
struct DPLongFormDocumentTests {
    @Test
    func outlinePreservesNoticeAndBodyAndLinksRepeatedHeadingsByPosition() {
        let policy = PolicyDTO(
            policyType: .terms, version: "1",
            content: """
            Dutypark Terms of Service

            Translation notice.

            Effective date: 2026-08-20

            Intro.

            ## Article 1 (Scope)

            ### Detail

            ## Article 1 (Scope)
            """,
            effectiveDate: DateOnly(rawValue: "2026-08-20")
        )
        let outline = DPPolicyOutline(policy)
        #expect(Array(outline.blocks) == DPLongFormMarkdownParser.parse(policy.content).dropFirst().map { $0 })
        #expect(outline.dateIndex == 2)
        #expect(outline.articles.map(\.id) == [4, 6])
        #expect(outline.articles.map(\.text) == ["Article 1 (Scope)", "Article 1 (Scope)"])
    }

    @Test
    func outlineOnlyOmitsAnExactPolicyTitleAndLeavesOtherDocumentsAlone() {
        func outline(_ type: PolicyType, _ first: String) -> DPPolicyOutline {
            DPPolicyOutline(PolicyDTO(
                policyType: type, version: "1", content: first + "\n\n## Details",
                effectiveDate: DateOnly(rawValue: "2026-08-20")
            ))
        }
        #expect(outline(.privacy, "# Privacy Policy").blocks.startIndex == 1)
        #expect(outline(.privacy, "About this Privacy Policy").blocks.startIndex == 0)
        #expect(outline(.terms, "Privacy Policy").blocks.startIndex == 0)
        let consent = outline(.aiScheduleParsing, "# Privacy Policy")
        #expect(consent.blocks.startIndex == 0)
        #expect(consent.articles.isEmpty)
    }

    @Test
    func contentsToggleAndJumpEmitOneEventPerChange() {
        var contents = DPPolicyContentsState()
        #expect(!contents.isExpanded)
        #expect(contents.setExpanded(false) == nil)
        #expect(contents.setExpanded(true) == .selection)
        #expect(contents.setExpanded(true) == nil)
        #expect(contents.jump(to: 3) == .routine)
        #expect(!contents.isExpanded)
        #expect(contents.destination == 3)
        #expect(contents.jump(to: 4) == nil)
        #expect(contents.setExpanded(true) == .selection)
        #expect(contents.destination == nil)
        #expect(contents.setExpanded(false) == .selection)
    }

    @Test
    func parserKeepsDocumentHierarchyAndListOrder() {
        let blocks = DPLongFormMarkdownParser.parse(
            """
            # Dutypark policy

            Introductory **copy**.

            ## Scope

            1. First item
            2. Second item

            - Optional item
            - Another item
            """
        )

        #expect(blocks == [
            .heading(level: 1, text: "Dutypark policy"),
            .paragraph("Introductory **copy**."),
            .heading(level: 2, text: "Scope"),
            .orderedList([
                .init(marker: "1.", text: "First item"),
                .init(marker: "2.", text: "Second item"),
            ]),
            .unorderedList([
                .init(marker: "•", text: "Optional item"),
                .init(marker: "•", text: "Another item"),
            ]),
        ])
    }

    @Test
    func parserTurnsWideMarkdownTablesIntoLabeledRows() {
        let blocks = DPLongFormMarkdownParser.parse(
            """
            | Category | Collected data | Purpose |
            | --- | :--- | ---: |
            | Account | Name and identifier | Sign-in and account management |
            | Schedule | Date and long schedule content | Calendar features |
            """
        )

        #expect(blocks == [
            .table(
                headers: ["Category", "Collected data", "Purpose"],
                rows: [
                    ["Account", "Name and identifier", "Sign-in and account management"],
                    ["Schedule", "Date and long schedule content", "Calendar features"],
                ]
            ),
        ])
    }

    @Test
    func onlyThreeColumnPrivacyRowsUseTheCategoryAsHeading() {
        let row = ["Account", "Name", "Provided at signup"]
        #expect(DPLongFormDocumentLayout.categoryHeading(for: .privacy, values: row) == row[0])
        #expect(DPLongFormDocumentLayout.categoryHeading(for: .terms, values: row) == nil)
        #expect(DPLongFormDocumentLayout.categoryHeading(for: .privacy, values: ["Account", "Retention"]) == nil)
        #expect(DPLongFormDocumentLayout.categoryHeading(for: .privacy, values: ["", "Name", "Signup"]) == nil)
    }

    @Test
    func parserPreservesIntentionalLineBreaksAndSeparators() {
        let blocks = DPLongFormMarkdownParser.parse(
            "First line\r\nsecond line\r\n\r\n---\r\n\r\nFinal paragraph"
        )

        #expect(blocks == [
            .paragraph("First line\nsecond line"),
            .separator,
            .paragraph("Final paragraph"),
        ])
    }

    @Test
    func compactAndRegularStylesKeepReadableDynamicTypeContracts() {
        #expect(DPLongFormDocumentStyle.regular.bodySize == 16)
        #expect(DPLongFormDocumentStyle.regular.lineSpacing >= 5)
        #expect(DPLongFormDocumentStyle.regular.blockSpacing >= 12)
        #expect(DPLongFormDocumentStyle.compact.bodySize == 13)
        #expect(DPLongFormDocumentStyle.compact.lineSpacing >= 3)
        #expect(DPLongFormDocumentStyle.compact.blockSpacing < DPLongFormDocumentStyle.regular.blockSpacing)
        #expect(DPLongFormDocumentLayout.horizontalPadding >= 20)
    }

    @Test
    func everyNativePolicySurfaceUsesTheSharedRenderer() throws {
        let sourceRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features")
        let settings = try String(
            contentsOf: sourceRoot.appending(path: "Settings/SettingsView.swift"),
            encoding: .utf8
        )
        let guest = try String(
            contentsOf: sourceRoot.appending(path: "Guest/GuestPolicyView.swift"),
            encoding: .utf8
        )
        let signup = try String(
            contentsOf: sourceRoot.appending(path: "Auth/SsoSignupView.swift"),
            encoding: .utf8
        )

        #expect(settings.components(separatedBy: "DPLongFormDocument(").count - 1 >= 3)
        #expect(!settings.contains("AttributedString(markdown: policy.content)"))
        #expect(guest.contains("DPLongFormDocument("))
        #expect(!guest.contains("Text(markdown(policy.content))"))
        #expect(signup.components(separatedBy: "DPLongFormDocument(").count - 1 >= 2)
        #expect(!signup.contains("private func policyText("))
    }

    @Test @MainActor
    func settingsPolicyFootersNameTheVersionAndEffectiveDate() throws {
        let sourceRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features")
        let settings = try String(
            contentsOf: sourceRoot.appending(path: "Settings/SettingsView.swift"),
            encoding: .utf8
        )

        #expect(!settings.contains("Text(\"\\(policy.version) · \\(policy.effectiveDate.rawValue)\")"))
        #expect(settings.components(separatedBy: "SettingsLocalization.format(\"settings.policy.meta\"").count - 1 == 2)
        #expect(SettingsLocalization.string("settings.policy.meta", locale: Locale(identifier: "en")) == "Version %1$@ · Effective %2$@")
        #expect(SettingsLocalization.string("settings.policy.meta", locale: Locale(identifier: "ko")) == GuestLocalization.text("guest.policy.version", locale: Locale(identifier: "ko")))
    }

    @Test
    func rendererKeepsSelectionWrappingAndBlockAccessibilityContracts() throws {
        let component = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appending(path: "Dutypark/Components/DPLongFormDocument.swift"),
            encoding: .utf8
        )

        #expect(component.contains(".textSelection(.enabled)"))
        #expect(component.contains(".fixedSize(horizontal: false, vertical: true)"))
        #expect(component.contains(".accessibilityAddTraits(.isHeader)"))
        #expect(component.contains(".accessibilityElement(children: .combine)"))
        #expect(component.contains("dp.longForm.table."))
    }

    @Test
    func settingsProvidesDebugOnlyDirectRoutesForLongFormPolicyVerification() throws {
        let settings = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appending(path: "Dutypark/Features/Settings/SettingsView.swift"),
            encoding: .utf8
        )

        #expect(settings.contains("-ui-testing-long-form-policy-terms"))
        #expect(settings.contains("-ui-testing-long-form-policy-privacy"))
        #expect(settings.contains("destination = .terms"))
        #expect(settings.contains("destination = .privacy"))
    }
}
