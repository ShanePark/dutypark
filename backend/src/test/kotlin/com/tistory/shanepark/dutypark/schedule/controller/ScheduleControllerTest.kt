package com.tistory.shanepark.dutypark.schedule.controller

import com.tistory.shanepark.dutypark.RestDocsTest
import com.tistory.shanepark.dutypark.attachment.domain.entity.Attachment
import com.tistory.shanepark.dutypark.attachment.domain.enums.AttachmentContextType
import com.tistory.shanepark.dutypark.attachment.repository.AttachmentRepository
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.domain.enums.Visibility
import com.tistory.shanepark.dutypark.schedule.domain.dto.ScheduleSaveDto
import com.tistory.shanepark.dutypark.schedule.domain.entity.Schedule
import com.tistory.shanepark.dutypark.schedule.repository.ScheduleRepository
import org.hamcrest.Matchers.hasItem
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.restdocs.mockmvc.MockMvcRestDocumentation.document
import org.springframework.restdocs.payload.JsonFieldType
import org.springframework.restdocs.mockmvc.RestDocumentationRequestBuilders.*
import org.springframework.restdocs.payload.PayloadDocumentation.*
import org.springframework.restdocs.request.RequestDocumentation.*
import org.springframework.test.web.servlet.result.MockMvcResultHandlers
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.status
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.content
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath
import org.springframework.http.MediaType
import java.time.LocalDateTime

class ScheduleControllerTest : RestDocsTest() {

    private val fixedDateTime = LocalDateTime.of(2025, 1, 15, 12, 0, 0)

    @Autowired
    lateinit var scheduleRepository: ScheduleRepository

    @Autowired
    lateinit var attachmentRepository: AttachmentRepository

