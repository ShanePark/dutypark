package com.tistory.shanepark.dutypark.report.repository

import com.tistory.shanepark.dutypark.report.domain.entity.ContentReport
import com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus
import com.tistory.shanepark.dutypark.report.domain.enums.ReportTargetType
import jakarta.persistence.LockModeType
import jakarta.persistence.QueryHint
import org.springframework.data.domain.Page
import org.springframework.data.domain.Pageable
import org.springframework.data.jpa.repository.JpaRepository
import org.springframework.data.jpa.repository.Lock
import org.springframework.data.jpa.repository.Query
import org.springframework.data.jpa.repository.QueryHints
import java.time.LocalDateTime
import java.util.*

interface ContentReportRepository : JpaRepository<ContentReport, UUID> {

    fun findFirstByReporterIdAndTargetTypeAndTargetIdAndStatus(
        reporterId: Long,
        targetType: ReportTargetType,
        targetId: String,
        status: ReportStatus,
    ): ContentReport?

    fun findFirstByReporterIdAndTargetTypeAndTargetIdAndScheduleVersionAndStatus(
        reporterId: Long,
        targetType: ReportTargetType,
        targetId: String,
        scheduleVersion: Long,
        status: ReportStatus,
    ): ContentReport?

    /**
     * Open reports first, oldest first, so the reports waiting longest lead the queue.
     * Closed reports follow, newest first. The ULID id breaks timestamp ties and keeps paging stable.
     */
    @Query(
        """
        SELECT r FROM ContentReport r
        WHERE (:status IS NULL OR r.status = :status)
        AND (:reportedMemberId IS NULL OR r.reportedMember.id = :reportedMemberId)
        ORDER BY
            CASE WHEN r.status = com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus.OPEN THEN 0 ELSE 1 END,
            CASE WHEN r.status = com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus.OPEN THEN r.createdDate END ASC,
            CASE WHEN r.status = com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus.OPEN THEN r.id END ASC,
            r.createdDate DESC,
            r.id DESC
        """,
        countQuery = """
        SELECT COUNT(r) FROM ContentReport r
        WHERE (:status IS NULL OR r.status = :status)
        AND (:reportedMemberId IS NULL OR r.reportedMember.id = :reportedMemberId)
        """,
    )
    fun findForAdmin(status: ReportStatus?, reportedMemberId: Long?, pageable: Pageable): Page<ContentReport>

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @QueryHints(QueryHint(name = "jakarta.persistence.lock.timeout", value = "5000"))
    @Query("SELECT r FROM ContentReport r WHERE r.id = :id")
    fun findByIdForUpdate(id: UUID): Optional<ContentReport>

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @QueryHints(QueryHint(name = "jakarta.persistence.lock.timeout", value = "5000"))
    @Query(
        """
        SELECT r FROM ContentReport r
        WHERE r.targetType = :targetType AND r.targetId = :targetId
        AND r.status = com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus.OPEN
        AND r.id <> :excludeId
        ORDER BY r.id
        """
    )
    fun findOpenSameTargetForUpdate(targetType: ReportTargetType, targetId: String, excludeId: UUID): List<ContentReport>

    fun findAllByTargetTypeAndTargetIdAndIdNotOrderByCreatedDateDescIdDesc(
        targetType: ReportTargetType,
        targetId: String,
        id: UUID,
    ): List<ContentReport>

    fun findAllByReporterIdOrderByCreatedDateDesc(reporterId: Long, pageable: Pageable): Page<ContentReport>

    fun countByReportedMemberId(reportedMemberId: Long): Long

    fun countByReportedMemberIdAndStatus(reportedMemberId: Long, status: ReportStatus): Long

    fun findAllBySnapshotPhotoPathIsNotNullAndStatusNotAndResolvedAtBefore(
        status: ReportStatus,
        resolvedAt: LocalDateTime,
    ): List<ContentReport>

}
