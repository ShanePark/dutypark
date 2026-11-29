import Foundation
import Testing

/// A1 modal dismiss rules: every custom modal uses the shared `DPModalHeader`; read-only
/// modals dismiss only through its X, and form footers offer 취소 rather than 닫기.
struct ModalDismissControlsTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: root.appending(path: path), encoding: .utf8)
    }

    private static func section(of source: String, from start: String, to end: String) throws -> String {
        let lower = try #require(source.range(of: start))
        let upper = try #require(source.range(of: end, range: lower.upperBound..<source.endIndex))
        return String(source[lower.lowerBound..<upper.lowerBound])
    }

    @Test
    func settingsModalHeaderIsTheSharedHeader() throws {
        let settings = try Self.source("Dutypark/Features/Settings/SettingsView.swift")
        let header = try Self.section(
            of: settings,
            from: "struct SettingsModalHeader: View",
            to: "struct SettingsModalActions"
        )

        #expect(header.contains("DPModalHeader("))
        #expect(!header.contains("xmark"), "the shared header owns the X")
        #expect(!header.contains("settings.action.cancel"), "the X is labelled Close, not Cancel")
    }

    @Test
    func visibilityModalHasNoFooterClose() throws {
        let settings = try Self.source("Dutypark/Features/Settings/SettingsView.swift")
        let modal = try Self.section(
            of: settings,
            from: "struct VisibilitySettingsModal: View",
            to: "private var bodyContent: some View"
        )

        #expect(modal.contains("SettingsModalHeader("))
        #expect(!modal.contains("footer:"))
        #expect(!modal.contains("settings.visibility.close"))
    }

    @Test
    func socialConnectionManagementDismissesOnlyThroughTheHeader() throws {
        let view = try Self.source("Dutypark/Features/Settings/SocialConnectionManagementView.swift")
        let panel = try Self.section(
            of: view,
            from: "struct SocialConnectionManagementView: View",
            to: "private var providerStatus: some View"
        )

        #expect(panel.contains("SettingsModalHeader("))
        #expect(!panel.contains("footer:"))
        #expect(!panel.contains("xmark"))
    }

    @Test
    func myInfoFormFootersCancelInsteadOfClose() throws {
        let myInfo = try Self.source("Dutypark/Features/Settings/MyInfoView.swift")
        let forms = [
            ("private struct DutyPatternSettingsModal", "private var bodyContent: some View"),
            ("private struct PasswordChangeView", "private var bodyContent: some View"),
            ("private struct ProfileNameChangeModal", "private var trimmedName: String"),
            ("private struct AuxiliaryAccountModal", "private var bodyContent: some View"),
        ]

        for (start, end) in forms {
            let form = try Self.section(of: myInfo, from: start, to: end)
            #expect(form.contains("SettingsModalHeader("), "\(start)")
            #expect(form.contains(#"SettingsLocalization.text("settings.action.cancel")"#), "\(start)")
            #expect(!form.contains("settings.action.close"), "\(start)")
        }
    }

    @Test
    func accountDeletionUsesTheSharedHeader() throws {
        let view = try Self.source("Dutypark/Features/Settings/AccountDeletionView.swift")
        let header = try Self.section(
            of: view,
            from: "private var header: some View",
            to: "private var progress: some View"
        )

        #expect(header.contains("DPModalHeader("))
        #expect(header.contains("model.cancel()"))
        #expect(!header.contains("xmark"))
        #expect(!header.contains("settings.action.cancel"))
    }

    @Test
    func friendSearchIsReadOnlyWithHeaderCloseOnly() throws {
        let view = try Self.source("Dutypark/Features/Social/FriendSearchModalView.swift")

        #expect(view.contains("DPModalHeader("))
        #expect(!view.contains("footer:"))
        #expect(!view.contains("xmark"))
        #expect(!view.contains("social.action.close"))
    }

    @Test
    func helpModalUsesTheSharedHeader() throws {
        let view = try Self.source("Dutypark/Components/DPHelpModal.swift")
        let modal = try Self.section(
            of: view,
            from: "struct DPHelpModal<Content: View>: View",
            to: "enum DPHelpSectionLayout"
        )

        #expect(modal.contains("DPModalHeader("))
        #expect(!modal.contains("footer:"))
        #expect(!modal.contains("xmark"))
    }

    @Test
    func todoFormHeaderClosesAndFooterCancelsThroughTheSameDiscardCheck() throws {
        let view = try Self.source("Dutypark/Features/Todo/TodoView.swift")
        let header = try Self.section(
            of: view,
            from: "private var formHeader: some View",
            to: "private var formContent: some View"
        )
        let footer = try Self.section(
            of: view,
            from: "private var formFooter: some View",
            to: "private func requestDismissal(_ exit: TodoFormExit)"
        )

        #expect(header.contains("DPModalHeader("))
        #expect(header.contains("onClose: { requestDismissal(.close) }"))
        #expect(!header.contains("common.cancel"), "the X is labelled Close, not Cancel")
        #expect(footer.contains("requestDismissal(.back)"))
        #expect(footer.contains(#"todoLocalized("common.cancel")"#))
        #expect(!footer.contains("common.close"))
    }

    /// A1: an edit opened from the detail shows `<` back to the detail, and X closes the
    /// whole modal, like the D-Day edit opened from its detail.
    @Test
    func todoEditFromDetailShowsBackToTheDetailAndCloseForTheWholeModal() throws {
        let form = try Self.source("Dutypark/Features/Todo/TodoView.swift")
        let header = try Self.section(
            of: form,
            from: "private var formHeader: some View",
            to: "private var formContent: some View"
        )
        #expect(header.contains("onBack: headerBackAction"))
        #expect(header.contains("guard backAction != nil else { return nil }"))
        #expect(header.contains("isBackDisabled: isOperationallyBusy"))
        #expect(form.contains(".onChange(of: dismissRequest) { _, _ in requestDismissal(.back) }"))

        let detail = try Self.source("Dutypark/Features/Todo/TodoModalViews.swift")
        let edit = try Self.section(
            of: detail,
            from: "titleKey: \"todo.form.editTitle\"",
            to: "savedDismissAction: dismiss"
        )
        #expect(edit.contains("backAction: {"))
        #expect(edit.contains("showingEdit = false"))
        #expect(edit.contains("dismissAction: dismiss"))
    }

    /// A detail's Delete only opens the confirmation, so it is outlined in danger colours
    /// like the D-Day detail; the red fill is the confirmation's final Delete only.
    @Test
    func todoDetailDestructiveActionsUseTheDestructiveOutlineStyle() throws {
        let detail = try Self.source("Dutypark/Features/Todo/TodoModalViews.swift")
        let actions = try Self.section(
            of: detail,
            from: "private var secondaryActions: some View",
            to: "private var reportMenu: some View"
        )
        #expect(!actions.contains("color: DPColor.danger"))
        #expect(actions.contains("TodoModalDestructiveAction(\n                    title: todoLocalized(\"todo.action.delete\")"))
        let style = try Self.section(
            of: detail,
            from: "private struct TodoModalDestructiveAction: View",
            to: "private struct TodoModalFlowLayout"
        )
        #expect(style.contains(".buttonStyle(DPDestructiveOutlineButtonStyle())"))
        #expect(!style.contains("emitHaptic"))
    }

    /// `AttachmentGallery` already labels itself ("Attachments (n)"), so the detail adds none.
    @Test
    func todoDetailShowsTheAttachmentsHeadingOnce() throws {
        let detail = try Self.source("Dutypark/Features/Todo/TodoModalViews.swift")
        #expect(detail.contains("AttachmentGallery(model: gallery)"))
        #expect(!detail.contains(#"todoLocalized("todo.label.attachments")"#))
    }

    @Test
    func todoDetailHasHeaderCloseAndNoFooterClose() throws {
        let view = try Self.source("Dutypark/Features/Todo/TodoModalViews.swift")
        let header = try Self.section(
            of: view,
            from: "private var header: some View",
            to: "private var currentTodo: TodoDTO"
        )
        let footer = try Self.section(
            of: view,
            from: "private var footer: some View",
            to: "private var secondaryActions: some View"
        )

        #expect(header.contains("DPModalHeader("))
        #expect(!header.contains("xmark"))
        #expect(!footer.contains("common.close"))
    }

    /// One tap, one routine impact: the footer cancel ticks through `DPOutlineButtonStyle`
    /// and the plain header chevron ticks itself, so the detail's `backAction` that both
    /// reach stays silent. The X stays silent like every other `DPModalHeader` close.
    @Test
    func todoEditBackAndCancelEachGiveOneRoutineImpact() throws {
        let form = try Self.source("Dutypark/Features/Todo/TodoView.swift")
        let footer = try Self.section(
            of: form,
            from: "private var formFooterButtons: some View",
            to: "private func requestDismissal(_ exit: TodoFormExit)"
        )
        #expect(footer.contains(".buttonStyle(DPOutlineButtonStyle())"))
        #expect(!footer.contains("emitHaptic"))

        let headerBack = try Self.section(
            of: form,
            from: "private func backFromHeader()",
            to: "private var formContent: some View"
        )
        #expect(headerBack.components(separatedBy: "model.emitHaptic(.routine)").count == 2)
        #expect(headerBack.contains("requestDismissal(.back)"))

        let header = try Self.section(
            of: form,
            from: "private var formHeader: some View",
            to: "private func backFromHeader()"
        )
        #expect(header.contains("onClose: { requestDismissal(.close) }"))
        #expect(!header.contains("emitHaptic"))

        let detail = try Self.source("Dutypark/Features/Todo/TodoModalViews.swift")
        let edit = try Self.section(
            of: detail,
            from: "titleKey: \"todo.form.editTitle\"",
            to: "savedDismissAction: dismiss"
        )
        #expect(!edit.contains("emitHaptic"))
    }
}
