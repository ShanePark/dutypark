package com.tistory.shanepark.dutypark.report.domain.dto

import com.tistory.shanepark.dutypark.admin.domain.dto.AdminActionLogDto
import com.tistory.shanepark.dutypark.report.domain.entity.ContentReport
import com.tistory.shanepark.dutypark.report.domain.enums.ReportAction
import com.tistory.shanepark.dutypark.report.domain.enums.ReportDismissReason
import com.tistory.shanepark.dutypark.report.domain.enums.ReportReason
import com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus
import com.tistory.shanepark.dutypark.report.domain.enums.ReportTargetType
import com.tistory.shanepark.dutypark.schedule.domain.dto.ScheduleSnapshot
import java.time.LocalDateTime
import java.util.*

data class AdminReportDetailDto(
    val id: UUID,
    val targetType: ReportTargetType,
    val targetId: String,
    val reason: ReportReason,
    val status: ReportStatus,
    val createdAt: LocalDateTime,
    val elapsedMinutes: Long,
    val reporter: ReportPartyDto?,
    val reportedMember: ReportPartyDto?,
    val reporterName: String,
    /** For member reports this is the member's name at report time. */
    val reportedMemberName: String,
    val snapshotPreview: String,
    val detail: String?,
    val contentSnapshot: String,
    val targetExists: Boolean,
    val adminMemo: String?,
    val resolvedAt: LocalDateTime?,
    val resolvedById: Long?,
    val resolvedByName: String?,
    val actions: List<ReportAction>,
    val dismissReason: ReportDismissReason?,
    val snapshotPhotoAvailable: Boolean,
    val snapshotPhotoPurgedAt: LocalDateTime?,
    val sameTargetReports: List<SameTargetReportDto>,
    val sameTargetOpenCount: Int,
    val history: List<AdminActionLogDto>,
    val scheduleVersion: Long? = null,
    val scheduleEvidence: String? = null,
    val targetVersionChanged: Boolean = false,
    val currentScheduleVersion: Long? = null,
    val currentScheduleSnapshot: ScheduleSnapshot? = null,
) {
    companion object {
        @Suppress("LongParameterList")
        fun of(
            report: ContentReport,
            targetExists: Boolean,
            resolvedByName: String?,
            snapshotPhotoAvailable: Boolean,
            sameTargetReports: List<SameTargetReportDto>,
            history: List<AdminActionLogDto>,
            targetVersionChanged: Boolean = false,
            currentScheduleVersion: Long? = null,
            currentScheduleSnapshot: ScheduleSnapshot? = null,
            now: LocalDateTime = LocalDateTime.now(),
        ): AdminReportDetailDto {
            return AdminReportDetailDto(
                id = report.id,
                targetType = report.targetType,
                targetId = report.targetId,
                reason = report.reason,
                status = report.status,
                createdAt = report.createdDate,
                elapsedMinutes = AdminReportSummaryDto.elapsedMinutes(report, now),
                reporter = ReportPartyDto.of(report.reporter),
                reportedMember = ReportPartyDto.of(report.reportedMember),
                reporterName = report.reporterName,
                reportedMemberName = report.reportedMemberName,
                snapshotPreview = AdminReportSummaryDto.snapshotPreview(report.contentSnapshot),
                detail = report.detail,
                contentSnapshot = report.contentSnapshot,
                targetExists = targetExists,
                adminMemo = report.adminMemo,
                resolvedAt = report.resolvedAt,
                resolvedById = report.resolvedBy,
                resolvedByName = resolvedByName,
                actions = report.actions,
                dismissReason = report.dismissReason,
                snapshotPhotoAvailable = snapshotPhotoAvailable,
                snapshotPhotoPurgedAt = report.snapshotPhotoPurgedAt,
                sameTargetReports = sameTargetReports,
                sameTargetOpenCount = sameTargetReports.count { it.status == ReportStatus.OPEN },
                history = history,
                scheduleVersion = report.scheduleVersion,
                scheduleEvidence = report.scheduleEvidence,
                targetVersionChanged = targetVersionChanged,
                currentScheduleVersion = currentScheduleVersion,
                currentScheduleSnapshot = currentScheduleSnapshot,
            )
        }
    }
}

data class SameTargetReportDto(
    val id: UUID,
    val status: ReportStatus,
    val reason: ReportReason,
    val reporterName: String,
    val createdAt: LocalDateTime,
) {
    companion object {
        fun of(report: ContentReport) = SameTargetReportDto(
            id = report.id,
            status = report.status,
            reason = report.reason,
            reporterName = report.reporterName,
            createdAt = report.createdDate,
        )
    }
}
