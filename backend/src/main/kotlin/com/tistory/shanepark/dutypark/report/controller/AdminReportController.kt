package com.tistory.shanepark.dutypark.report.controller

import com.tistory.shanepark.dutypark.common.domain.dto.PageResponse
import com.tistory.shanepark.dutypark.member.domain.annotation.Login
import com.tistory.shanepark.dutypark.report.domain.dto.AdminReportDetailDto
import com.tistory.shanepark.dutypark.report.domain.dto.AdminReportSummaryDto
import com.tistory.shanepark.dutypark.report.domain.dto.ChangeReportDecisionRequest
import com.tistory.shanepark.dutypark.report.domain.dto.DismissReportRequest
import com.tistory.shanepark.dutypark.report.domain.dto.ResolveReportRequest
import com.tistory.shanepark.dutypark.report.domain.dto.UpdateReportMemoRequest
import com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus
import com.tistory.shanepark.dutypark.report.service.AdminReportService
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import jakarta.validation.Valid
import org.springframework.core.io.Resource
import org.springframework.core.io.UrlResource
import org.springframework.http.CacheControl
import org.springframework.http.MediaType
import org.springframework.http.ResponseEntity
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PatchMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.RestController
import java.nio.file.Files
import java.util.UUID

@RestController
@RequestMapping("/admin/api/reports")
class AdminReportController(
    private val adminReportService: AdminReportService,
) {

    @GetMapping
    fun findReports(
        @RequestParam(required = false) status: String?,
        @RequestParam(required = false) reportedMemberId: Long?,
        @RequestParam(defaultValue = "0") page: Int,
        @RequestParam(defaultValue = "10") size: Int,
    ): PageResponse<AdminReportSummaryDto> {
        return PageResponse(adminReportService.findReports(parseStatus(status), reportedMemberId, page, size))
    }

    @GetMapping("/{reportId}")
    fun findReport(
        @PathVariable reportId: UUID,
    ): AdminReportDetailDto {
        return adminReportService.findReport(reportId)
    }

    @PostMapping("/{reportId}/resolve")
    fun resolve(
        @Login loginMember: LoginMember,
        @PathVariable reportId: UUID,
        @Valid @RequestBody request: ResolveReportRequest,
    ): AdminReportDetailDto {
        return adminReportService.resolve(reportId, request, loginMember)
    }

    @PostMapping("/{reportId}/dismiss")
    fun dismiss(
        @Login loginMember: LoginMember,
        @PathVariable reportId: UUID,
        @Valid @RequestBody request: DismissReportRequest,
    ): AdminReportDetailDto {
        return adminReportService.dismiss(reportId, request, loginMember)
    }

    @PostMapping("/{reportId}/decision")
    fun changeDecision(
        @Login loginMember: LoginMember,
        @PathVariable reportId: UUID,
        @Valid @RequestBody request: ChangeReportDecisionRequest,
    ): AdminReportDetailDto {
        return adminReportService.changeDecision(reportId, request, loginMember)
    }

    @PatchMapping("/{reportId}/memo")
    fun updateMemo(
        @Login loginMember: LoginMember,
        @PathVariable reportId: UUID,
        @Valid @RequestBody request: UpdateReportMemoRequest,
    ): AdminReportDetailDto {
        return adminReportService.updateMemo(reportId, request.memo, loginMember)
    }

    @GetMapping("/{reportId}/snapshot-photo")
    fun snapshotPhoto(
        @PathVariable reportId: UUID,
    ): ResponseEntity<Resource> {
        val photoPath = adminReportService.findSnapshotPhoto(reportId)
        val contentType = Files.probeContentType(photoPath) ?: MediaType.IMAGE_PNG_VALUE
        return ResponseEntity.ok()
            .cacheControl(CacheControl.noStore().cachePrivate())
            .contentType(MediaType.parseMediaType(contentType))
            .body(UrlResource(photoPath.toUri()))
    }

    /** An omitted or `ALL` status means "every report"; anything else must name a [ReportStatus]. */
    private fun parseStatus(status: String?): ReportStatus? {
        val value = status?.trim().orEmpty()
        if (value.isEmpty() || value.equals(ALL_STATUSES, ignoreCase = true)) {
            return null
        }
        return ReportStatus.valueOf(value.uppercase())
    }

    companion object {
        private const val ALL_STATUSES = "ALL"
    }

}
