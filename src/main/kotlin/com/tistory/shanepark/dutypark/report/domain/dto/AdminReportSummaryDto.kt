package com.tistory.shanepark.dutypark.report.domain.dto

import com.tistory.shanepark.dutypark.report.domain.entity.ContentReport
import com.tistory.shanepark.dutypark.report.domain.enums.ReportAction
import com.tistory.shanepark.dutypark.report.domain.enums.ReportDismissReason
import com.tistory.shanepark.dutypark.report.domain.enums.ReportReason
import com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus
import com.tistory.shanepark.dutypark.report.domain.enums.ReportTargetType
import java.time.Duration
import java.time.LocalDateTime
import java.util.*

data class AdminReportSummaryDto(
    val id: UUID,
    val targetType: ReportTargetType,
    val targetId: String,
    val reason: ReportReason,
    val status: ReportStatus,
    val createdAt: LocalDateTime,
    val resolvedAt: LocalDateTime?,
    val elapsedMinutes: Long,
    val reporter: ReportPartyDto?,
    val reportedMember: ReportPartyDto?,
    val reporterName: String,
    val reportedMemberName: String,
    val snapshotPreview: String,
    val actions: List<ReportAction>,
    val dismissReason: ReportDismissReason?,
) {
    companion object {
        private const val SNAPSHOT_PREVIEW_LENGTH = 100

        fun of(report: ContentReport, now: LocalDateTime = LocalDateTime.now()): AdminReportSummaryDto {
            return AdminReportSummaryDto(
                id = report.id,
                targetType = report.targetType,
                targetId = report.targetId,
                reason = report.reason,
                status = report.status,
                createdAt = report.createdDate,
                resolvedAt = report.resolvedAt,
                elapsedMinutes = elapsedMinutes(report, now),
                reporter = ReportPartyDto.of(report.reporter),
                reportedMember = ReportPartyDto.of(report.reportedMember),
                reporterName = report.reporterName,
                reportedMemberName = report.reportedMemberName,
                snapshotPreview = snapshotPreview(report.contentSnapshot),
                actions = report.actions,
                dismissReason = report.dismissReason,
            )
        }

        fun snapshotPreview(contentSnapshot: String): String {
            return contentSnapshot.lineSequence().firstOrNull().orEmpty().take(SNAPSHOT_PREVIEW_LENGTH)
        }

        /** Open reports count up to now; closed ones stop at the moment they were closed. */
        fun elapsedMinutes(report: ContentReport, now: LocalDateTime): Long {
            val end = if (report.status == ReportStatus.OPEN) now else report.resolvedAt ?: now
            return Duration.between(report.createdDate, end).toMinutes().coerceAtLeast(0)
        }
    }
}
