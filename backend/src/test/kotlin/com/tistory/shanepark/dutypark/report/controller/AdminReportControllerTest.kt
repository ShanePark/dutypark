package com.tistory.shanepark.dutypark.report.controller

import com.tistory.shanepark.dutypark.RestDocsTest
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.attachment.service.StoragePathResolver
import com.tistory.shanepark.dutypark.report.domain.dto.ChangeReportDecisionRequest
import com.tistory.shanepark.dutypark.report.domain.dto.DismissReportRequest
import com.tistory.shanepark.dutypark.report.domain.dto.ResolveReportRequest
import com.tistory.shanepark.dutypark.report.domain.dto.UpdateReportMemoRequest
import com.tistory.shanepark.dutypark.report.domain.entity.ContentReport
import com.tistory.shanepark.dutypark.report.domain.enums.ReportAction
import com.tistory.shanepark.dutypark.report.domain.enums.ReportDismissReason
import com.tistory.shanepark.dutypark.report.domain.enums.ReportReason
import com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus
import com.tistory.shanepark.dutypark.report.domain.enums.ReportTargetType
import com.tistory.shanepark.dutypark.report.repository.ContentReportRepository
import com.tistory.shanepark.dutypark.schedule.domain.entity.Schedule
import com.tistory.shanepark.dutypark.schedule.repository.ScheduleRepository
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.http.MediaType
import org.springframework.restdocs.mockmvc.MockMvcRestDocumentation.document
import org.springframework.restdocs.mockmvc.RestDocumentationRequestBuilders
import org.springframework.restdocs.payload.JsonFieldType
import org.springframework.restdocs.payload.PayloadDocumentation.fieldWithPath
import org.springframework.restdocs.payload.PayloadDocumentation.requestFields
import org.springframework.restdocs.payload.PayloadDocumentation.responseFields
import org.springframework.restdocs.payload.PayloadDocumentation.subsectionWithPath
import org.springframework.restdocs.request.RequestDocumentation.parameterWithName
import org.springframework.restdocs.request.RequestDocumentation.pathParameters
import org.springframework.restdocs.request.RequestDocumentation.queryParameters
import org.springframework.test.web.servlet.result.MockMvcResultHandlers
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.content
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.header
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.status
import java.nio.file.Files
import java.time.LocalDateTime

class AdminReportControllerTest : RestDocsTest() {

    @Autowired
    lateinit var contentReportRepository: ContentReportRepository

    @Autowired
    lateinit var scheduleRepository: ScheduleRepository

    @Autowired
    lateinit var storagePathResolver: StoragePathResolver