    @Test
    fun `createSchedule test`() {
        val member = TestData.member
        val friend = TestData.member2
        makeThemFriend(member, friend)

        val jwt = getJwt(member)
        val updateScheduleDto = ScheduleSaveDto(
            memberId = member.id!!,
            content = "test",
            startDateTime = fixedDateTime,
            endDateTime = fixedDateTime.plusHours(1),
            tagFriendIds = listOf(friend.id!!),
        )
        val json = objectMapper.writeValueAsString(updateScheduleDto)
        val sizeBefore = scheduleRepository.findAll().size

        mockMvc.perform(
            post("/api/schedules")
                .accept("application/json")
                .contentType("application/json")
                .content(json)
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andExpect(jsonPath("$.created").value(true))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "schedules/create",
                    responseFields(
                        fieldWithPath("id").description("Saved Schedule Id"),
                        fieldWithPath("created").description("Whether a new schedule was created; false for an existing duplicate or an update")
                    ),
                    requestFields(
                        fieldWithPath("memberId").description("Member Id"),
                        fieldWithPath("content").description("Schedule Content"),
                        fieldWithPath("description").description("Schedule Description"),
                        fieldWithPath("startDateTime").description("Schedule Start DateTime"),
                        fieldWithPath("endDateTime").description("Schedule End DateTime"),
                        fieldWithPath("visibility").description("Schedule Visibility"),
                        fieldWithPath("aiTimeParsingRequested")
                            .type(JsonFieldType.BOOLEAN)
                            .description("Whether to request AI time parsing when current consent is valid (optional, defaults to true)")
                            .optional(),
                        fieldWithPath("tagFriendIds").description("Friend member IDs to tag with the schedule")
                            .type("Array").optional(),
                        fieldWithPath("id").description("Schedule Id (optional, for update)").type("UUID").optional(),
                        fieldWithPath("attachmentSessionId").description("Attachment Session Id (optional)")
                            .type("UUID").optional(),
                        fieldWithPath("orderedAttachmentIds").description("Ordered Attachment Ids (optional)")
                            .type("Array").optional(),
                        fieldWithPath("expectedVersion").type(JsonFieldType.NUMBER)
                            .description("Expected schedule version for optimistic concurrency checks (optional)").optional()
                    )
                )
            )
        assertThat(scheduleRepository.findAll().size).isEqualTo(sizeBefore + 1)
        val createdSchedule = scheduleRepository.findAll()
            .first { it.member.id == member.id && it.content == updateScheduleDto.content }
        assertThat(createdSchedule.tags).hasSize(1)
    }

    @Test
    fun `creating the same schedule content and date returns the existing row`() {
        val member = TestData.member
        val jwt = getJwt(member)
        val request = ScheduleSaveDto(
            memberId = member.id!!,
            content = "duplicate-policy-schedule",
            description = "same description",
            visibility = Visibility.PRIVATE,
            startDateTime = fixedDateTime.plusDays(30),
            endDateTime = fixedDateTime.plusDays(30).plusHours(1),
            aiTimeParsingRequested = false,
        )
        val json = objectMapper.writeValueAsString(request)
        val sameKeyWithDifferentVisibility = objectMapper.writeValueAsString(
            request.copy(visibility = Visibility.PUBLIC)
        )
        val differentEndTime = objectMapper.writeValueAsString(
            request.copy(endDateTime = request.endDateTime.plusHours(1))
        )

        val first = mockMvc.perform(
            post("/api/schedules")
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andExpect(jsonPath("$.created").value(true)).andReturn()
        val identicalRetry = mockMvc.perform(
            post("/api/schedules")
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andExpect(jsonPath("$.created").value(false)).andReturn()
        val second = mockMvc.perform(
            post("/api/schedules")
                .contentType(MediaType.APPLICATION_JSON)
                .content(sameKeyWithDifferentVisibility)
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andExpect(jsonPath("$.created").value(false)).andReturn()
        val third = mockMvc.perform(
            post("/api/schedules")
                .contentType(MediaType.APPLICATION_JSON)
                .content(differentEndTime)
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andExpect(jsonPath("$.created").value(true)).andReturn()

        assertThat(objectMapper.readTree(first.response.contentAsString).get("id").stringValue())
            .isEqualTo(objectMapper.readTree(identicalRetry.response.contentAsString).get("id").stringValue())
            .isEqualTo(objectMapper.readTree(second.response.contentAsString).get("id").stringValue())
        assertThat(objectMapper.readTree(third.response.contentAsString).get("id").stringValue())
            .isNotEqualTo(objectMapper.readTree(first.response.contentAsString).get("id").stringValue())
        assertThat(scheduleRepository.countByMemberId(member.id!!)).isEqualTo(2)
        assertThat(scheduleRepository.findAll().filter { it.member.id == member.id }.map { it.visibility })
            .containsOnly(Visibility.PRIVATE)
    }

    @Test
    fun `schedule description accepts exactly 5000 characters and rejects longer on create and update`() {
        val member = TestData.member
        val jwt = getJwt(member)
        val request = ScheduleSaveDto(
            memberId = member.id!!,
            content = "description-limit",
            description = "a".repeat(5000),
            startDateTime = fixedDateTime,
            endDateTime = fixedDateTime.plusHours(1),
            aiTimeParsingRequested = false,
        )

        val created = mockMvc.perform(
            post("/api/schedules")
                .contentType(MediaType.APPLICATION_JSON)
                .content(objectMapper.writeValueAsString(request))
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk).andReturn()
        val savedId = objectMapper.readTree(created.response.contentAsString).get("id").stringValue()

        mockMvc.perform(
            post("/api/schedules")
                .contentType(MediaType.APPLICATION_JSON)
                .content(objectMapper.writeValueAsString(request.copy(content = "too-long", description = "a".repeat(100_000))))
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("schedule.description.length"))

        mockMvc.perform(
            post("/api/schedules")
                .contentType(MediaType.APPLICATION_JSON)
                .content(
                    objectMapper.writeValueAsString(
                        request.copy(id = java.util.UUID.fromString(savedId), description = "a".repeat(5001))
                    )
                )
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("schedule.description.length"))

        assertThat(scheduleRepository.findAll().filter { it.member.id == member.id }.map { it.description.length })
            .containsExactly(5000)
    }

    @Test
    fun `createScheduleTest unauthorized`() {
        val updateScheduleDto = ScheduleSaveDto(
            memberId = 1234,
            content = "test",
            startDateTime = fixedDateTime,
            endDateTime = fixedDateTime.plusHours(1)
        )
        val json = objectMapper.writeValueAsString(updateScheduleDto)

        mockMvc.perform(
            post("/api/schedules")
                .accept("application/json")
                .contentType("application/json")
                .content(json)
        ).andExpect(status().isUnauthorized)
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "schedules/create-unauthorized", responseFields(
                        fieldWithPath("status").description("HTTP status"),
                        fieldWithPath("code").description("Machine-readable error code"),
                        fieldWithPath("details").type(JsonFieldType.OBJECT).optional().description("Additional error details"),
                        fieldWithPath("fieldErrors").type(JsonFieldType.ARRAY).optional().description("Field validation errors")
                    )
                )
            )
    }

    @Test
    fun `update schedule test`() {
        val member = TestData.member
        val friend = TestData.member2
        makeThemFriend(member, friend)
        val oldSchedule = scheduleRepository.save(
            Schedule(
                member = member,
                content = "test",
                startDateTime = fixedDateTime,
                endDateTime = fixedDateTime.plusHours(1),
                position = 0,
            )
        )

        val jwt = getJwt(member)
        val updateScheduleDto = ScheduleSaveDto(
            id = oldSchedule.id,
            memberId = member.id!!,
            content = "test2",
            startDateTime = fixedDateTime.plusHours(2),
            endDateTime = fixedDateTime.plusHours(3),
            tagFriendIds = listOf(friend.id!!)
        )
        val json = objectMapper.writeValueAsString(updateScheduleDto)

        mockMvc.perform(
            post("/api/schedules")
                .accept("application/json")
                .contentType("application/json")
                .content(json)
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andExpect(jsonPath("$.created").value(false))
            .andExpect(jsonPath("$.id").value(oldSchedule.id.toString()))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "schedules/update",
                    responseFields(
                        fieldWithPath("id").description("Saved Schedule Id"),
                        fieldWithPath("created").description("False because an existing schedule was updated")
                    ),
                    requestFields(
                        fieldWithPath("id").description("Schedule id"),
                        fieldWithPath("memberId").description("Member Id"),
                        fieldWithPath("content").description("Schedule Content"),
                        fieldWithPath("description").description("Schedule Description"),
                        fieldWithPath("startDateTime").description("Schedule Start DateTime"),
                        fieldWithPath("endDateTime").description("Schedule End DateTime"),
                        fieldWithPath("visibility").description("Schedule Visibility"),
                        fieldWithPath("aiTimeParsingRequested")
                            .type(JsonFieldType.BOOLEAN)
                            .description("Whether to request AI time parsing when current consent is valid (optional, defaults to true)")
                            .optional(),
                        fieldWithPath("tagFriendIds").description("Friend member IDs to tag with the schedule")
                            .type("Array").optional(),
                        fieldWithPath("attachmentSessionId").description("Attachment Session Id (optional)")
                            .type("UUID").optional(),
                        fieldWithPath("orderedAttachmentIds").description("Ordered Attachment Ids (optional)")
                            .type("Array").optional(),
                        fieldWithPath("expectedVersion").type(JsonFieldType.NUMBER)
                            .description("Expected schedule version for optimistic concurrency checks (optional)").optional()
                    )
                )
            )
        scheduleRepository.findById(oldSchedule.id).orElseThrow().apply {
            assertThat(this.content).isEqualTo(updateScheduleDto.content)
            assertThat(this.startDateTime).isEqualTo(updateScheduleDto.startDateTime)
            assertThat(this.endDateTime).isEqualTo(updateScheduleDto.endDateTime)
            assertThat(this.tags).hasSize(1)
        }
    }

    @Test
    fun `delete Test`() {
        val member = TestData.member
        val oldSchedule = scheduleRepository.save(
            Schedule(
                member = member,
                content = "test",
                startDateTime = fixedDateTime,
                endDateTime = fixedDateTime.plusHours(1),
                position = 0
            )
        )

        val jwt = getJwt(member)

        mockMvc.perform(
            delete("/api/schedules/{id}", oldSchedule.id)
                .accept("application/json")
                .contentType("application/json")
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "schedules/delete"
                )
            )

        em.flush()
        em.clear()

        assertThat(scheduleRepository.findById(oldSchedule.id)).isEmpty()
    }

    @Test
    fun `getSchedules returns schedules with attachments field`() {
        val owner = TestData.member
        val member = TestData.member2
        makeThemFriend(owner, member)
        val dateTime = LocalDateTime.of(2024, 3, 10, 0, 0)
        val schedule = scheduleRepository.save(
            Schedule(
                member = owner,
                content = "test schedule",
                startDateTime = dateTime,
                endDateTime = dateTime,
                position = 0
            )
        )
        schedule.addTag(member)
        scheduleRepository.save(schedule)

        attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = schedule.id.toString(),
                originalFilename = "test.jpg",
                storedFilename = "stored-test.jpg",
                contentType = "image/jpeg",
                size = 1000L,
                storagePath = "/test/path",
                createdBy = owner.id!!,
                orderIndex = 0
            )
        )

        val jwt = getJwt(member)

        mockMvc.perform(
            get("/api/schedules")
                .param("memberId", member.id.toString())
                .param("year", "2024")
                .param("month", "3")
                .accept("application/json")
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andExpect(jsonPath("$..content").value(hasItem("test schedule")))
            .andExpect(jsonPath("$..attachments").exists())
            .andExpect(jsonPath("$..taggedByMember.name").value(hasItem(owner.name)))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "schedules/get-list",
                    queryParameters(
                        parameterWithName("memberId").description("조회할 캘린더 주인의 member id"),
                        parameterWithName("year").description("조회할 연도"),
                        parameterWithName("month").description("조회할 월")
                    ),
                    relaxedResponseFields(
                        fieldWithPath("[].[]").description("월간 캘린더의 각 날짜 칸에 해당하는 일정 목록").optional(),
                        fieldWithPath("[].[].id").description("일정 ID").optional(),
                        fieldWithPath("[].[].content").description("일정 내용").optional(),
                        fieldWithPath("[].[].description").description("일정 설명").optional(),
                        fieldWithPath("[].[].position").description("일정 정렬 순서").optional(),
                        fieldWithPath("[].[].year").description("현재 셀의 연도").optional(),
                        fieldWithPath("[].[].month").description("현재 셀의 월").optional(),
                        fieldWithPath("[].[].dayOfMonth").description("현재 셀의 일").optional(),
                        fieldWithPath("[].[].startDateTime").description("일정 시작 일시").optional(),
                        fieldWithPath("[].[].endDateTime").description("일정 종료 일시").optional(),
                        fieldWithPath("[].[].isTagged").description("태그된 일정인지 여부").optional(),
                        fieldWithPath("[].[].owner").description("일정 소유자 이름").optional(),
                        subsectionWithPath("[].[].taggedByMember").description("태그된 일정일 때 태그한 사람의 요약 정보").optional(),
                        subsectionWithPath("[].[].tags").description("태그된 멤버 요약 정보 목록").optional(),
                        fieldWithPath("[].[].visibility").description("일정 공개 범위").optional(),
                        fieldWithPath("[].[].dateToCompare").description("현재 셀 기준 날짜").optional(),
                        subsectionWithPath("[].[].attachments").description("첨부파일 목록").optional(),
                        fieldWithPath("[].[].startDate").description("일정 시작 날짜").optional(),
                        fieldWithPath("[].[].daysFromStart").description("현재 셀이 일정의 며칠째인지 (시작일 = 1)").optional(),
                        fieldWithPath("[].[].endDate").description("일정 종료 날짜").optional(),
                        fieldWithPath("[].[].curDate").description("현재 셀의 실제 날짜").optional(),
                        fieldWithPath("[].[].totalDays").description("전체 일정 일수").optional()
                    )
                )
            )
    }

    @Test
    fun `update schedule should delete attachments not in orderedAttachmentIds`() {
        val member = TestData.member
        val schedule = scheduleRepository.save(
            Schedule(
                member = member,
                content = "test with attachments",
                startDateTime = fixedDateTime,
                endDateTime = fixedDateTime.plusHours(1),
                position = 0
            )
        )

        val attachment1 = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = schedule.id.toString(),
                originalFilename = "test1.jpg",
                storedFilename = "stored1.jpg",
                contentType = "image/jpeg",
                size = 1000L,
                storagePath = "/test/path",
                createdBy = member.id!!,
                orderIndex = 0
            )
        )

        val attachment2 = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = schedule.id.toString(),
                originalFilename = "test2.jpg",
                storedFilename = "stored2.jpg",
                contentType = "image/jpeg",
                size = 2000L,
                storagePath = "/test/path",
                createdBy = member.id!!,
                orderIndex = 1
            )
        )

        em.flush()
        em.clear()

        val jwt = getJwt(member)
        val updateScheduleDto = ScheduleSaveDto(
            id = schedule.id,
            memberId = member.id!!,
            content = "updated content",
            startDateTime = fixedDateTime.plusHours(2),
            endDateTime = fixedDateTime.plusHours(3),
            orderedAttachmentIds = listOf(attachment1.id)
        )
        val json = objectMapper.writeValueAsString(updateScheduleDto)

        mockMvc.perform(
            post("/api/schedules")
                .accept("application/json")
                .contentType("application/json")
                .content(json)
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)

        em.flush()
        em.clear()

        val attachments = attachmentRepository.findAllByContextTypeAndContextId(
            AttachmentContextType.SCHEDULE,
            schedule.id.toString()
        )
        assertThat(attachments).hasSize(1)
        assertThat(attachments[0].id).isEqualTo(attachment1.id)
        assertThat(attachmentRepository.findById(attachment2.id)).isEmpty()
    }

    @Test
    fun `public schedules expose only display fields and compatibility constants for private tagged members`() {
        val owner = memberRepository.findById(TestData.member.id!!).orElseThrow()
        val tagged = memberRepository.findById(TestData.member2.id!!).orElseThrow()
        owner.calendarVisibility = Visibility.PUBLIC
        tagged.calendarVisibility = Visibility.PRIVATE
        tagged.profilePhotoPath = "test-profile-photo.jpg"
        tagged.profilePhotoVersion = 17
        val schedule = Schedule(
            member = owner,
            content = "Public schedule with private tag",
            startDateTime = fixedDateTime,
            endDateTime = fixedDateTime.plusHours(1),
            visibility = Visibility.PUBLIC,
        )
        schedule.addTag(tagged)
        scheduleRepository.saveAndFlush(schedule)
        val result = mockMvc.perform(
            get("/api/schedules")
                .param("memberId", owner.id.toString())
                .param("year", "2025")
                .param("month", "1")
        )
            .andExpect(status().isOk)
            .andDo(MockMvcResultHandlers.print())
            .andReturn()
        val returnedSchedule = objectMapper.readTree(result.response.contentAsString)
            .flatMap { it.toList() }
            .single { it["id"].asText() == schedule.id.toString() }
        val tag = returnedSchedule["tags"][0]
        assertThat(tag.has("email")).isFalse()
        assertThat(tag.has("kakaoId")).isFalse()
        assertThat(tag.has("naverId")).isFalse()
        assertThat(tag.has("appleId")).isFalse()
        assertThat(tag.size()).isEqualTo(8)
        assertThat(tag["id"].asLong()).isEqualTo(tagged.id)
        assertThat(tag["name"].asText()).isEqualTo(tagged.name)
        assertThat(tag["teamId"].asLong()).isEqualTo(tagged.team!!.id)
        assertThat(tag["team"].asText()).isEqualTo(tagged.team!!.name)
        assertThat(tag["hasProfilePhoto"].asBoolean()).isTrue()
        assertThat(tag["profilePhotoVersion"].asLong()).isEqualTo(17)
        assertThat(tag["hasPassword"].asBoolean()).isFalse()
        assertThat(tag["calendarVisibility"].asText()).isEqualTo("PRIVATE")
    }

    @Test
    fun `getSchedules returns empty when not visible`() {
        val member = TestData.member
        val other = TestData.member2
        scheduleRepository.save(
            Schedule(
                member = member,
                content = "private schedule",
                startDateTime = LocalDateTime.of(2024, 3, 1, 0, 0),
                endDateTime = LocalDateTime.of(2024, 3, 1, 1, 0),
                position = 0
            )
        )

        mockMvc.perform(
            get("/api/schedules")
                .param("memberId", member.id.toString())
                .param("year", "2024")
                .param("month", "3")
                .accept("application/json")
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(other)}")
        ).andExpect(status().isOk)
            .andExpect(content().json("[]"))
    }

    @Test
    fun `system admin cannot get unrelated private member schedules`() {
        val member = TestData.member
        member.calendarVisibility = com.tistory.shanepark.dutypark.member.domain.enums.Visibility.PRIVATE
        memberRepository.save(member)
        scheduleRepository.save(
            Schedule(
                member = member,
                content = "private schedule",
                startDateTime = LocalDateTime.of(2024, 3, 1, 0, 0),
                endDateTime = LocalDateTime.of(2024, 3, 1, 1, 0),
                position = 0
            )
        )

        mockMvc.perform(
            get("/api/schedules")
                .param("memberId", member.id.toString())
                .param("year", "2024")
                .param("month", "3")
                .accept("application/json")
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.admin)}")
        ).andExpect(status().isOk)
            .andExpect(content().json("[]"))
    }

    @Test
    fun `getSchedule returns basic info`() {
        val member = TestData.member
        val schedule = scheduleRepository.save(
            Schedule(
                member = member,
                content = "detail",
                startDateTime = fixedDateTime,
                endDateTime = fixedDateTime.plusHours(1),
                position = 0
            )
        )

        mockMvc.perform(
            get("/api/schedules/{id}", schedule.id)
                .accept("application/json")
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(member)}")
        ).andExpect(status().isOk)
            .andExpect(jsonPath("$.id").value(schedule.id.toString()))
            .andExpect(jsonPath("$.memberId").value(member.id!!.toInt()))
            .andExpect(jsonPath("$.content").value("detail"))
    }

    @Test
    fun `getSchedule denies private schedule even when owner's calendar is public`() {
        val member = TestData.member
        updateVisibility(member, com.tistory.shanepark.dutypark.member.domain.enums.Visibility.PUBLIC)
        val schedule = scheduleRepository.save(
            Schedule(
                member = member,
                content = "private-detail",
                startDateTime = fixedDateTime,
                endDateTime = fixedDateTime.plusHours(1),
                position = 0,
                visibility = com.tistory.shanepark.dutypark.member.domain.enums.Visibility.PRIVATE
            )
        )

        mockMvc.perform(
            get("/api/schedules/{id}", schedule.id)
                .accept("application/json")
        ).andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("schedule.visibility.forbidden"))
    }

    @Test
    fun `getSchedule allows tagged member to retrieve family schedule basic info`() {
        val taggedMember = TestData.member
        val owner = TestData.member2
        makeThemFriend(taggedMember, owner)
        val schedule = Schedule(
            member = owner,
            content = "family-tagged",
            startDateTime = fixedDateTime,
            endDateTime = fixedDateTime.plusHours(1),
            position = 0,
            visibility = com.tistory.shanepark.dutypark.member.domain.enums.Visibility.FAMILY
        )
        schedule.addTag(taggedMember)
        scheduleRepository.save(schedule)

        mockMvc.perform(
            get("/api/schedules/{id}", schedule.id)
                .accept("application/json")
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(taggedMember)}")
        ).andExpect(status().isOk)
            .andExpect(jsonPath("$.id").value(schedule.id.toString()))
            .andExpect(jsonPath("$.content").value("family-tagged"))
    }

    @Test
    fun `searchSchedule returns results`() {
        val member = TestData.member
        scheduleRepository.save(
            Schedule(
                member = member,
                content = "team sync",
                startDateTime = fixedDateTime,
                endDateTime = fixedDateTime.plusHours(1),
                position = 0
            )
        )

        mockMvc.perform(
            get("/api/schedules/{id}/search", member.id!!)
                .param("q", "team")
                .accept("application/json")
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(member)}")
        ).andExpect(status().isOk)
            .andExpect(jsonPath("$.content[0].content").value("team sync"))
    }

    @Test
    fun `searchSchedule preserves paging metadata`() {
        val member = TestData.member
        for (i in 1..12) {
            scheduleRepository.save(
                Schedule(
                    member = member,
                    content = "team sync $i",
                    startDateTime = fixedDateTime.plusMinutes(i.toLong()),
                    endDateTime = fixedDateTime.plusMinutes(i.toLong()).plusHours(1),
                    position = i
                )
            )
        }

        mockMvc.perform(
            get("/api/schedules/{id}/search", member.id!!)
                .param("q", "team")
                .param("size", "10")
                .accept("application/json")
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(member)}")
        ).andExpect(status().isOk)
            .andExpect(jsonPath("$.totalElements").value(12))
            .andExpect(jsonPath("$.totalPages").value(2))
            .andExpect(jsonPath("$.size").value(10))
            .andExpect(jsonPath("$.number").value(0))
            .andExpect(jsonPath("$.content.length()").value(10))
            .andExpect(jsonPath("$.content[0].content").value("team sync 12"))
    }

    @Test
    fun `searchSchedule keeps tagged multi-tag schedules distinct across pages`() {
        val taggedMember = TestData.member
        val owner = TestData.member2
        val anotherTaggedMember = memberRepository.save(
            Member(
                name = "dummy3",
                email = "test3@duty.park",
                password = TestData.testPass
            )
        )

        val olderSchedule = Schedule(
            member = owner,
            content = "search target older",
            startDateTime = fixedDateTime,
            endDateTime = fixedDateTime.plusHours(1),
            position = 0
        )
        olderSchedule.addTag(taggedMember)
        olderSchedule.addTag(anotherTaggedMember)
        scheduleRepository.save(olderSchedule)

        val newerSchedule = Schedule(
            member = owner,
            content = "search target newer",
            startDateTime = fixedDateTime.plusHours(2),
            endDateTime = fixedDateTime.plusHours(3),
            position = 1
        )
        newerSchedule.addTag(taggedMember)
        scheduleRepository.save(newerSchedule)

        mockMvc.perform(
            get("/api/schedules/{id}/search", taggedMember.id!!)
                .param("q", "search target")
                .param("size", "1")
                .accept("application/json")
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(taggedMember)}")
        ).andExpect(status().isOk)
            .andExpect(jsonPath("$.totalElements").value(2))
            .andExpect(jsonPath("$.totalPages").value(2))
            .andExpect(jsonPath("$.content.length()").value(1))
            .andExpect(jsonPath("$.content[0].content").value("search target newer"))

        mockMvc.perform(
            get("/api/schedules/{id}/search", taggedMember.id!!)
                .param("q", "search target")
                .param("page", "1")
                .param("size", "1")
                .accept("application/json")
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(taggedMember)}")
        ).andExpect(status().isOk)
            .andExpect(jsonPath("$.totalElements").value(2))
            .andExpect(jsonPath("$.content.length()").value(1))
            .andExpect(jsonPath("$.content[0].content").value("search target older"))
    }

    @Test
    fun `tag and untag friend endpoints`() {
        val owner = TestData.member
        val friend = TestData.member2
        makeThemFriend(owner, friend)

        val schedule = scheduleRepository.save(
            Schedule(
                member = owner,
                content = "tagged",
                startDateTime = fixedDateTime,
                endDateTime = fixedDateTime.plusHours(1),
                position = 0
            )
        )

        mockMvc.perform(
            post("/api/schedules/{scheduleId}/tags/{friendId}", schedule.id, friend.id!!)
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(owner)}")
        ).andExpect(status().isOk)

        em.flush()
        em.clear()
        val taggedSchedule = scheduleRepository.findById(schedule.id).orElseThrow()
        assertThat(taggedSchedule.tags).hasSize(1)

        mockMvc.perform(
            delete("/api/schedules/{scheduleId}/tags/{friendId}", schedule.id, friend.id!!)
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(owner)}")
        ).andExpect(status().isOk)

        em.flush()
        em.clear()
        val untaggedSchedule = scheduleRepository.findById(schedule.id).orElseThrow()
        assertThat(untaggedSchedule.tags).isEmpty()
    }

    @Test
    fun `tag friend endpoint returns code-first unauthorized when target is not friend`() {
        val owner = TestData.member
        val stranger = TestData.member2

        val schedule = scheduleRepository.save(
            Schedule(
                member = owner,
                content = "tagged",
                startDateTime = fixedDateTime,
                endDateTime = fixedDateTime.plusHours(1),
                position = 0
            )
        )

        mockMvc.perform(
            post("/api/schedules/{scheduleId}/tags/{friendId}", schedule.id, stranger.id!!)
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(owner)}")
        ).andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("schedule.tag.notFriend"))
    }

    @Test
    fun `untagSelf removes own tag`() {
        val owner = TestData.member
        val friend = TestData.member2
        makeThemFriend(owner, friend)

        val schedule = scheduleRepository.save(
            Schedule(
                member = owner,
                content = "tagged",
                startDateTime = fixedDateTime,
                endDateTime = fixedDateTime.plusHours(1),
                position = 0
            )
        )
        schedule.addTag(friend)
        scheduleRepository.save(schedule)
        em.flush()
        em.clear()

        mockMvc.perform(
            delete("/api/schedules/{scheduleId}/tags", schedule.id)
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(friend)}")
        ).andExpect(status().isOk)

        em.flush()
        em.clear()
        val refreshed = scheduleRepository.findById(schedule.id).orElseThrow()
        assertThat(refreshed.tags).isEmpty()
    }

    @Test
    fun `reorderSchedulePositions updates order`() {
        val member = TestData.member
        val baseTime = LocalDateTime.of(2024, 1, 1, 0, 0)
        val schedule1 = scheduleRepository.save(
            Schedule(
                member = member,
                content = "first",
                startDateTime = baseTime,
                endDateTime = baseTime.plusHours(1),
                position = 0
            )
        )
        val schedule2 = scheduleRepository.save(
            Schedule(
                member = member,
                content = "second",
                startDateTime = baseTime,
                endDateTime = baseTime.plusHours(1),
                position = 1
            )
        )

        val payload = objectMapper.writeValueAsString(listOf(schedule2.id, schedule1.id))

        mockMvc.perform(
            patch("/api/schedules/positions")
                .contentType(MediaType.APPLICATION_JSON)
                .content(payload)
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(member)}")
        ).andExpect(status().isOk)
            .andDo(
                document(
                    "schedules/positions",
                    requestFields(
                        fieldWithPath("[]").description("Ordered schedule ids")
                    )
                )
            )

        em.flush()
        em.clear()
        val updatedFirst = scheduleRepository.findById(schedule1.id).orElseThrow()
        val updatedSecond = scheduleRepository.findById(schedule2.id).orElseThrow()
        assertThat(updatedFirst.position).isEqualTo(1)
        assertThat(updatedSecond.position).isEqualTo(0)
    }

}
