package com.tistory.shanepark.dutypark.report.service

import com.tistory.shanepark.dutypark.admin.domain.enums.AdminActionType
import com.tistory.shanepark.dutypark.admin.service.AdminActionLogService
import com.tistory.shanepark.dutypark.admin.service.AdminService
import com.tistory.shanepark.dutypark.common.config.logger
import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException
import com.tistory.shanepark.dutypark.common.logging.auditChangeAfterCommit
import com.tistory.shanepark.dutypark.common.logging.auditEventAfterCommit
import com.tistory.shanepark.dutypark.common.logging.toAuditActor
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.repository.MemberRepository
import com.tistory.shanepark.dutypark.member.service.ProfilePhotoService
import com.tistory.shanepark.dutypark.notification.event.ProfileNameResetEvent
import com.tistory.shanepark.dutypark.notification.event.ReportReviewedEvent
import com.tistory.shanepark.dutypark.report.domain.dto.AdminReportDetailDto
import com.tistory.shanepark.dutypark.report.domain.dto.AdminReportSummaryDto
import com.tistory.shanepark.dutypark.report.domain.dto.ChangeReportDecisionRequest
import com.tistory.shanepark.dutypark.report.domain.dto.DismissReportRequest
import com.tistory.shanepark.dutypark.report.domain.dto.ResolveReportRequest
import com.tistory.shanepark.dutypark.report.domain.dto.SameTargetReportDto
import com.tistory.shanepark.dutypark.report.domain.dto.ScheduleReportSnapshotDto
import com.tistory.shanepark.dutypark.report.domain.entity.ContentReport
import com.tistory.shanepark.dutypark.report.domain.enums.ReportAction
import com.tistory.shanepark.dutypark.report.domain.enums.ReportDismissReason
import com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus
import com.tistory.shanepark.dutypark.report.domain.enums.ReportTargetType
import com.tistory.shanepark.dutypark.report.repository.ContentReportRepository
import com.tistory.shanepark.dutypark.schedule.domain.entity.Schedule
import com.tistory.shanepark.dutypark.schedule.repository.ScheduleRepository
import com.tistory.shanepark.dutypark.schedule.service.ScheduleService
import com.tistory.shanepark.dutypark.schedule.service.ScheduleRevisionService
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import com.tistory.shanepark.dutypark.todo.domain.entity.Todo
import com.tistory.shanepark.dutypark.todo.repository.TodoRepository
import com.tistory.shanepark.dutypark.todo.service.TodoService
import org.springframework.context.ApplicationEventPublisher
import org.springframework.data.domain.Page
import org.springframework.data.domain.PageRequest
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import java.nio.file.Path
import java.time.LocalDateTime
import java.util.UUID

/**
 * Moderation of submitted reports. Content is removed through the internal delete methods of the
 * owning services, which skip the permission checks that only apply to the content owner.
 */
