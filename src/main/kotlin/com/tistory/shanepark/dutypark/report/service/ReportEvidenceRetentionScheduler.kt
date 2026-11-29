package com.tistory.shanepark.dutypark.report.service

import com.tistory.shanepark.dutypark.common.config.logger
import com.tistory.shanepark.dutypark.common.logging.auditEventAfterCommit
import com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus
import com.tistory.shanepark.dutypark.report.repository.ContentReportRepository
import org.springframework.scheduling.annotation.Scheduled
import org.springframework.stereotype.Component
import org.springframework.transaction.annotation.Transactional
import java.time.LocalDateTime

/** Deletes report snapshot photos 180 days after the report closed; the report row is kept. */
@Component
class ReportEvidenceRetentionScheduler(
    private val contentReportRepository: ContentReportRepository,
    private val reportEvidenceService: ReportEvidenceService,
) {
    private val log = logger()

    @Scheduled(cron = "0 10 3 * * *")
    @Transactional
    fun purgeExpiredSnapshotPhotos() {
        purgeExpiredSnapshotPhotos(LocalDateTime.now())
    }

    fun purgeExpiredSnapshotPhotos(now: LocalDateTime): Int {
        val cutoff = now.minusDays(RETENTION_DAYS)
        val expired = contentReportRepository
            .findAllBySnapshotPhotoPathIsNotNullAndStatusNotAndResolvedAtBefore(ReportStatus.OPEN, cutoff)
        expired.forEach { reportEvidenceService.purgeSnapshotPhoto(it, now) }
        if (expired.isNotEmpty()) {
            log.auditEventAfterCommit(
                "report_snapshot_photo_cleanup_completed", null,
                details = mapOf("purgedCount" to expired.size, "cutoffDate" to cutoff),
            )
        }
        return expired.size
    }

    companion object {
        const val RETENTION_DAYS = 180L
    }
}