    @Test
    fun `admin report list`() {
        saveReport()
        saveReport(status = ReportStatus.RESOLVED)
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/admin/api/reports")
                .param("status", "OPEN")
                .param("reportedMemberId", TestData.member2.id.toString())
                .param("page", "0")
                .param("size", "10")
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.totalElements").value(1))
            .andExpect(jsonPath("$.content[0].status").value("OPEN"))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "admin/reports-list",
                    queryParameters(
                        parameterWithName("status").optional()
                            .description("Report status filter (`OPEN`, `RESOLVED`, `DISMISSED`, `CANCELED`). Omitted or `ALL` returns every report"),
                        parameterWithName("reportedMemberId").optional()
                            .description("Only reports against this member"),
                        parameterWithName("page").optional().description("Page number (0-based)"),
                        parameterWithName("size").optional().description("Page size (default 10, max 100)"),
                    ),
                    responseFields(
                        fieldWithPath("content").description("Open reports oldest first, then closed reports newest first"),
                        fieldWithPath("content[].id").description("Report ID"),
                        fieldWithPath("content[].targetType").description("Reported target type (`MEMBER`, `SCHEDULE`, `TODO`)"),
                        fieldWithPath("content[].targetId").description("Target identifier"),
                        fieldWithPath("content[].reason").description("Report reason"),
                        fieldWithPath("content[].status").description("Report status"),
                        fieldWithPath("content[].createdAt").description("Report submission time"),
                        fieldWithPath("content[].resolvedAt").type(JsonFieldType.STRING).optional()
                            .description("Time the report was closed"),
                        fieldWithPath("content[].elapsedMinutes")
                            .description("Minutes open: until now while OPEN, until resolvedAt once closed"),
                        fieldWithPath("content[].actions").description("Actions recorded when the report was resolved"),
                        fieldWithPath("content[].dismissReason").type(JsonFieldType.STRING).optional()
                            .description("Dismiss reason when the report was dismissed"),
                        subsectionWithPath("content[].reporter").optional()
                            .description("Reporter account, or null once the account is deleted"),
                        subsectionWithPath("content[].reportedMember").optional()
                            .description("Reported account, or null once the account is deleted"),
                        fieldWithPath("content[].reporterName").description("Reporter name captured when the report was filed"),
                        fieldWithPath("content[].reportedMemberName").description("Reported member name captured when the report was filed"),
                        fieldWithPath("content[].snapshotPreview").description("First line of the content snapshot, max 100 chars"),
                        fieldWithPath("totalPages").description("Total pages"),
                        fieldWithPath("totalElements").description("Total elements"),
                        fieldWithPath("first").description("Is first page"),
                        fieldWithPath("last").description("Is last page"),
                        fieldWithPath("size").description("Page size"),
                        fieldWithPath("number").description("Current page number"),
                        fieldWithPath("numberOfElements").description("Number of elements in current page"),
                        fieldWithPath("empty").description("Is empty"),
                        subsectionWithPath("pageable").description("Pageable info"),
                    )
                )
            )
    }

    @Test
    fun `admin report list without status returns every report`() {
        saveReport()
        saveReport(status = ReportStatus.DISMISSED)
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/admin/api/reports")
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.totalElements").value(2))
    }

    @Test
    fun `admin report list with ALL status returns every report`() {
        saveReport()
        saveReport(status = ReportStatus.RESOLVED)
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/admin/api/reports")
                .param("status", "ALL")
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.totalElements").value(2))
    }

    @Test
    fun `admin report detail`() {
        val report = saveReport(detail = "Keeps sending spam links")
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/admin/api/reports/{reportId}", report.id)
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.detail").value("Keeps sending spam links"))
            .andExpect(jsonPath("$.targetExists").value(true))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "admin/reports-detail",
                    pathParameters(parameterWithName("reportId").description("Report ID")),
                    detailResponseFields(),
                )
            )
    }

    @Test
    fun `admin resolves a report with actions`() {
        val schedule = saveSchedule()
        val report = saveReport(targetType = ReportTargetType.SCHEDULE, targetId = schedule.id.toString())
        val duplicate = saveReport(targetType = ReportTargetType.SCHEDULE, targetId = schedule.id.toString())
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/admin/api/reports/{reportId}/resolve", report.id)
                .contentType(MediaType.APPLICATION_JSON)
                .accept(MediaType.APPLICATION_JSON)
                .content(
                    objectMapper.writeValueAsString(
                        ResolveReportRequest(actions = listOf(ReportAction.DELETE_CONTENT), memo = "Spam removed")
                    )
                )
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("RESOLVED"))
            .andExpect(jsonPath("$.actions[0]").value("DELETE_CONTENT"))
            .andExpect(jsonPath("$.adminMemo").value("Spam removed"))
            .andExpect(jsonPath("$.targetExists").value(false))
            .andExpect(jsonPath("$.sameTargetOpenCount").value(0))
            .andExpect(jsonPath("$.history[0].action").value("CLOSE_REPORT"))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "admin/reports-resolve",
                    pathParameters(parameterWithName("reportId").description("Report ID")),
                    requestFields(
                        fieldWithPath("actions").type(JsonFieldType.ARRAY)
                            .description(
                                "Actions to apply (`DELETE_CONTENT`, `REMOVE_PROFILE_PHOTO`, `RESET_NAME`, " +
                                    "`SUSPEND_MEMBER`, or `RECORD_ONLY` alone)"
                            ),
                        fieldWithPath("memo").type(JsonFieldType.STRING).optional()
                            .description("Internal memo (max 1000 chars). Blank keeps the current memo"),
                        fieldWithPath("includeSameTargetOpen").type(JsonFieldType.BOOLEAN).optional()
                            .description("Also close the other open reports for the same target (default true)"),
                        fieldWithPath("expectedScheduleVersion").type(JsonFieldType.NUMBER).optional()
                            .description("Current schedule version the admin reviewed before deleting a changed target"),
                    ),
                    detailResponseFields(),
                )
            )

        assertThat(scheduleRepository.findById(schedule.id)).isEmpty
        assertThat(contentReportRepository.findById(duplicate.id).orElseThrow().status).isEqualTo(ReportStatus.RESOLVED)
    }

    @Test
    fun `admin dismisses a report`() {
        val report = saveReport()
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/admin/api/reports/{reportId}/dismiss", report.id)
                .contentType(MediaType.APPLICATION_JSON)
                .accept(MediaType.APPLICATION_JSON)
                .content(
                    objectMapper.writeValueAsString(
                        DismissReportRequest(reason = ReportDismissReason.NOT_VIOLATION, memo = "No rule broken")
                    )
                )
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("DISMISSED"))
            .andExpect(jsonPath("$.dismissReason").value("NOT_VIOLATION"))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "admin/reports-dismiss",
                    pathParameters(parameterWithName("reportId").description("Report ID")),
                    requestFields(
                        fieldWithPath("reason").type(JsonFieldType.STRING)
                            .description("Dismiss reason (`NOT_VIOLATION`, `DUPLICATE`, `INSUFFICIENT_INFO`, `OTHER`)"),
                        fieldWithPath("memo").type(JsonFieldType.STRING).optional()
                            .description("Internal memo (max 1000 chars). Blank keeps the current memo"),
                        fieldWithPath("includeSameTargetOpen").type(JsonFieldType.BOOLEAN).optional()
                            .description("Also close the other open reports for the same target (default true)"),
                    ),
                    detailResponseFields(),
                )
            )
    }

    @Test
    fun `admin cannot close a report twice`() {
        val report = saveReport(status = ReportStatus.RESOLVED)
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/admin/api/reports/{reportId}/dismiss", report.id)
                .contentType(MediaType.APPLICATION_JSON)
                .accept(MediaType.APPLICATION_JSON)
                .content(objectMapper.writeValueAsString(DismissReportRequest(reason = ReportDismissReason.OTHER)))
                .withAuth(TestData.admin)
        )
            .andExpect(status().isConflict)
            .andExpect(jsonPath("$.code").value("report.alreadyClosed"))
    }

    @Test
    fun `admin changes a closed report decision`() {
        val report = saveReport()
        em.flush()
        em.clear()
        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/admin/api/reports/{reportId}/dismiss", report.id)
                .contentType(MediaType.APPLICATION_JSON)
                .content(objectMapper.writeValueAsString(DismissReportRequest(reason = ReportDismissReason.OTHER)))
                .withAuth(TestData.admin)
        ).andExpect(status().isOk)

        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/admin/api/reports/{reportId}/decision", report.id)
                .contentType(MediaType.APPLICATION_JSON)
                .accept(MediaType.APPLICATION_JSON)
                .content(
                    objectMapper.writeValueAsString(
                        ChangeReportDecisionRequest(status = ReportStatus.RESOLVED, reason = "Missed the context")
                    )
                )
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("RESOLVED"))
            .andExpect(jsonPath("$.actions[0]").value("RECORD_ONLY"))
            .andExpect(jsonPath("$.history[1].action").value("CHANGE_REPORT_DECISION"))
            .andExpect(jsonPath("$.history[1].reason").value("Missed the context"))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "admin/reports-decision",
                    pathParameters(parameterWithName("reportId").description("Report ID")),
                    requestFields(
                        fieldWithPath("status").type(JsonFieldType.STRING)
                            .description("New decision (`RESOLVED` or `DISMISSED`)"),
                        fieldWithPath("dismissReason").type(JsonFieldType.STRING).optional()
                            .description("Required when switching to `DISMISSED`"),
                        fieldWithPath("reason").type(JsonFieldType.STRING)
                            .description("Why the decision changed (max 500 chars)"),
                    ),
                    detailResponseFields(),
                )
            )
    }

    @Test
    fun `decision change requires a reason`() {
        val report = saveReport(status = ReportStatus.DISMISSED)
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/admin/api/reports/{reportId}/decision", report.id)
                .contentType(MediaType.APPLICATION_JSON)
                .content(objectMapper.writeValueAsString(ChangeReportDecisionRequest(status = ReportStatus.RESOLVED)))
                .withAuth(TestData.admin)
        )
            .andExpect(status().isBadRequest)
    }

    @Test
    fun `admin saves a memo without closing the report`() {
        val report = saveReport()
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/admin/api/reports/{reportId}/memo", report.id)
                .contentType(MediaType.APPLICATION_JSON)
                .accept(MediaType.APPLICATION_JSON)
                .content(objectMapper.writeValueAsString(UpdateReportMemoRequest(memo = "Waiting for more reports")))
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("OPEN"))
            .andExpect(jsonPath("$.adminMemo").value("Waiting for more reports"))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "admin/reports-memo",
                    pathParameters(parameterWithName("reportId").description("Report ID")),
                    requestFields(
                        fieldWithPath("memo").type(JsonFieldType.STRING).optional()
                            .description("Internal memo (max 1000 chars). Blank or null clears it"),
                    ),
                    detailResponseFields(),
                )
            )
    }

    @Test
    fun `admin reads the snapshot photo`() {
        val report = saveReport()
        val relativePath = "REPORT_EVIDENCE/${report.id}/photo.png"
        val file = storagePathResolver.getStorageRoot().resolve(relativePath)
        Files.createDirectories(file.parent)
        Files.write(file, byteArrayOf(1, 2, 3))
        report.snapshotPhotoPath = relativePath
        em.flush()
        em.clear()

        try {
            mockMvc.perform(
                RestDocumentationRequestBuilders.get("/admin/api/reports/{reportId}/snapshot-photo", report.id)
                    .withAuth(TestData.admin)
            )
                .andExpect(status().isOk)
                .andExpect(header().string("Cache-Control", org.hamcrest.Matchers.containsString("no-store")))
                .andExpect(content().bytes(byteArrayOf(1, 2, 3)))
                .andDo(
                    document(
                        "admin/reports-snapshot-photo",
                        pathParameters(parameterWithName("reportId").description("Report ID")),
                    )
                )
        } finally {
            Files.deleteIfExists(file)
        }
    }

    @Test
    fun `missing snapshot photo returns not found`() {
        val report = saveReport()
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/admin/api/reports/{reportId}/snapshot-photo", report.id)
                .withAuth(TestData.admin)
        )
            .andExpect(status().isNotFound)
    }

    @Test
    fun `unknown report returns not found`() {
        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/admin/api/reports/{reportId}", java.util.UUID.randomUUID())
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.admin)
        )
            .andExpect(status().isNotFound)
    }

    private fun detailResponseFields() = responseFields(
        fieldWithPath("id").description("Report ID"),
        fieldWithPath("targetType").description("Reported target type (`MEMBER`, `SCHEDULE`, `TODO`)"),
        fieldWithPath("targetId").description("Target identifier"),
        fieldWithPath("reason").description("Report reason"),
        fieldWithPath("status").description("Report status"),
        fieldWithPath("createdAt").description("Report submission time"),
        fieldWithPath("elapsedMinutes").description("Minutes open: until now while OPEN, until resolvedAt once closed"),
        subsectionWithPath("reporter").optional()
            .description("Reporter account, or null once the account is deleted"),
        subsectionWithPath("reportedMember").optional()
            .description("Reported account, or null once the account is deleted"),
        fieldWithPath("reporterName").description("Reporter name captured when the report was filed"),
        fieldWithPath("reportedMemberName").description("Reported member name captured when the report was filed"),
        fieldWithPath("snapshotPreview").description("First line of the content snapshot, max 100 chars"),
        fieldWithPath("detail").type(JsonFieldType.STRING).optional().description("Reporter supplied detail"),
        fieldWithPath("contentSnapshot").description("Content summary captured when the report was filed"),
        fieldWithPath("targetExists").description("Whether the reported content still exists"),
        fieldWithPath("adminMemo").type(JsonFieldType.STRING).optional().description("Admin memo"),
        fieldWithPath("resolvedAt").type(JsonFieldType.STRING).optional().description("Time the report was handled"),
        fieldWithPath("resolvedById").type(JsonFieldType.NUMBER).optional()
            .description("ID of the admin who handled the report"),
        fieldWithPath("resolvedByName").type(JsonFieldType.STRING).optional()
            .description("Name of the admin who handled the report"),
        fieldWithPath("actions").description("Actions recorded when the report was resolved"),
        fieldWithPath("dismissReason").type(JsonFieldType.STRING).optional()
            .description("Dismiss reason when the report was dismissed"),
        fieldWithPath("snapshotPhotoAvailable").description("Whether the report-time profile photo copy can be fetched"),
        fieldWithPath("snapshotPhotoPurgedAt").type(JsonFieldType.STRING).optional()
            .description("Time the snapshot photo copy was purged by retention"),
        subsectionWithPath("sameTargetReports").description("Other reports for the same target, newest first"),
        fieldWithPath("sameTargetOpenCount").description("Number of other open reports for the same target"),
        subsectionWithPath("history").description("Admin action log rows for this report, oldest first"),
        fieldWithPath("scheduleVersion").type(JsonFieldType.NUMBER).optional()
            .description("Immutable schedule version selected by the reporter"),
        fieldWithPath("scheduleEvidence").type(JsonFieldType.STRING).optional()
            .description("Pinned schedule snapshot and field authorship metadata as JSON"),
        fieldWithPath("targetVersionChanged").description("Whether the live schedule differs from the reported version"),
        fieldWithPath("currentScheduleVersion").type(JsonFieldType.NUMBER).optional()
            .description("Current version requiring explicit admin review when the target has changed"),
        subsectionWithPath("currentScheduleSnapshot").optional()
            .description("Current immutable schedule snapshot for admin review when the target has changed"),
    )

    private fun saveReport(
        targetType: ReportTargetType = ReportTargetType.MEMBER,
        targetId: String = TestData.member2.id!!.toString(),
        reason: ReportReason = ReportReason.SPAM,
        detail: String? = null,
        status: ReportStatus = ReportStatus.OPEN,
    ): ContentReport {
        val reporter = reload(TestData.member)
        val reported = reload(TestData.member2)
        val report = ContentReport(
            reporter = reporter,
            reportedMember = reported,
            targetType = targetType,
            targetId = targetId,
            reason = reason,
            detail = detail,
            contentSnapshot = "이름: ${reported.name}\n프로필 사진: 없음(version 0)",
            reporterName = reporter.name,
            reportedMemberName = reported.name,
        )
        report.status = status
        return contentReportRepository.save(report)
    }

    private fun saveSchedule(): Schedule {
        return scheduleRepository.save(
            Schedule(
                member = reload(TestData.member2),
                content = "회식",
                description = "설명",
                startDateTime = LocalDateTime.of(2026, 8, 18, 10, 0),
                endDateTime = LocalDateTime.of(2026, 8, 18, 11, 0),
            )
        )
    }

    private fun reload(member: Member): Member = memberRepository.findById(member.id!!).orElseThrow()

}
