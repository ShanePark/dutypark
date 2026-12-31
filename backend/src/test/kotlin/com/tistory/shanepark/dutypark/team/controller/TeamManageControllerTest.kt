package com.tistory.shanepark.dutypark.team.controller

import com.tistory.shanepark.dutypark.RestDocsTest
import com.tistory.shanepark.dutypark.duty.batch.domain.DutyBatchTemplate
import com.tistory.shanepark.dutypark.duty.batch.exceptions.NotSupportedFileException
import com.tistory.shanepark.dutypark.duty.batch.exceptions.YearMonthNotMatchException
import com.tistory.shanepark.dutypark.duty.batch.service.DutyBatchSungsimService
import com.tistory.shanepark.dutypark.member.block.domain.entity.MemberBlock
import com.tistory.shanepark.dutypark.member.block.repository.MemberBlockRepository
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.notification.domain.entity.Notification
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationReferenceType
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationType
import com.tistory.shanepark.dutypark.notification.domain.repository.NotificationRepository
import ch.qos.logback.classic.Logger as LogbackLogger
import ch.qos.logback.core.read.ListAppender
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.springframework.http.MediaType
import org.springframework.http.HttpHeaders
import org.springframework.mock.web.MockMultipartFile
import org.springframework.restdocs.mockmvc.MockMvcRestDocumentation.document
import org.springframework.restdocs.mockmvc.RestDocumentationRequestBuilders
import org.springframework.restdocs.payload.JsonFieldType
import org.springframework.restdocs.payload.PayloadDocumentation.fieldWithPath
import org.springframework.restdocs.payload.PayloadDocumentation.responseFields
import org.springframework.restdocs.request.RequestDocumentation.parameterWithName
import org.springframework.restdocs.request.RequestDocumentation.queryParameters
import org.springframework.test.context.bean.override.mockito.MockitoBean
import org.springframework.test.web.servlet.result.MockMvcResultHandlers
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.status
import org.mockito.kotlin.any
import org.mockito.kotlin.eq
import org.mockito.kotlin.whenever
import org.slf4j.LoggerFactory
import org.springframework.beans.factory.annotation.Autowired
import java.time.YearMonth

class TeamManageControllerTest : RestDocsTest() {

    @MockitoBean
    lateinit var dutyBatchSungsimService: DutyBatchSungsimService

    @Autowired
    lateinit var memberBlockRepository: MemberBlockRepository

    @Autowired
    lateinit var notificationRepository: NotificationRepository

