import Foundation
import Testing
@testable import Dutypark

struct TodoLocalizationParityTests {
    @Test @MainActor
    func todoDatesUseTheSharedDisplayFormatInsteadOfRawAPIStrings() {
        #expect(TodoDisplayDate.dueDate(DateOnly(rawValue: "2026-08-20"), locale: .korean) == "2026.08.20 (목)")
        #expect(TodoDisplayDate.dueDate(DateOnly(rawValue: "2026-08-20"), locale: .english) == "2026.08.20 (Thu)")
        #expect(
            TodoDisplayDate.timestamp(LocalDateTimeValue(rawValue: "2026-08-12T09:51:00"), locale: .korean)
                == "2026.08.12 (수) 09:51"
        )
        #expect(
            TodoDisplayDate.timestamp(LocalDateTimeValue(rawValue: "2026-08-12T09:51:00.123456"), locale: .english)
                == "2026.08.12 (Wed) 09:51"
        )
    }

    @Test @MainActor
    func statusNamesMatchEverywhere() {
        #expect(TodoStatus.inProgress.shortTitleKey == "todo.statusShort.inProgress")
        let expected: [(TodoStatus, String, String)] = [
            (.todo, "할 일", "To do"),
            (.inProgress, "진행 중", "In progress"),
            (.done, "완료", "Done"),
        ]
        for (status, ko, en) in expected {
            #expect(todoLocalized(status.shortTitleKey, locale: Locale(identifier: "ko")) == ko)
            #expect(todoLocalized(status.shortTitleKey, locale: Locale(identifier: "en")) == en)
            #expect(todoLocalized(status.titleKey, locale: Locale(identifier: "ko")) == ko)
            #expect(todoLocalized(status.titleKey, locale: Locale(identifier: "en")) == en)
        }
        #expect(todoLocalized("todo.form.createTitle", locale: Locale(identifier: "ko")) == "할 일 추가")
    }

    @Test
    func completedCleanupCopyResolvesInEverySupportedLocale() {
        for localeIdentifier in ["ko", "en"] {
            let locale = Locale(identifier: localeIdentifier)
            for key in [
                "todo.action.clearCompleted",
                "todo.confirm.clearCompletedTitle",
                "todo.confirm.clearCompletedMessage",
                "todo.error.clearCompleted",
                "todo.success.clearCompletedTitle"
            ] {
                #expect(todoLocalized(key, locale: locale) != key)
            }
        }
    }

    @Test
    func completedCleanupCopyStaysConciseAndUsesOneSuccessLine() {
        #expect(
            todoLocalized("todo.confirm.clearCompletedMessage", locale: Locale(identifier: "ko"))
                == "내가 만든 항목은 삭제되고, 태그된 항목은 내 보드에서만 제거됩니다."
        )
        #expect(
            todoLocalized("todo.confirm.clearCompletedMessage", locale: Locale(identifier: "en"))
                == "Tasks you created will be deleted, and tagged tasks will be removed from your board only."
        )
        #expect(
            todoLocalized("todo.success.clearCompletedTitle", locale: Locale(identifier: "ko"))
                == "완료 항목을 정리했습니다."
        )
        #expect(
            todoLocalized("todo.success.clearCompletedTitle", locale: Locale(identifier: "en"))
                == "Completed items cleared."
        )
    }
}
