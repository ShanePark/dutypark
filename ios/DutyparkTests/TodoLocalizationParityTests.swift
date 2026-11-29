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
        // English shortens only "In progress", to "Doing", where space is tight.
        let expected: [(TodoStatus, String, String, String)] = [
            (.todo, "할 일", "To-do", "To-do"),
            (.inProgress, "진행 중", "In progress", "Doing"),
            (.done, "완료", "Done", "Done"),
        ]
        for (status, ko, en, enShort) in expected {
            #expect(todoLocalized(status.shortTitleKey, locale: Locale(identifier: "ko")) == ko)
            #expect(todoLocalized(status.shortTitleKey, locale: Locale(identifier: "en")) == enShort)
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
                == "Items you created will be deleted. Tagged items will only be removed from your board."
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

    /// The board column header and the form's status button have room for the full
    /// "In progress"; only the compact status chips use the short "Doing".
    @Test
    func roomyStatusLabelsUseTheFullTitle() throws {
        let path = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Todo/TodoView.swift")
        let source = try String(contentsOf: path, encoding: .utf8)
        func section(from start: String, to end: String) throws -> String {
            let lower = try #require(source.range(of: start))
            let upper = try #require(source.range(of: end, range: lower.upperBound..<source.endIndex))
            return String(source[lower.lowerBound..<upper.lowerBound])
        }

        let column = try section(from: "private struct TodoKanbanColumn: View", to: "Spacer(minLength: 4)")
        #expect(column.contains("Text(todoLocalized(status.titleKey))"))
        #expect(!column.contains("shortTitleKey"))

        let picker = try section(from: "private var statusPicker: some View", to: "Image(systemName: \"chevron.down\")")
        #expect(picker.contains("Text(todoLocalized(selectedStatus.titleKey))"))

        let chip = try section(from: "private func statusChipLabel", to: "private func statusChipCount")
        #expect(chip.contains("status.shortTitleKey"))
    }
}
