import Foundation
import XCTest
@testable import Dutypark

/// A3: every two-choice confirmation uses the shared panel, asks about its target in
/// the title, and labels its buttons with a short verb and "취소 / Cancel".
@MainActor
final class ConfirmationDialogCopyTests: XCTestCase {
    private struct Expected {
        let table: String
        let key: String
        let ko: String
        let en: String
    }

    private static let expectedCopy: [Expected] = [
        // Social
        Expected(table: "Social", key: "social.confirm.reject.title", ko: "요청을 거절할까요?", en: "Reject this request?"),
        Expected(table: "Social", key: "social.confirm.reject.action", ko: "거절", en: "Reject"),
        Expected(table: "Social", key: "social.confirm.cancel.title", ko: "요청을 철회할까요?", en: "Withdraw this request?"),
        Expected(table: "Social", key: "social.confirm.cancel.action", ko: "철회", en: "Withdraw"),
        Expected(table: "Social", key: "social.confirm.removeFamily.title", ko: "가족에서 제외할까요?", en: "Remove from family?"),
        Expected(table: "Social", key: "social.confirm.removeFamily.action", ko: "제외", en: "Remove"),
        Expected(table: "Social", key: "social.confirm.removeFriend.title", ko: "친구를 삭제할까요?", en: "Remove this friend?"),
        Expected(table: "Social", key: "social.confirm.removeFriend.action", ko: "삭제", en: "Remove"),
        Expected(table: "Social", key: "social.confirm.block.title", ko: "이 사용자를 차단할까요?", en: "Block this user?"),
        Expected(table: "Social", key: "social.confirm.block.action", ko: "차단", en: "Block"),
        Expected(table: "Social", key: "social.confirm.unblock.title", ko: "차단을 해제할까요?", en: "Unblock this user?"),
        Expected(table: "Social", key: "social.confirm.unblock.action", ko: "해제", en: "Unblock"),
        Expected(table: "Social", key: "social.confirm.sendFamily.title", ko: "가족 요청을 보낼까요?", en: "Send a family request?"),
        Expected(table: "Social", key: "social.confirm.sendFamily.action", ko: "보내기", en: "Send"),
        Expected(table: "Social", key: "social.confirm.sendFriend.title", ko: "친구 요청을 보낼까요?", en: "Send a friend request?"),
        Expected(table: "Social", key: "social.confirm.sendFriend.action", ko: "보내기", en: "Send"),
        Expected(table: "Social", key: "social.action.cancelDialog", ko: "취소", en: "Cancel"),
        // Todo
        Expected(table: "Todo", key: "todo.confirm.deleteTitle", ko: "할 일을 삭제할까요?", en: "Delete this to-do?"),
        Expected(table: "Todo", key: "todo.action.delete", ko: "삭제", en: "Delete"),
        Expected(table: "Todo", key: "todo.confirm.leaveTitle", ko: "참여를 취소할까요?", en: "Leave this to-do?"),
        Expected(table: "Todo", key: "todo.confirm.leaveAction", ko: "참여 취소", en: "Leave"),
        Expected(table: "Todo", key: "todo.confirm.discardTitle", ko: "변경 사항을 버릴까요?", en: "Discard changes?"),
        Expected(table: "Todo", key: "todo.confirm.discardAction", ko: "버리기", en: "Discard"),
        Expected(table: "Todo", key: "todo.confirm.clearCompletedTitle", ko: "완료 항목을 정리할까요?", en: "Clear completed items?"),
        Expected(table: "Todo", key: "todo.confirm.clearCompletedAction", ko: "정리", en: "Clear"),
        Expected(table: "Todo", key: "common.cancel", ko: "취소", en: "Cancel"),
        // Settings
        Expected(table: "Settings", key: "settings.photo.deleteConfirmTitle", ko: "기본 이미지로 변경할까요?", en: "Use the default image?"),
        Expected(table: "Settings", key: "settings.photo.deleteConfirmAction", ko: "변경", en: "Change"),
        Expected(table: "Settings", key: "settings.manager.removeTitle", ko: "이 관리자를 해제할까요?", en: "Remove this manager?"),
        Expected(table: "Settings", key: "settings.manager.remove", ko: "해제", en: "Remove"),
        Expected(table: "Settings", key: "settings.managed.switchTitle", ko: "이 계정으로 전환할까요?", en: "Switch to this account?"),
        Expected(table: "Settings", key: "settings.managed.switchAction", ko: "전환", en: "Switch"),
        Expected(table: "Settings", key: "settings.sessions.revokeConfirmTitle", ko: "이 세션을 종료할까요?", en: "End this session?"),
        Expected(table: "Settings", key: "settings.sessions.revokeConfirmAction", ko: "종료", en: "End"),
        Expected(table: "Settings", key: "settings.sessions.revokeOthersTitle", ko: "다른 기기에서 모두 로그아웃할까요?", en: "Sign out of all other devices?"),
        Expected(table: "Settings", key: "settings.sessions.revokeOthersConfirmAction", ko: "로그아웃", en: "Sign out"),
        Expected(table: "Settings", key: "settings.logout.confirmTitle", ko: "로그아웃할까요?", en: "Sign out?"),
        Expected(table: "Settings", key: "settings.logout", ko: "로그아웃", en: "Sign out"),
        Expected(table: "Settings", key: "settings.social.unlinkConfirmTitle", ko: "소셜 계정 연결을 해제할까요?", en: "Disconnect social account?"),
        Expected(table: "Settings", key: "settings.social.unlinkConfirmAction", ko: "해제", en: "Disconnect"),
        Expected(table: "Settings", key: "settings.pattern.saveConfirmTitle", ko: "근무 패턴을 저장할까요?", en: "Save work pattern?"),
        Expected(table: "Settings", key: "settings.action.save", ko: "저장", en: "Save"),
        Expected(table: "Settings", key: "settings.pattern.deleteConfirmTitle", ko: "근무 패턴을 해제할까요?", en: "Disable work pattern?"),
        Expected(table: "Settings", key: "settings.pattern.deleteConfirmAction", ko: "해제", en: "Disable"),
        Expected(table: "Settings", key: "settings.push.permissionTitle", ko: "알림을 켤까요?", en: "Turn on notifications?"),
        Expected(table: "Settings", key: "settings.push.continue", ko: "계속", en: "Continue"),
        Expected(table: "Settings", key: "settings.action.cancel", ko: "취소", en: "Cancel"),
        // Auth
        Expected(table: "OAuth", key: "auth.oauth.signup.discard.title", ko: "회원가입 내용을 버릴까요?", en: "Discard signup?"),
        Expected(table: "OAuth", key: "auth.oauth.signup.discard.action", ko: "버리기", en: "Discard"),
        Expected(table: "OAuth", key: "auth.oauth.cancel", ko: "취소", en: "Cancel"),
        // Support
        Expected(table: "Support", key: "support.reports.cancel.confirmTitle", ko: "신고를 철회할까요?", en: "Withdraw this report?"),
        Expected(table: "Support", key: "support.reports.cancel.confirmAction", ko: "철회", en: "Withdraw"),
        Expected(table: "Support", key: "support.reports.cancel.dismiss", ko: "취소", en: "Cancel"),
        // Notifications
        Expected(table: "Notifications", key: "notifications.list.deleteConfirmTitle", ko: "알림을 삭제할까요?", en: "Delete this notification?"),
        Expected(table: "Notifications", key: "notifications.list.deleteAllReadTitle", ko: "읽은 알림을 삭제할까요?", en: "Delete read notifications?"),
        Expected(table: "Notifications", key: "notifications.common.delete", ko: "삭제", en: "Delete"),
        Expected(table: "Notifications", key: "notifications.common.cancel", ko: "취소", en: "Cancel"),
        // Attachments
        Expected(table: "Attachments", key: "attachment.delete.title", ko: "이 첨부파일을 삭제할까요?", en: "Delete this attachment?"),
        Expected(table: "Attachments", key: "attachment.action.delete", ko: "삭제", en: "Delete"),
        Expected(table: "Attachments", key: "attachment.action.cancel", ko: "취소", en: "Cancel"),
    ]