@Service
@Transactional(readOnly = true)
class AdminReportService(
    private val contentReportRepository: ContentReportRepository,
    private val memberRepository: MemberRepository,
    private val scheduleRepository: ScheduleRepository,
    private val todoRepository: TodoRepository,
    private val scheduleService: ScheduleService,
    private val todoService: TodoService,
    private val scheduleRevisionService: ScheduleRevisionService,
    private val profilePhotoService: ProfilePhotoService,
    private val adminService: AdminService,
    private val adminActionLogService: AdminActionLogService,
    private val reportEvidenceService: ReportEvidenceService,
    private val eventPublisher: ApplicationEventPublisher,
) {

    private val log = logger()

    fun findReports(status: ReportStatus?, reportedMemberId: Long?, page: Int, size: Int): Page<AdminReportSummaryDto> {
        if (page < 0 || size !in 1..MAX_PAGE_SIZE) throw BadRequestException()
        val now = LocalDateTime.now()
        return contentReportRepository.findForAdmin(status, reportedMemberId, PageRequest.of(page, size))
            .map { AdminReportSummaryDto.of(it, now) }
    }

    fun findReport(reportId: UUID): AdminReportDetailDto {
        return toDetail(contentReportRepository.findById(reportId).orElseThrow())
    }

    /** 조치 후 종결: runs every action and closes the reports in one transaction. */
    @Transactional
    fun resolve(reportId: UUID, request: ResolveReportRequest, actor: LoginMember): AdminReportDetailDto {
        val report = lockClosable(reportId)
        val actions = validateActions(report, request.actions)
        val reportedMember = report.reportedMember
        if (ReportAction.SUSPEND_MEMBER in actions) {
            adminService.checkSuspendable(requireNotNull(reportedMember), actor)
        }
        request.memo?.takeIf { it.isNotBlank() }?.let { report.adminMemo = it }

        actions.forEach { action ->
            when (action) {
                ReportAction.DELETE_CONTENT -> deleteContent(report, request.expectedScheduleVersion, actor)
                ReportAction.REMOVE_PROFILE_PHOTO -> removeProfilePhoto(report, requireNotNull(reportedMember), actor)
                ReportAction.RESET_NAME -> resetName(report, requireNotNull(reportedMember), actor)
                ReportAction.SUSPEND_MEMBER -> adminService.suspendMember(
                    memberId = requireNotNull(reportedMember).id!!,
                    reason = report.adminMemo?.trim()?.takeIf { it.isNotEmpty() }
                        ?.take(AdminService.SUSPEND_REASON_MAX_LENGTH) ?: DEFAULT_SUSPEND_REASON,
                    actor = actor,
                    reportId = report.id,
                )
                ReportAction.RECORD_ONLY -> Unit
            }
        }

        close(report, ReportStatus.RESOLVED, actions, null, request.includeSameTargetOpen, actor)
        return toDetail(report)
    }

    @Transactional
    fun dismiss(reportId: UUID, request: DismissReportRequest, actor: LoginMember): AdminReportDetailDto {
        val reason = requireNotNull(request.reason)
        val report = lockClosable(reportId)
        request.memo?.takeIf { it.isNotBlank() }?.let { report.adminMemo = it }
        close(report, ReportStatus.DISMISSED, emptyList(), reason, request.includeSameTargetOpen, actor)
        return toDetail(report)
    }

    /** 결정 변경: switches a closed report between RESOLVED and DISMISSED without running or undoing actions. */
    @Transactional
    fun changeDecision(reportId: UUID, request: ChangeReportDecisionRequest, actor: LoginMember): AdminReportDetailDto {
        val status = requireNotNull(request.status)
        if (status != ReportStatus.RESOLVED && status != ReportStatus.DISMISSED) throw BadRequestException()
        val reason = request.reason?.trim().orEmpty()
        if (reason.isEmpty()) throw BadRequestException("report.decision.reasonRequired")

        val report = contentReportRepository.findByIdForUpdate(reportId).orElseThrow()
        when (report.status) {
            ReportStatus.CANCELED -> throw ReportConflictException("report.canceled")
            ReportStatus.OPEN -> throw ReportConflictException("report.notClosed")
            else -> Unit
        }
        if (report.status == status) throw ReportConflictException("report.decision.unchanged")
        val dismissReason = if (status == ReportStatus.DISMISSED) {
            request.dismissReason ?: throw BadRequestException("report.decision.dismissReasonRequired")
        } else {
            null
        }

        val fromStatus = report.status
        val fromDismissReason = report.dismissReason
        report.status = status
        report.actions = if (status == ReportStatus.RESOLVED) listOf(ReportAction.RECORD_ONLY) else emptyList()
        report.dismissReason = dismissReason
        report.resolvedAt = LocalDateTime.now()
        report.resolvedBy = actor.id

        adminActionLogService.record(
            actor = actor,
            action = AdminActionType.CHANGE_REPORT_DECISION,
            targetMember = report.reportedMember,
            reportId = report.id,
            reason = reason,
            details = mapOf(
                "fromStatus" to fromStatus.name,
                "toStatus" to status.name,
                "fromDismissReason" to fromDismissReason?.name,
                "toDismissReason" to dismissReason?.name,
            ),
        )
        log.auditChangeAfterCommit(
            "report.decision_changed", actor.toAuditActor(),
            target = reportTarget(report),
            before = mapOf("status" to fromStatus, "dismissReason" to fromDismissReason),
            after = mapOf("status" to status, "dismissReason" to dismissReason),
        )
        return toDetail(report)
    }

    /** Note only: allowed in every status and leaves no history row. */
    @Transactional
    fun updateMemo(reportId: UUID, memo: String?, actor: LoginMember): AdminReportDetailDto {
        val report = contentReportRepository.findByIdForUpdate(reportId).orElseThrow()
        val newMemo = memo?.takeIf { it.isNotBlank() }
        if (report.adminMemo != newMemo) {
            report.adminMemo = newMemo
            log.auditEventAfterCommit(
                "report.memo_updated", actor.toAuditActor(),
                target = reportTarget(report),
                details = mapOf("cleared" to (newMemo == null)),
            )
        }
        return toDetail(report)
    }

    fun findSnapshotPhoto(reportId: UUID): Path {
        val report = contentReportRepository.findById(reportId).orElseThrow()
        if (report.snapshotPhotoPurgedAt != null) throw NoSuchElementException()
        return reportEvidenceService.resolveSnapshotPhoto(report) ?: throw NoSuchElementException()
    }

    private fun lockClosable(reportId: UUID): ContentReport {
        val report = contentReportRepository.findByIdForUpdate(reportId).orElseThrow()
        when (report.status) {
            ReportStatus.CANCELED -> throw ReportConflictException("report.canceled")
            ReportStatus.RESOLVED, ReportStatus.DISMISSED -> throw ReportConflictException("report.alreadyClosed")
            ReportStatus.OPEN -> Unit
        }
        return report
    }

    /** Returns the distinct actions in execution order. */
    private fun validateActions(report: ContentReport, requested: List<ReportAction>): List<ReportAction> {
        val actions = requested.distinct().sortedBy { it.ordinal }
        if (actions.isEmpty()) throw BadRequestException("report.actions.required")
        if (ReportAction.RECORD_ONLY in actions && actions.size > 1) {
            throw BadRequestException("report.actions.recordOnlyExclusive")
        }
        actions.forEach { action ->
            if (!action.appliesTo(report.targetType) || (action.needsReportedMember && report.reportedMember == null)) {
                throw BadRequestException("report.actions.notApplicable")
            }
        }
        return actions
    }

    private fun close(
        primary: ContentReport,
        status: ReportStatus,
        actions: List<ReportAction>,
        dismissReason: ReportDismissReason?,
        includeSameTargetOpen: Boolean,
        actor: LoginMember,
    ) {
        val sameTarget = if (includeSameTargetOpen) {
            contentReportRepository.findOpenSameTargetForUpdate(primary.targetType, primary.targetId, primary.id)
        } else {
            emptyList()
        }
        val now = LocalDateTime.now()
        (listOf(primary) + sameTarget).forEach { report ->
            report.status = status
            report.actions = actions
            report.dismissReason = dismissReason
            report.resolvedAt = now
            report.resolvedBy = actor.id

            adminActionLogService.record(
                actor = actor,
                action = AdminActionType.CLOSE_REPORT,
                targetMember = report.reportedMember,
                reportId = report.id,
                reason = report.adminMemo,
                details = mapOf(
                    "status" to status.name,
                    "actions" to actions.map { it.name },
                    "dismissReason" to dismissReason?.name,
                    "primaryReportId" to primary.id.toString(),
                ),
            )
            report.reporter?.id?.let { reporterId ->
                eventPublisher.publishEvent(ReportReviewedEvent(report.id, reporterId, status.name))
            }
            log.auditEventAfterCommit(
                "report.moderated", actor.toAuditActor(),
                target = reportTarget(report),
                details = mapOf(
                    "statusBefore" to ReportStatus.OPEN,
                    "statusAfter" to status,
                    "actions" to actions,
                    "dismissReason" to dismissReason,
                    "primaryReportId" to primary.id,
                ),
            )
        }
    }

    /** A target that is already gone makes this a no-op; the report is still closed. */
    private fun deleteContent(report: ContentReport, expectedScheduleVersion: Long?, actor: LoginMember) {
        val auditActor = actor.toAuditActor()
        val deleted = when (report.targetType) {
            ReportTargetType.SCHEDULE -> findScheduleForUpdate(report.targetId)?.let {
                if ((expectedScheduleVersion != null && expectedScheduleVersion != it.version) ||
                    (report.scheduleVersion != null && report.scheduleVersion != it.version && expectedScheduleVersion == null)
                ) {
                    throw ReportTargetVersionChangedException()
                }
                scheduleService.deleteScheduleInternal(it, actor = auditActor)
                true
            } ?: false
            ReportTargetType.TODO -> findTodo(report.targetId)?.let {
                todoService.deleteTodoInternal(it, actor = auditActor)
                true
            } ?: false
            ReportTargetType.MEMBER -> throw BadRequestException("report.actions.notApplicable")
        }
        if (deleted) {
            log.auditEventAfterCommit(
                "report.target_deleted", auditActor,
                target = reportTarget(report),
                details = mapOf("reason" to report.reason, "status" to report.status),
            )
        }
    }

    private fun removeProfilePhoto(report: ContentReport, member: Member, actor: LoginMember) {
        val previousVersion = member.profilePhotoVersion
        profilePhotoService.removeProfilePhotoByAdmin(member, actor)
        adminActionLogService.record(
            actor = actor,
            action = AdminActionType.REMOVE_PROFILE_PHOTO,
            targetMember = member,
            reportId = report.id,
            details = mapOf("previousProfilePhotoVersion" to previousVersion),
        )
    }

    private fun resetName(report: ContentReport, member: Member, actor: LoginMember) {
        val previousName = member.name
        val newName = "$RESET_NAME_PREFIX${member.id}"
        member.name = newName
        adminActionLogService.record(
            actor = actor,
            action = AdminActionType.RESET_NAME,
            targetMember = member,
            reportId = report.id,
            details = mapOf("previousName" to previousName, "newName" to newName),
        )
        eventPublisher.publishEvent(ProfileNameResetEvent(member.id!!))
        log.auditChangeAfterCommit(
            event = "member.name.reset_by_admin", actor = actor.toAuditActor(),
            target = mapOf("memberId" to member.id, "reportId" to report.id),
            before = mapOf("name" to previousName), after = mapOf("name" to newName),
        )
    }

    private fun toDetail(report: ContentReport): AdminReportDetailDto {
        val resolvedByName = report.resolvedBy?.let { memberRepository.findById(it).orElse(null)?.name }
        val currentSchedule = report.scheduleVersion?.let { findSchedule(report.targetId) }
        val targetVersionChanged = currentSchedule != null && currentSchedule.version != report.scheduleVersion
        val snapshotPhotoAvailable = report.snapshotPhotoPurgedAt == null &&
            reportEvidenceService.resolveSnapshotPhoto(report) != null
        return AdminReportDetailDto.of(
            report,
            targetExists = targetExists(report),
            resolvedByName = resolvedByName,
            snapshotPhotoAvailable = snapshotPhotoAvailable,
            sameTargetReports = contentReportRepository
                .findAllByTargetTypeAndTargetIdAndIdNotOrderByCreatedDateDescIdDesc(report.targetType, report.targetId, report.id)
                .map(SameTargetReportDto::of),
            history = adminActionLogService.findByReport(report.id),
            targetVersionChanged = targetVersionChanged,
            currentScheduleVersion = currentSchedule?.version.takeIf { targetVersionChanged },
            currentScheduleSnapshot = currentSchedule?.takeIf { targetVersionChanged }?.let(::currentScheduleSnapshot),
        )
    }

    private fun currentScheduleSnapshot(schedule: Schedule): ScheduleReportSnapshotDto {
        val snapshot = scheduleRevisionService.snapshot(scheduleRevisionService.findRevision(schedule, schedule.version))
        val memberNames = memberRepository.findAllById(snapshot.tagIds).associate { it.id!! to it.name }
        return ScheduleReportSnapshotDto.of(snapshot, memberNames)
    }

    private fun targetExists(report: ContentReport): Boolean {
        return when (report.targetType) {
            ReportTargetType.MEMBER -> report.targetId.toLongOrNull()?.let(memberRepository::existsById) == true
            ReportTargetType.SCHEDULE -> findSchedule(report.targetId) != null
            ReportTargetType.TODO -> findTodo(report.targetId) != null
        }
    }

    private fun reportTarget(report: ContentReport): Map<String, Any?> =
        mapOf("reportId" to report.id, "targetType" to report.targetType, "targetId" to report.targetId)

    private fun findScheduleForUpdate(targetId: String): Schedule? {
        return toUuid(targetId)?.let { scheduleRepository.findByIdForUpdate(it).orElse(null) }
    }

    private fun findSchedule(targetId: String): Schedule? {
        return toUuid(targetId)?.let { scheduleRepository.findById(it).orElse(null) }
    }

    private fun findTodo(targetId: String): Todo? {
        return toUuid(targetId)?.let { todoRepository.findById(it).orElse(null) }
    }

    private fun toUuid(targetId: String): UUID? = runCatching { UUID.fromString(targetId) }.getOrNull()

    companion object {
        const val MAX_PAGE_SIZE = 100
        const val DEFAULT_SUSPEND_REASON = "신고 조치"
        const val RESET_NAME_PREFIX = "회원"
    }

}