    @Test
    fun `manager can load team details`() {
        setTeamAdmin(TestData.member.id!!)

        mockMvc.perform(
            MockMvcRequestBuilders.get("/api/teams/manage/{teamId}", TestData.team.id!!)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.id").value(TestData.team.id))
            .andExpect(jsonPath("$.name").value(TestData.team.name))
    }

    @Test
    fun `non-manager cannot load team details`() {
        mockMvc.perform(
            MockMvcRequestBuilders.get("/api/teams/manage/{teamId}", TestData.team.id!!)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("team.manage.forbidden"))
    }

    @Test
    fun `team admin can change team admin`() {
        setTeamAdmin(TestData.member.id!!)

        mockMvc.perform(
            MockMvcRequestBuilders.put("/api/teams/manage/{teamId}/admin", TestData.team.id!!)
                .param("memberId", TestData.member2.id!!.toString())
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)

        val updated = teamRepository.findById(TestData.team.id!!).orElseThrow()
        assertThat(updated.admin?.id).isEqualTo(TestData.member2.id)
    }

    @Test
    fun `service admin can assign first team admin to a team member`() {
        val teamBeforeAssignment = teamRepository.findById(TestData.team.id!!).orElseThrow()
        assertThat(teamBeforeAssignment.admin).isNull()

        mockMvc.perform(
            MockMvcRequestBuilders.put("/api/teams/manage/{teamId}/admin", TestData.team.id!!)
                .param("memberId", TestData.member.id!!.toString())
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)

        val updated = teamRepository.findById(TestData.team.id!!).orElseThrow()
        assertThat(updated.admin?.id).isEqualTo(TestData.member.id)
    }

    @Test
    fun `manager can update batch template`() {
        setTeamAdmin(TestData.member.id!!)

        mockMvc.perform(
            MockMvcRequestBuilders.patch("/api/teams/manage/{teamId}/batch-template", TestData.team.id!!)
                .param("templateName", DutyBatchTemplate.SUNGSIM_CAKE.name)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)

        val updated = teamRepository.findById(TestData.team.id!!).orElseThrow()
        assertThat(updated.dutyBatchTemplate).isEqualTo(DutyBatchTemplate.SUNGSIM_CAKE)
    }

    @Test
    fun `batch upload requires template`() {
        setTeamAdmin(TestData.member.id!!)
        val team = teamRepository.findById(TestData.team.id!!).orElseThrow()
        team.dutyBatchTemplate = null
        teamRepository.save(team)

        val file = MockMultipartFile(
            "file",
            "duty.xlsx",
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            "dummy".toByteArray()
        )

        mockMvc.perform(
            MockMvcRequestBuilders.multipart("/api/teams/manage/{teamId}/duty", TestData.team.id!!)
                .file(file)
                .param("year", "2024")
                .param("month", "1")
                .header(HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.member)}")
        )
            .andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("dutyBatch.template.required"))
    }

    @Test
    fun `team batch upload returns errorCode and errorDetails when file format is unsupported`() {
        setTeamAdmin(TestData.member.id!!)
        teamRepository.findById(TestData.team.id!!).orElseThrow().apply {
            dutyBatchTemplate = DutyBatchTemplate.SUNGSIM_CAKE
            teamRepository.save(this)
        }
        whenever(
            dutyBatchSungsimService.batchUploadTeam(any(), eq(TestData.team.id!!), eq(YearMonth.of(2024, 1)))
        ).thenThrow(NotSupportedFileException(".xls,.xlsx"))

        val logger = LoggerFactory.getLogger(TeamManageController::class.java) as LogbackLogger
        val appender = ListAppender<ch.qos.logback.classic.spi.ILoggingEvent>().apply {
            context = logger.loggerContext
            start()
        }
        logger.addAppender(appender)
        try {
            mockMvc.perform(
                MockMvcRequestBuilders.multipart("/api/teams/manage/{teamId}/duty", TestData.team.id!!)
                    .file(validFile())
                    .param("year", "2024")
                    .param("month", "1")
                    .header(HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.member)}")
            )
                .andExpect(status().isOk)
                .andExpect(jsonPath("$.result").value(false))
                .andExpect(jsonPath("$.errorCode").value("dutyBatch.notSupportedFile"))
                .andExpect(jsonPath("$.errorDetails.supportedFile").value(".xls,.xlsx"))
        } finally {
            logger.detachAppender(appender)
            appender.stop()
        }

        assertThat(appender.list).hasSize(1)
        assertThat(appender.list.single().formattedMessage)
            .contains(
                "duty_batch.team_upload_failed",
                TestData.team.name,
                TestData.member.name,
                "dutyBatch.notSupportedFile",
                "2024",
                "1",
            )
    }

    @Test
    fun `team batch upload returns year and month details for mismatched files`() {
        setTeamAdmin(TestData.member.id!!)
        teamRepository.findById(TestData.team.id!!).orElseThrow().apply {
            dutyBatchTemplate = DutyBatchTemplate.SUNGSIM_CAKE
            teamRepository.save(this)
        }
        whenever(
            dutyBatchSungsimService.batchUploadTeam(any(), eq(TestData.team.id!!), eq(YearMonth.of(2024, 1)))
        ).thenThrow(YearMonthNotMatchException(YearMonth.of(2023, 12)))

        mockMvc.perform(
            MockMvcRequestBuilders.multipart("/api/teams/manage/{teamId}/duty", TestData.team.id!!)
                .file(validFile())
                .param("year", "2024")
                .param("month", "1")
                .header(HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.member)}")
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.result").value(false))
            .andExpect(jsonPath("$.errorCode").value("dutyBatch.yearMonthNotMatch"))
            .andExpect(jsonPath("$.errorDetails.year").value(2023))
            .andExpect(jsonPath("$.errorDetails.month").value(12))
    }

    @Test
    fun `manager can update default duty`() {
        setTeamAdmin(TestData.member.id!!)

        mockMvc.perform(
            MockMvcRequestBuilders.patch("/api/teams/manage/{teamId}/default-duty", TestData.team.id!!)
                .param("color", "#F6D365")
                .param("name", "DEFAULT")
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)

        val updated = teamRepository.findById(TestData.team.id!!).orElseThrow()
        assertThat(updated.defaultDutyName).isEqualTo("DEFAULT")
        assertThat(updated.defaultDutyColor).isEqualTo("#F6D365")
    }

    @Test
    fun `manager can change default duty to a custom hex color`() {
        setTeamAdmin(TestData.member.id!!)

        mockMvc.perform(
            MockMvcRequestBuilders.patch("/api/teams/manage/{teamId}/default-duty", TestData.team.id!!)
                .param("color", "#ffffff")
                .param("name", "DEFAULT")
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)

        val updated = teamRepository.findById(TestData.team.id!!).orElseThrow()
        assertThat(updated.defaultDutyColor).isEqualTo("#ffffff")
        assertThat(updated.defaultDutyName).isEqualTo("DEFAULT")
    }

    @Test
    fun `manager cannot update default duty with a banned name`() {
        setTeamAdmin(TestData.member.id!!)

        mockMvc.perform(
            MockMvcRequestBuilders.patch("/api/teams/manage/{teamId}/default-duty", TestData.team.id!!)
                .param("color", "#F6D365")
                .param("name", "시.발")
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("contentFilter.blocked"))
    }

    @Test
    fun `manager invites a member without adding them to the team`() {
        setTeamAdmin(TestData.member.id!!)
        val newMember = memberRepository.save(Member("joiner", "joiner@duty.park", "pass"))

        mockMvc.perform(
            MockMvcRequestBuilders.post("/api/teams/manage/{teamId}/members", TestData.team.id!!)
                .param("memberId", newMember.id!!.toString())
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)

        em.flush()
        em.clear()
        assertThat(memberRepository.findById(newMember.id!!).orElseThrow().team).isNull()
        val invitation = teamInvitations(newMember.id!!).single()
        assertThat(invitation.referenceType).isEqualTo(NotificationReferenceType.TEAM)
        assertThat(invitation.referenceId).isEqualTo(TestData.team.id!!.toString())
        assertThat(invitation.actorId).isEqualTo(TestData.member.id)
    }

    @Test
    fun `non-manager cannot invite a member`() {
        val newMember = memberRepository.save(Member("joiner", "joiner@duty.park", "pass"))

        mockMvc.perform(
            MockMvcRequestBuilders.post("/api/teams/manage/{teamId}/members", TestData.team.id!!)
                .param("memberId", newMember.id!!.toString())
                .withAuth(TestData.member2)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("team.manage.forbidden"))

        assertThat(teamInvitations(newMember.id!!)).isEmpty()
    }

    @Test
    fun `team details for managers do not expose member emails`() {
        setTeamAdmin(TestData.member.id!!)

        mockMvc.perform(
            MockMvcRequestBuilders.get("/api/teams/manage/{teamId}", TestData.team.id!!)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.members.length()").value(2))
            .andExpect(jsonPath("$.members[0].email").doesNotExist())
            .andExpect(jsonPath("$.members[1].email").doesNotExist())
    }

    @Test
    fun `manager cannot invite a member who blocked them or whom they blocked`() {
        setTeamAdmin(TestData.member.id!!)
        val manager = memberRepository.findById(TestData.member.id!!).orElseThrow()
        val blockedManager = memberRepository.save(Member("blocker", "blocks-manager@duty.park", "pass"))
        val blockedByManager = memberRepository.save(Member("blocked", "blocked-by-manager@duty.park", "pass"))
        memberBlockRepository.save(MemberBlock(blocker = blockedManager, blocked = manager))
        memberBlockRepository.save(MemberBlock(blocker = manager, blocked = blockedByManager))

        for (target in listOf(blockedManager, blockedByManager)) {
            mockMvc.perform(
                MockMvcRequestBuilders.post("/api/teams/manage/{teamId}/members", TestData.team.id!!)
                    .param("memberId", target.id!!.toString())
                    .withAuth(TestData.member)
            )
                .andExpect(status().isBadRequest)
                .andExpect(jsonPath("$.code").value("team.member.blocked"))
        }

        em.flush()
        em.clear()
        assertThat(teamInvitations(blockedManager.id!!)).isEmpty()
        assertThat(teamInvitations(blockedByManager.id!!)).isEmpty()
    }

    @Test
    fun `invite returns code-first bad request when member already belongs to a team`() {
        setTeamAdmin(TestData.member.id!!)

        mockMvc.perform(
            MockMvcRequestBuilders.post("/api/teams/manage/{teamId}/members", TestData.team.id!!)
                .param("memberId", TestData.member.id!!.toString())
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("team.member.alreadyAssigned"))
    }

    @Test
    fun `manager can remove member from team`() {
        setTeamAdmin(TestData.member.id!!)
        val member = memberRepository.save(Member("removee", "removee@duty.park", "pass"))
        val team = teamRepository.findById(TestData.team.id!!).orElseThrow()
        team.addMember(member)
        teamRepository.save(team)

        mockMvc.perform(
            MockMvcRequestBuilders.delete("/api/teams/manage/{teamId}/members", TestData.team.id!!)
                .param("memberId", member.id!!.toString())
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)

        val updatedMember = memberRepository.findById(member.id!!).orElseThrow()
        assertThat(updatedMember.team).isNull()
    }

    @Test
    fun `remove member returns code-first bad request when member does not belong to team`() {
        setTeamAdmin(TestData.member.id!!)
        val outsider = memberRepository.save(Member("outsider", "outsider@duty.park", "pass"))

        mockMvc.perform(
            MockMvcRequestBuilders.delete("/api/teams/manage/{teamId}/members", TestData.team.id!!)
                .param("memberId", outsider.id!!.toString())
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("team.member.notInTeam"))
    }

    @Test
    fun `members endpoint requires login`() {
        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/teams/manage/members")
                .param("teamId", TestData.team.id!!.toString())
                .param("keyword", "candidate")
                .param("page", "0")
                .param("size", "10")
                .accept(MediaType.APPLICATION_JSON)
        )
            .andExpect(status().isUnauthorized)
            .andExpect(jsonPath("$.code").value("auth.required"))
            .andDo(
                document(
                    "teams/manage/search-members-unauthorized",
                    queryParameters(
                        parameterWithName("teamId").description("Team ID that the caller manages"),
                        parameterWithName("keyword").description("Search keyword for member name"),
                        parameterWithName("page").description("Page number (0-based)"),
                        parameterWithName("size").description("Page size")
                    ),
                    standardErrorResponseFields("Machine-readable error code (`auth.required`)")
                )
            )
    }

    @Test
    fun `non-manager cannot search invite members`() {
        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/teams/manage/members")
                .param("teamId", TestData.team.id!!.toString())
                .param("keyword", "candidate")
                .param("page", "0")
                .param("size", "10")
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("team.manage.forbidden"))
            .andDo(
                document(
                    "teams/manage/search-members-forbidden",
                    queryParameters(
                        parameterWithName("teamId").description("Team ID that the caller manages"),
                        parameterWithName("keyword").description("Search keyword for member name"),
                        parameterWithName("page").description("Page number (0-based)"),
                        parameterWithName("size").description("Page size")
                    ),
                    standardErrorResponseFields("Machine-readable error code (`team.manage.forbidden`)")
                )
            )
    }

    @Test
    fun `manager can search invite members for team`() {
        setTeamAdmin(TestData.member.id!!)
        val member = memberRepository.save(Member("candidate", "candidate@duty.park", "pass"))

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/teams/manage/members")
                .param("teamId", TestData.team.id!!.toString())
                .param("keyword", "candidate")
                .param("page", "0")
                .param("size", "10")
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.content.length()").value(1))
            .andExpect(jsonPath("$.content[0].id").value(member.id))
            .andExpect(jsonPath("$.content[0].name").value(member.name))
            .andExpect(jsonPath("$.content[0].email").doesNotExist())
            .andExpect(jsonPath("$.content[0].kakaoId").doesNotExist())
            .andExpect(jsonPath("$.content[0].naverId").doesNotExist())
            .andExpect(jsonPath("$.content[0].hasPassword").doesNotExist())
            .andExpect(jsonPath("$.content[0].calendarVisibility").doesNotExist())
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "teams/manage/search-members",
                    queryParameters(
                        parameterWithName("teamId").description("Team ID that the caller manages"),
                        parameterWithName("keyword").description("Search keyword for member name"),
                        parameterWithName("page").description("Page number (0-based)"),
                        parameterWithName("size").description("Page size")
                    ),
                    responseFields(
                        fieldWithPath("content").description("List of invite candidates"),
                        fieldWithPath("content[].id").description("Member ID"),
                        fieldWithPath("content[].name").description("Member name"),
                        fieldWithPath("content[].teamId").description("Assigned team ID (nullable)"),
                        fieldWithPath("content[].team").description("Assigned team name (nullable)"),
                        fieldWithPath("content[].hasProfilePhoto").description("Whether the member has a profile photo"),
                        fieldWithPath("content[].profilePhotoVersion").description("Profile photo version for cache busting"),
                        fieldWithPath("totalPages").description("Total pages"),
                        fieldWithPath("totalElements").description("Total elements"),
                        fieldWithPath("first").description("Is first page"),
                        fieldWithPath("last").description("Is last page"),
                        fieldWithPath("size").description("Page size"),
                        fieldWithPath("number").description("Current page number"),
                        fieldWithPath("numberOfElements").description("Number of elements in current page"),
                        fieldWithPath("empty").description("Is empty"),
                        fieldWithPath("pageable").description("Pageable info"),
                        fieldWithPath("pageable.pageNumber").description("Page number"),
                        fieldWithPath("pageable.pageSize").description("Page size"),
                        fieldWithPath("pageable.sort").description("Sort info"),
                        fieldWithPath("pageable.sort.empty").description("Is sort empty"),
                        fieldWithPath("pageable.sort.sorted").description("Is sorted"),
                        fieldWithPath("pageable.sort.unsorted").description("Is unsorted"),
                        fieldWithPath("pageable.offset").description("Offset"),
                        fieldWithPath("pageable.paged").description("Is paged"),
                        fieldWithPath("pageable.unpaged").description("Is unpaged")
                    )
                )
            )
    }

    @Test
    fun `team admin can add and remove manager`() {
        setTeamAdmin(TestData.member.id!!)

        mockMvc.perform(
            MockMvcRequestBuilders.post("/api/teams/manage/{teamId}/manager", TestData.team.id!!)
                .param("memberId", TestData.member2.id!!.toString())
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)

        var team = teamRepository.findById(TestData.team.id!!).orElseThrow()
        assertThat(team.isManager(TestData.member2.id)).isTrue

        mockMvc.perform(
            MockMvcRequestBuilders.delete("/api/teams/manage/{teamId}/manager", TestData.team.id!!)
                .param("memberId", TestData.member2.id!!.toString())
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)

        team = teamRepository.findById(TestData.team.id!!).orElseThrow()
        assertThat(team.isManager(TestData.member2.id)).isFalse
    }

    @Test
    fun `add manager returns code-first bad request when member does not belong to team`() {
        setTeamAdmin(TestData.member.id!!)
        val outsider = memberRepository.save(Member("mgrout", "mgrout@duty.park", "pass"))

        mockMvc.perform(
            MockMvcRequestBuilders.post("/api/teams/manage/{teamId}/manager", TestData.team.id!!)
                .param("memberId", outsider.id!!.toString())
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("team.member.notInTeam"))
    }

    @Test
    fun `remove manager returns code-first bad request when member does not belong to team`() {
        setTeamAdmin(TestData.member.id!!)
        val outsider = memberRepository.save(Member("rmgout", "rmgout@duty.park", "pass"))

        mockMvc.perform(
            MockMvcRequestBuilders.delete("/api/teams/manage/{teamId}/manager", TestData.team.id!!)
                .param("memberId", outsider.id!!.toString())
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("team.member.notInTeam"))
    }

    @Test
    fun `only admin can add manager`() {
        mockMvc.perform(
            MockMvcRequestBuilders.post("/api/teams/manage/{teamId}/manager", TestData.team.id!!)
                .param("memberId", TestData.member2.id!!.toString())
                .withAuth(TestData.member)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("team.admin.required"))
    }

    @Test
    fun `plain team manager cannot change or clear team admin`() {
        setTeamAdmin(TestData.member2.id!!)
        addTeamManager(TestData.member.id!!)

        mockMvc.perform(
            MockMvcRequestBuilders.put("/api/teams/manage/{teamId}/admin", TestData.team.id!!)
                .param("memberId", TestData.member.id!!.toString())
                .withAuth(TestData.member)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("team.admin.required"))

        mockMvc.perform(
            MockMvcRequestBuilders.put("/api/teams/manage/{teamId}/admin", TestData.team.id!!)
                .withAuth(TestData.member)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("team.admin.required"))

        em.flush()
        em.clear()
        val team = teamRepository.findById(TestData.team.id!!).orElseThrow()
        assertThat(team.admin?.id).isEqualTo(TestData.member2.id)
    }

    @Test
    fun `removing a manager from the team deletes the manager role and revokes manage rights`() {
        setTeamAdmin(TestData.member.id!!)
        addTeamManager(TestData.member2.id!!)

        mockMvc.perform(
            MockMvcRequestBuilders.delete("/api/teams/manage/{teamId}/members", TestData.team.id!!)
                .param("memberId", TestData.member2.id!!.toString())
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)

        em.flush()
        em.clear()
        val team = teamRepository.findById(TestData.team.id!!).orElseThrow()
        assertThat(team.managers.map { it.member.id }).doesNotContain(TestData.member2.id)

        mockMvc.perform(
            MockMvcRequestBuilders.get("/api/teams/manage/{teamId}", TestData.team.id!!)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("team.manage.forbidden"))
    }

    @Test
    fun `team admin cannot be removed from the team before transferring admin`() {
        setTeamAdmin(TestData.member.id!!)
        addTeamManager(TestData.member2.id!!)

        mockMvc.perform(
            MockMvcRequestBuilders.delete("/api/teams/manage/{teamId}/members", TestData.team.id!!)
                .param("memberId", TestData.member.id!!.toString())
                .withAuth(TestData.member2)
        )
            .andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("team.member.adminTransferRequired"))

        mockMvc.perform(
            MockMvcRequestBuilders.delete("/api/teams/manage/{teamId}/members", TestData.team.id!!)
                .param("memberId", TestData.member.id!!.toString())
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("team.member.adminTransferRequired"))

        em.flush()
        em.clear()
        assertThat(memberRepository.findById(TestData.member.id!!).orElseThrow().team?.id)
            .isEqualTo(TestData.team.id)
    }

    @Test
    fun `stale admin and manager rows for members outside the team grant no team rights`() {
        setTeamAdmin(TestData.member.id!!)
        addTeamManager(TestData.member2.id!!)
        // Simulates rows left behind before removal cleaned them up.
        memberRepository.findById(TestData.member.id!!).orElseThrow().team = null
        memberRepository.findById(TestData.member2.id!!).orElseThrow().team = null
        em.flush()
        em.clear()

        for (staleMember in listOf(TestData.member, TestData.member2)) {
            mockMvc.perform(
                MockMvcRequestBuilders.get("/api/teams/manage/{teamId}", TestData.team.id!!)
                    .withAuth(staleMember)
            )
                .andExpect(status().isForbidden)
                .andExpect(jsonPath("$.code").value("team.manage.forbidden"))
        }

        mockMvc.perform(
            MockMvcRequestBuilders.post("/api/teams/manage/{teamId}/manager", TestData.team.id!!)
                .param("memberId", TestData.member2.id!!.toString())
                .withAuth(TestData.member)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("team.admin.required"))
    }

    private fun teamInvitations(memberId: Long): List<Notification> =
        notificationRepository.findAll().filter {
            it.member.id == memberId && it.type == NotificationType.TEAM_INVITE_RECEIVED
        }

    private fun addTeamManager(memberId: Long) {
        val team = teamRepository.findById(TestData.team.id!!).orElseThrow()
        val member = memberRepository.findById(memberId).orElseThrow()
        team.addManager(member)
        em.flush()
        em.clear()
    }

    private fun setTeamAdmin(memberId: Long) {
        val team = teamRepository.findById(TestData.team.id!!).orElseThrow()
        val member = memberRepository.findById(memberId).orElseThrow()
        team.changeAdmin(member)
        teamRepository.save(team)
        em.flush()
        em.clear()
    }

    private fun validFile(): MockMultipartFile {
        return MockMultipartFile(
            "file",
            "duty.xlsx",
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            "dummy".toByteArray()
        )
    }

    private fun standardErrorResponseFields(codeDescription: String) = responseFields(
        fieldWithPath("status").type(JsonFieldType.NUMBER).description("HTTP status code"),
        fieldWithPath("code").type(JsonFieldType.STRING).description(codeDescription),
        fieldWithPath("details").type(JsonFieldType.OBJECT).optional().description("Additional error details"),
        fieldWithPath("fieldErrors").type(JsonFieldType.ARRAY).optional().description("Field validation errors")
    )
}