    func testConfirmationCopyAsksAboutTheTargetWithShortButtonLabels() throws {
        for locale in ["ko", "en"] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: locale, withExtension: "lproj"))
            let bundle = try XCTUnwrap(Bundle(url: url))
            for expected in Self.expectedCopy {
                XCTAssertEqual(
                    bundle.localizedString(forKey: expected.key, value: expected.key, table: expected.table),
                    locale == "ko" ? expected.ko : expected.en,
                    "\(expected.table)/\(expected.key) in \(locale)"
                )
            }
        }
    }

    /// A confirmation's body adds what the title does not say (the target, what stays,
    /// what follows) instead of repeating the title's question.
    private static let expectedMessages: [Expected] = [
        Expected(
            table: "Notifications", key: "notifications.list.deleteAllReadConfirm",
            ko: "읽지 않은 알림은 그대로 남습니다. 삭제한 알림은 되돌릴 수 없습니다.",
            en: "Unread notifications stay. Deleted notifications can't be restored."
        ),
        Expected(
            table: "Notifications", key: "notifications.list.deleteConfirmMessage",
            ko: "삭제한 알림은 되돌릴 수 없습니다.",
            en: "Deleted notifications can't be restored."
        ),
        Expected(
            table: "Social", key: "social.confirm.cancel.message",
            ko: "%@님에게 보낸 요청이 사라집니다. 나중에 다시 보낼 수 있습니다.",
            en: "Your request to %@ will be removed. You can send it again later."
        ),
        Expected(
            table: "Social", key: "social.confirm.removeFamily.message",
            ko: "%@님과의 친구 관계는 유지됩니다.",
            en: "%@ stays on your friends list."
        ),
        Expected(
            table: "Social", key: "social.confirm.unblock.message",
            ko: "%@님과 서로 다시 검색하고 친구 요청을 보낼 수 있게 됩니다. 친구 관계는 복구되지 않습니다.",
            en: "You and %@ will be able to find each other in search and send friend requests again. Your friend connection is not restored."
        ),
        Expected(
            table: "Social", key: "social.confirm.block.message",
            ko: "차단하면 %@님과의 친구 관계가 해제되고 서로의 달력·검색·요청·알림이 차단됩니다. 같은 팀 근무표는 계속 표시됩니다.",
            en: "Blocking %@ removes the friendship and hides both calendars, search results, requests and notifications from each other. Team duty rosters stay visible."
        ),
        Expected(
            table: "Settings", key: "settings.logout.confirmMessage",
            ko: "이 기기에서 로그아웃되며, 다시 사용하려면 로그인해야 합니다.",
            en: "You'll be signed out on this device and need to sign in again."
        ),
        Expected(
            table: "Settings", key: "settings.sessions.revokeMessage",
            ko: "{device} · {browser} ({ip})에서 로그아웃되며, 다시 사용하려면 로그인해야 합니다.",
            en: "{device} · {browser} ({ip}) will be signed out and must sign in again."
        ),
    ]

    func testConfirmationBodiesAddInformationInsteadOfRepeatingTheTitle() throws {
        for locale in ["ko", "en"] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: locale, withExtension: "lproj"))
            let bundle = try XCTUnwrap(Bundle(url: url))
            for expected in Self.expectedMessages {
                XCTAssertEqual(
                    bundle.localizedString(forKey: expected.key, value: expected.key, table: expected.table),
                    locale == "ko" ? expected.ko : expected.en,
                    "\(expected.table)/\(expected.key) in \(locale)"
                )
            }
        }
    }

    /// The confirm button is the verb of the action that opened it (n03, n05): short enough
    /// to show in full, and still recognisably the same action. "취소 / Cancel" stays the
    /// dismiss label only. Removing a family tag keeps the friendship, so it is not styled as
    /// destructive (web parity).
    func testSocialConfirmLabelsMatchTheirTriggeringActions() throws {
        for locale in ["ko", "en"] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: locale, withExtension: "lproj"))
            let bundle = try XCTUnwrap(Bundle(url: url))
            func text(_ key: String) -> String {
                bundle.localizedString(forKey: key, value: key, table: "Social")
            }
            for (confirm, trigger) in [
                ("social.confirm.cancel.action", "social.action.cancel"),
                ("social.confirm.removeFamily.action", "social.action.removeFamily"),
            ] {
                XCTAssertTrue(text(trigger).contains(text(confirm)), "\(confirm) in \(locale)")
                XCTAssertFalse(text(confirm).contains(" "), "\(confirm) is one word in \(locale)")
                XCTAssertNotEqual(text(confirm), text("social.action.cancelDialog"), locale)
            }
            XCTAssertNotEqual(text("social.action.cancel"), text("social.action.cancelDialog"), locale)
            XCTAssertFalse(text("social.action.cancel").contains(text("social.action.cancelDialog")), locale)
        }
        let friend = DashboardFriendDetailDTO(
            member: MemberPreviewDTO(
                id: 7, name: "Nari", teamId: nil, team: nil,
                hasProfilePhoto: false, profilePhotoVersion: 0
            ),
            duty: nil, schedules: [], isFamily: true, displayOrder: nil
        )
        XCTAssertFalse(SocialConfirmation.removeFamily(friend).isDestructive)
        XCTAssertTrue(SocialConfirmation.removeFriend(friend).isDestructive)
    }

    func testConfirmationModelsPointAtTheConfirmationCopy() {
        let friend = DashboardFriendDetailDTO(
            member: MemberPreviewDTO(
                id: 7, name: "Nari", teamId: nil, team: nil,
                hasProfilePhoto: false, profilePhotoVersion: 0
            ),
            duty: nil, schedules: [], isFamily: false, displayOrder: nil
        )
        let blocked = BlockedMemberDTO(
            id: 7, name: "Nari", hasProfilePhoto: false, profilePhotoVersion: 0,
            blockedAt: LocalDateTimeValue(rawValue: "2026-08-19T00:00:00")
        )
        XCTAssertEqual(SocialConfirmation.removeFriend(friend).confirmKey, "social.confirm.removeFriend.action")
        XCTAssertEqual(SocialConfirmation.removeFamily(friend).confirmKey, "social.confirm.removeFamily.action")
        XCTAssertEqual(SocialConfirmation.block(friend).confirmKey, "social.confirm.block.action")
        XCTAssertEqual(SocialConfirmation.sendFamily(friend).confirmKey, "social.confirm.sendFamily.action")
        XCTAssertEqual(SocialConfirmation.unblock(blocked).confirmKey, "social.confirm.unblock.action")

        XCTAssertEqual(TodoDestructiveConfirmation.leaveTag.actionKey, "todo.confirm.leaveAction")
        XCTAssertEqual(TodoDestructiveConfirmation.delete.actionKey, "todo.action.delete")

        XCTAssertEqual(SettingsConfirmation.deleteProfilePhoto.titleKey, "settings.photo.deleteConfirmTitle")
        XCTAssertEqual(SettingsConfirmation.deleteProfilePhoto.confirmTitleKey, "settings.photo.deleteConfirmAction")
        XCTAssertEqual(SettingsConfirmation.switchManagedAccount(id: 1, name: "M").titleKey, "settings.managed.switchTitle")
        XCTAssertEqual(SettingsConfirmation.switchManagedAccount(id: 1, name: "M").confirmTitleKey, "settings.managed.switchAction")
        XCTAssertEqual(
            SettingsConfirmation.session(.otherSessions(count: 2)).confirmTitleKey,
            "settings.sessions.revokeOthersConfirmAction"
        )
        XCTAssertEqual(SettingsSessionConfirmation.otherSessions(count: 2).titleKey, "settings.sessions.revokeOthersTitle")

        XCTAssertEqual(NotificationDeletionConfirmation.allRead.confirmTitleKey, "notifications.common.delete")
    }

    /// Two-choice native alerts in this scope moved to the shared panel. Single-OK
    /// notices and errors stay native (A5).
    func testTwoChoiceConfirmationsUseTheSharedPanel() throws {
        let social = try Self.projectSource(at: "Dutypark/Features/Social/SocialView.swift")
        XCTAssertFalse(social.contains(".alert(item: $candidate)"))
        XCTAssertFalse(social.contains("Alert("))
        XCTAssertTrue(social.contains(".dpConfirmation(\n                    item: $candidate"))
        XCTAssertTrue(social.contains("social.confirm.sendFriend.action"))

        let root = try Self.projectSource(at: "Dutypark/Features/Auth/AppRootView.swift")
        XCTAssertFalse(root.contains("isPresented: $push.showsPermissionPreprompt\n        ) {"))
        XCTAssertTrue(root.contains(".dpConfirmation(\n            isPresented: $push.showsPermissionPreprompt"))

        let signup = try Self.projectSource(at: "Dutypark/Features/Auth/SsoSignupView.swift")
        XCTAssertTrue(signup.contains(#"cancelTitle: oauthString("auth.oauth.cancel")"#))
        XCTAssertFalse(signup.contains("auth.oauth.signup.discard.continue"))

        let reports = try Self.projectSource(at: "Dutypark/Features/Support/MyReportListView.swift")
        XCTAssertTrue(reports.contains("support.reports.cancel.dismiss"))
        XCTAssertFalse(reports.contains("support.reports.cancel.keep"))

        let pattern = try Self.projectSource(at: "Dutypark/Features/Settings/MyInfoView.swift")
        XCTAssertTrue(pattern.contains("settings.pattern.deleteConfirmAction"))

        let unlink = try Self.projectSource(at: "Dutypark/Features/Settings/SocialConnectionManagementView.swift")
        XCTAssertTrue(unlink.contains("settings.social.unlinkConfirmAction"))

        let todo = try Self.projectSource(at: "Dutypark/Features/Todo/TodoView.swift")
        XCTAssertTrue(todo.contains("todo.confirm.clearCompletedAction"))
    }

    private static func projectSource(at path: String) throws -> String {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: path)
        return try String(contentsOf: sourceURL, encoding: .utf8)
    }
}
