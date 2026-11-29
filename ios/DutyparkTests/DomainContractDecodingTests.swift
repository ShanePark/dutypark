import Foundation
import Testing
@testable import Dutypark

@MainActor
struct DomainContractDecodingTests {
    @Test
    func decodesMemberFromBackendShape() throws {
        let member: MemberDTO = try decodeFixture("member")

        #expect(member.id == 42)
        #expect(member.calendarVisibility == .friends)
        #expect(member.naverId == "naver-42")
        #expect(member.appleId == "apple-42")
        #expect(member.hasProfilePhoto)
    }

    @Test
    func preservesLocalDateTimesWithoutAssumingATimeZone() throws {
        let schedule: ScheduleDTO = try decodeFixture("schedule")

        #expect(schedule.startDateTime.rawValue == "2026-08-12T09:30:00.123456")
        #expect(schedule.totalDays == 2)
        #expect(schedule.attachments.first?.createdAt.hasSuffix("+09:00") == true)
    }

    @Test
    func preservesScheduleCreationOutcomeAndAcceptsLegacyResponses() throws {
        let id = "00000000-0000-0000-0000-000000000001"
        for created in [true, false] {
            let response = try JSONDecoder().decode(
                ScheduleSaveResponse.self,
                from: Data("{\"id\":\"\(id)\",\"created\":\(created)}".utf8)
            )
            let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(response)) as! [String: Any]
            #expect(encoded["created"] as? Bool == created)
            #expect(response.id.uuidString == id)
        }
        let legacy = try JSONDecoder().decode(
            ScheduleSaveResponse.self,
            from: Data("{\"id\":\"\(id)\"}".utf8)
        )
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as! [String: Any]
        #expect(encoded["created"] as? Bool == true)
    }

    @Test
    func decodesTodoBoardCountsAndNullableDates() throws {
        let board: TodoBoardDTO = try decodeFixture("todo-board")

        #expect(board.counts.total == 1)
        #expect(board.todo.first?.status == .todo)
        #expect(board.todo.first?.completedDate == nil)
    }

    @Test
    func decodesTodoAssigneesAndFlag() throws {
        let json = Data("""
            {
              "id": "60fd4faf-ecda-48d4-a128-362791a599e7",
              "title": "장보기",
              "content": "",
              "position": 0,
              "status": "TODO",
              "createdDate": "2026-11-29T10:00:00",
              "completedDate": null,
              "dueDate": null,
              "isOverdue": false,
              "isTagged": true,
              "owner": "박태호",
              "taggedByMember": {"id": 7, "name": "박태호", "teamId": null, "team": null, "hasProfilePhoto": false, "profilePhotoVersion": 0},
              "tags": [{"id": 42, "name": "나", "teamId": null, "team": null, "hasProfilePhoto": true, "profilePhotoVersion": 2}],
              "assignees": [
                {"id": 7, "name": "박태호", "teamId": null, "team": null, "hasProfilePhoto": false, "profilePhotoVersion": 0},
                {"id": 42, "name": "나", "teamId": null, "team": null, "hasProfilePhoto": true, "profilePhotoVersion": 2}
              ],
              "isAssignedToMe": true,
              "hasAttachments": false
            }
            """.utf8)

        let todo = try JSONDecoder().decode(TodoDTO.self, from: json)

        #expect(todo.assignees.map(\.id) == [7, 42])
        #expect(todo.isAssignedToMe)
        #expect(todo.tags.map(\.id) == [42])

        let legacy: TodoBoardDTO = try decodeFixture("todo-board")
        #expect(legacy.todo.first?.assignees == [])
        #expect(legacy.todo.first?.isAssignedToMe == false)
    }

    @Test
    func decodesTeamDefaultDutyTypeWithNullableIdentifier() throws {
        let team: TeamDTO = try decodeFixture("team")

        #expect(team.dutyTypes.first?.id == nil)
        #expect(team.dutyTypes.first?.teamId == 7)
        #expect(team.members.first?.isManager == true)
    }

    @Test
    func decodesNullableCurrentPolicies() throws {
        let policies: CurrentPoliciesDTO = try decodeFixture("current-policies")

        #expect(policies.terms?.policyType == .terms)
        #expect(policies.privacy == nil)
    }

    @Test
    func decodesPagedVersionedNotificationPayload() throws {
        let page: PageResponse<NotificationDTO> = try decodeFixture("notification-page")

        #expect(page.totalElements == 1)
        #expect(page.content.first?.type == .scheduleTagged)
        #expect(page.content.first?.payload.scheduleTitle == "당직 후 저녁 약속")
    }

    @Test
    func decodesStructuredAPIErrorDetails() throws {
        let error: APIErrorResponse = try decodeFixture("api-error")

        #expect(error.code == "schedule.content.required")
        #expect(error.details?["attempt"] == .integer(2))
        #expect(error.fieldErrors.first?.field == "content")
    }

    @Test
    func keepsUnknownEnumValuesDecodable() throws {
        let duty = try JSONDecoder().decode(
            DutyDTO.self,
            from: Data("""
                {"year":2026,"month":8,"day":12,"dutyType":null,"dutyColor":null,"isOff":true,"dutyTypeId":null,"source":"FUTURE_SOURCE"}
                """.utf8)
        )

        #expect(duty.source == .unknown("FUTURE_SOURCE"))
    }

    private func decodeFixture<Value: Decodable>(_ name: String) throws -> Value {
        let bundle = Bundle(for: FixtureBundleToken.self)
        let url = try #require(
            bundle.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
                ?? bundle.url(forResource: name, withExtension: "json")
        )
        return try JSONDecoder().decode(Value.self, from: Data(contentsOf: url))
    }
}

private final class FixtureBundleToken {}
