package com.tistory.shanepark.dutypark.report.service

import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.attachment.domain.entity.Attachment
import com.tistory.shanepark.dutypark.attachment.domain.enums.AttachmentContextType
import com.tistory.shanepark.dutypark.attachment.repository.AttachmentRepository
import com.tistory.shanepark.dutypark.attachment.service.StoragePathResolver
import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException
import com.tistory.shanepark.dutypark.member.accountdeletion.worker.AccountDeletionDatabaseCleaner
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.domain.enums.MemberStatus
import com.tistory.shanepark.dutypark.report.domain.dto.ChangeReportDecisionRequest
import com.tistory.shanepark.dutypark.report.domain.dto.DismissReportRequest
import com.tistory.shanepark.dutypark.report.domain.dto.ResolveReportRequest
import com.tistory.shanepark.dutypark.report.domain.enums.ReportAction
import com.tistory.shanepark.dutypark.report.domain.enums.ReportDismissReason
import com.tistory.shanepark.dutypark.admin.domain.enums.AdminActionType
import com.tistory.shanepark.dutypark.admin.service.AdminActionLogService
import com.tistory.shanepark.dutypark.common.exceptions.ForbiddenException
import com.tistory.shanepark.dutypark.member.exception.MemberSuspensionException
import com.tistory.shanepark.dutypark.member.repository.RefreshTokenRepository
import com.tistory.shanepark.dutypark.notification.event.ProfileNameResetEvent
import com.tistory.shanepark.dutypark.notification.event.ReportReviewedEvent
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import com.tistory.shanepark.dutypark.report.domain.entity.ContentReport
import com.tistory.shanepark.dutypark.report.domain.enums.ReportReason
import com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus
import com.tistory.shanepark.dutypark.report.domain.enums.ReportTargetType
import com.tistory.shanepark.dutypark.report.repository.ContentReportRepository
import com.tistory.shanepark.dutypark.schedule.domain.entity.Schedule
import com.tistory.shanepark.dutypark.schedule.repository.ScheduleRepository
import com.tistory.shanepark.dutypark.schedule.service.ScheduleRevisionService
import com.tistory.shanepark.dutypark.todo.domain.entity.Todo
import com.tistory.shanepark.dutypark.todo.repository.TodoRepository
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.test.context.event.ApplicationEvents
import org.springframework.test.context.event.RecordApplicationEvents
import java.nio.file.Files
import java.time.Instant
import java.time.LocalDateTime
import java.util.*

@RecordApplicationEvents
class AdminReportServiceIntegrationTest : DutyparkIntegrationTest() {

    @Autowired
    lateinit var events: ApplicationEvents

    @Autowired
    lateinit var adminActionLogService: AdminActionLogService

    @Autowired
    lateinit var refreshTokenRepository: RefreshTokenRepository

    @Autowired
    lateinit var retentionScheduler: ReportEvidenceRetentionScheduler

    @Autowired
    lateinit var adminReportService: AdminReportService

    @Autowired
    lateinit var contentReportRepository: ContentReportRepository

    @Autowired
    lateinit var scheduleRepository: ScheduleRepository

    @Autowired
    lateinit var todoRepository: TodoRepository

    @Autowired
    lateinit var attachmentRepository: AttachmentRepository

    @Autowired
    lateinit var pathResolver: StoragePathResolver

    @Autowired
    lateinit var revisionService: ScheduleRevisionService

    @Autowired
    lateinit var accountCleaner: AccountDeletionDatabaseCleaner

    @Test
    fun `find reports lists open reports oldest first and then closed reports newest first`() {
        val olderOpen = saveReport(reason = ReportReason.SPAM)
        val olderClosed = saveReport(status = ReportStatus.RESOLVED)
        val newerOpen = saveReport(reason = ReportReason.HARASSMENT)
        val newerClosed = saveReport(status = ReportStatus.DISMISSED)
        flushAndClear()

        val page = adminReportService.findReports(status = null, reportedMemberId = null, page = 0, size = 10)

        assertThat(page.content.map { it.id }).containsExactly(olderOpen.id, newerOpen.id, newerClosed.id, olderClosed.id)
        assertThat(page.content.first().reason).isEqualTo(ReportReason.SPAM)
    }

    @Test
    fun `find reports filters by status`() {
        val open = saveReport()
        val resolved = saveReport(status = ReportStatus.RESOLVED)
        val dismissed = saveReport(status = ReportStatus.DISMISSED)
        flushAndClear()

        assertThat(findIds(ReportStatus.OPEN)).containsExactly(open.id)
        assertThat(findIds(ReportStatus.RESOLVED)).containsExactly(resolved.id)
        assertThat(findIds(ReportStatus.DISMISSED)).containsExactly(dismissed.id)
        assertThat(findIds(null)).containsExactlyInAnyOrder(open.id, resolved.id, dismissed.id)
    }

    @Test
    fun `find reports paginates`() {
        repeat(3) { saveReport() }
        flushAndClear()

        val firstPage = adminReportService.findReports(status = null, reportedMemberId = null, page = 0, size = 2)
        val secondPage = adminReportService.findReports(status = null, reportedMemberId = null, page = 1, size = 2)

        assertThat(firstPage.content).hasSize(2)
        assertThat(firstPage.totalElements).isEqualTo(3)
        assertThat(secondPage.content).hasSize(1)
        assertThat(secondPage.content.map { it.id }).doesNotContainAnyElementsOf(firstPage.content.map { it.id })
    }

    @Test
    fun `summary carries both parties and a snapshot preview`() {
        saveReport(contentSnapshot = "제목: ${"가".repeat(150)}\n내용: 본문")
        flushAndClear()

        val summary = adminReportService.findReports(status = null, reportedMemberId = null, page = 0, size = 10).content.single()

        assertThat(summary.reporter?.id).isEqualTo(TestData.member.id)
        assertThat(summary.reporter?.status).isEqualTo(MemberStatus.ACTIVE)
        assertThat(summary.reportedMember?.name).isEqualTo(TestData.member2.name)
        assertThat(summary.snapshotPreview).isEqualTo("제목: ${"가".repeat(96)}")
        assertThat(summary.snapshotPreview).hasSize(100)
    }

    @Test
    fun `find report detail exposes snapshot and target existence`() {
        val schedule = saveSchedule(TestData.member2)
        val report = saveReport(
            targetType = ReportTargetType.SCHEDULE,
            targetId = schedule.id.toString(),
            detail = "부적절한 표현",
            contentSnapshot = "제목: 회식\n내용: 설명\n첨부: 없음",
        )
        flushAndClear()

        val detail = adminReportService.findReport(report.id)

        assertThat(detail.detail).isEqualTo("부적절한 표현")
        assertThat(detail.contentSnapshot).isEqualTo("제목: 회식\n내용: 설명\n첨부: 없음")
        assertThat(detail.targetExists).isTrue()
        assertThat(detail.resolvedAt).isNull()
        assertThat(detail.resolvedByName).isNull()
    }

    @Test
    fun `find report detail reports a missing target as gone`() {
        val report = saveReport(
            targetType = ReportTargetType.SCHEDULE,
            targetId = UUID.randomUUID().toString(),
        )
        flushAndClear()

        assertThat(adminReportService.findReport(report.id).targetExists).isFalse()
    }

    @Test
    fun `find report detail keeps snapshot names after the members are deleted`() {
        val reporter = memberRepository.save(Member("reporter", "reporter@duty.park", "pass"))
        val reported = memberRepository.save(Member("reported", "reported@duty.park", "pass"))
        flushAndClear()
        val report = saveReport(reporter = reporter, reported = reported)
        flushAndClear()

        em.createNativeQuery("delete from member where id in (:ids)")
            .setParameter("ids", listOf(reporter.id!!, reported.id!!))
            .executeUpdate()
        flushAndClear()

        val detail = adminReportService.findReport(report.id)

        assertThat(detail.reporter).isNull()
        assertThat(detail.reportedMember).isNull()
        assertThat(detail.reporterName).isEqualTo("reporter")
        assertThat(detail.reportedMemberName).isEqualTo("reported")
    }

    @Test
    fun `find report detail of an unknown report throws`() {
        assertThrows<NoSuchElementException> {
            adminReportService.findReport(UUID.randomUUID())
        }
    }

    @Test
    fun `a canceled report leaves the open queue`() {
        val open = saveReport()
        val canceled = saveReport(status = ReportStatus.CANCELED)
        flushAndClear()

        assertThat(findIds(ReportStatus.OPEN)).containsExactly(open.id)
        assertThat(findIds(ReportStatus.CANCELED)).containsExactly(canceled.id)
        assertThat(findIds(null)).containsExactlyInAnyOrder(open.id, canceled.id)
    }

    @Test
    fun `find reports filters by reported member`() {
        val againstMember2 = saveReport()
        saveReport(reporter = TestData.member2, reported = TestData.member)
        flushAndClear()

        val page = adminReportService.findReports(
            status = null, reportedMemberId = TestData.member2.id, page = 0, size = 10,
        )

        assertThat(page.content.map { it.id }).containsExactly(againstMember2.id)
    }

    @Test
    fun `resolve with record only closes the report and records the decision`() {
        val report = saveReport()
        flushAndClear()

        val detail = adminReportService.resolve(report.id, recordOnly(memo = "경고 처리"), admin())
        flushAndClear()

        assertThat(detail.status).isEqualTo(ReportStatus.RESOLVED)
        assertThat(detail.actions).containsExactly(ReportAction.RECORD_ONLY)
        assertThat(detail.dismissReason).isNull()
        assertThat(detail.adminMemo).isEqualTo("경고 처리")
        assertThat(detail.resolvedById).isEqualTo(TestData.admin.id)
        assertThat(detail.resolvedByName).isEqualTo(TestData.admin.name)
        assertThat(detail.resolvedAt).isNotNull()
        assertThat(detail.history.map { it.action }).containsExactly(AdminActionType.CLOSE_REPORT)
        val close = detail.history.single()
        assertThat(close.reason).isEqualTo("경고 처리")
        assertThat(close.targetMember?.id).isEqualTo(TestData.member2.id)
        assertThat(close.details).containsEntry("status", "RESOLVED")
            .containsEntry("actions", listOf("RECORD_ONLY"))
            .containsEntry("primaryReportId", report.id.toString())
        assertThat(events.stream(ReportReviewedEvent::class.java).toList())
            .containsExactly(ReportReviewedEvent(report.id, TestData.member.id!!, "RESOLVED"))
    }

    @Test
    fun `resolve with a blank memo keeps the memo already recorded`() {
        val report = saveReport()
        adminReportService.updateMemo(report.id, "기존 메모", admin())
        flushAndClear()

        val detail = adminReportService.resolve(report.id, recordOnly(memo = " "), admin())

        assertThat(detail.adminMemo).isEqualTo("기존 메모")
    }

    @Test
    fun `resolve validates the actions`() {
        val memberReport = saveReport()
        val todoReport = saveReport(targetType = ReportTargetType.TODO, targetId = UUID.randomUUID().toString())
        flushAndClear()

        fun resolveError(report: ContentReport, vararg actions: ReportAction) = assertThrows<BadRequestException> {
            adminReportService.resolve(report.id, ResolveReportRequest(actions = actions.toList()), admin())
        }.message

        assertThat(resolveError(memberReport)).isEqualTo("report.actions.required")
        assertThat(resolveError(memberReport, ReportAction.RECORD_ONLY, ReportAction.SUSPEND_MEMBER))
            .isEqualTo("report.actions.recordOnlyExclusive")
        assertThat(resolveError(memberReport, ReportAction.DELETE_CONTENT)).isEqualTo("report.actions.notApplicable")
        assertThat(resolveError(todoReport, ReportAction.RESET_NAME)).isEqualTo("report.actions.notApplicable")
        assertThat(contentReportRepository.findById(memberReport.id).orElseThrow().status).isEqualTo(ReportStatus.OPEN)
    }

    @Test
    fun `member actions need a reported member`() {
        val reported = memberRepository.save(Member("reported", "reported@duty.park", "pass"))
        val report = saveReport(reported = reported)
        flushAndClear()
        em.createNativeQuery("delete from member where id = :id").setParameter("id", reported.id!!).executeUpdate()
        flushAndClear()

        val exception = assertThrows<BadRequestException> {
            adminReportService.resolve(report.id, ResolveReportRequest(listOf(ReportAction.SUSPEND_MEMBER)), admin())
        }

        assertThat(exception.message).isEqualTo("report.actions.notApplicable")
    }

    @Test
    fun `a closed or canceled report cannot be resolved or dismissed again`() {
        val resolved = saveReport(status = ReportStatus.RESOLVED)
        val dismissed = saveReport(status = ReportStatus.DISMISSED)
        val canceled = saveReport(status = ReportStatus.CANCELED)
        flushAndClear()

        assertThat(assertThrows<ReportConflictException> {
            adminReportService.resolve(resolved.id, recordOnly(), admin())
        }.message).isEqualTo("report.alreadyClosed")
        assertThat(assertThrows<ReportConflictException> {
            adminReportService.dismiss(dismissed.id, dismiss(), admin())
        }.message).isEqualTo("report.alreadyClosed")
        assertThat(assertThrows<ReportConflictException> {
            adminReportService.resolve(canceled.id, recordOnly(), admin())
        }.message).isEqualTo("report.canceled")
        assertThat(assertThrows<ReportConflictException> {
            adminReportService.dismiss(canceled.id, dismiss(), admin())
        }.message).isEqualTo("report.canceled")
    }

    @Test
    fun `resolving an unknown report throws not found`() {
        assertThrows<NoSuchElementException> {
            adminReportService.resolve(UUID.randomUUID(), recordOnly(), admin())
        }
    }

    @Test
    fun `delete content removes the schedule with its attachments and context directory`() {
        val schedule = saveSchedule(TestData.member2)
        val contextId = schedule.id.toString()
        saveAttachment(AttachmentContextType.SCHEDULE, contextId)
        val contextDir = pathResolver.resolveContextDirectory(AttachmentContextType.SCHEDULE, contextId)
        Files.createDirectories(contextDir)
        Files.createFile(contextDir.resolve("stored-photo.png"))
        val report = saveReport(targetType = ReportTargetType.SCHEDULE, targetId = contextId)
        flushAndClear()

        val detail = adminReportService.resolve(report.id, deleteContent(), admin())
        flushAndClear()

        assertThat(detail.targetExists).isFalse()
        assertThat(detail.status).isEqualTo(ReportStatus.RESOLVED)
        assertThat(detail.actions).containsExactly(ReportAction.DELETE_CONTENT)
        assertThat(scheduleRepository.findById(schedule.id)).isEmpty
        assertThat(attachmentRepository.findAllByContextTypeAndContextId(AttachmentContextType.SCHEDULE, contextId))
            .isEmpty()
        assertThat(Files.exists(contextDir)).isFalse()
        assertThat(contentReportRepository.findById(report.id)).isPresent
    }

    @Test
    fun `delete content removes the todo with its attachments`() {
        val todo = saveTodo(TestData.member2)
        val contextId = todo.id.toString()
        saveAttachment(AttachmentContextType.TODO, contextId)
        val report = saveReport(targetType = ReportTargetType.TODO, targetId = contextId)
        flushAndClear()

        val detail = adminReportService.resolve(report.id, deleteContent(), admin())
        flushAndClear()

        assertThat(detail.targetExists).isFalse()
        assertThat(todoRepository.findById(todo.id)).isEmpty
        assertThat(attachmentRepository.findAllByContextTypeAndContextId(AttachmentContextType.TODO, contextId))
            .isEmpty()
    }

    @Test
    fun `delete content still closes the report when the content is already gone`() {
        val gone = saveReport(targetType = ReportTargetType.TODO, targetId = UUID.randomUUID().toString())
        val malformed = saveReport(targetType = ReportTargetType.SCHEDULE, targetId = "not-a-uuid")
        flushAndClear()

        assertThat(adminReportService.resolve(gone.id, deleteContent(), admin()).status).isEqualTo(ReportStatus.RESOLVED)
        assertThat(adminReportService.resolve(malformed.id, deleteContent(), admin()).status)
            .isEqualTo(ReportStatus.RESOLVED)
    }

    @Test
    fun `member actions remove the photo, reset the name and suspend in one close`() {
        val reported = reload(TestData.member2)
        reported.profilePhotoPath = "PROFILE/${reported.id}/photo.png"
        reported.profilePhotoVersion = 3
        sessionTokenService.createRefreshToken(reported.id!!, "127.0.0.1", "integration-test")
        val report = saveReport()
        flushAndClear()

        val detail = adminReportService.resolve(
            report.id,
            ResolveReportRequest(
                actions = listOf(ReportAction.SUSPEND_MEMBER, ReportAction.RESET_NAME, ReportAction.REMOVE_PROFILE_PHOTO),
                memo = "반복적인 사칭",
            ),
            admin(),
        )
        flushAndClear()

        val member = reload(TestData.member2)
        assertThat(member.profilePhotoPath).isNull()
        assertThat(member.profilePhotoVersion).isEqualTo(4)
        assertThat(member.name).isEqualTo("회원${member.id}")
        assertThat(member.status).isEqualTo(MemberStatus.SUSPENDED)
        assertThat(refreshTokenRepository.findAllByMember(member)).isEmpty()
        assertThat(detail.actions).containsExactly(
            ReportAction.REMOVE_PROFILE_PHOTO, ReportAction.RESET_NAME, ReportAction.SUSPEND_MEMBER,
        )
        assertThat(detail.reportedMemberName).isEqualTo(TestData.member2.name)

        val history = adminActionLogService.findByReport(report.id)
        assertThat(history.map { it.action }).containsExactly(
            AdminActionType.REMOVE_PROFILE_PHOTO,
            AdminActionType.RESET_NAME,
            AdminActionType.SUSPEND_MEMBER,
            AdminActionType.CLOSE_REPORT,
        )
        assertThat(history[0].details).containsEntry("previousProfilePhotoVersion", 3)
        assertThat(history[1].details).containsEntry("previousName", TestData.member2.name)
            .containsEntry("newName", "회원${member.id}")
        assertThat(history[2].reason).isEqualTo("반복적인 사칭")
        assertThat(history[2].details).containsEntry("previousStatus", "ACTIVE")
        assertThat(events.stream(ProfileNameResetEvent::class.java).toList())
            .containsExactly(ProfileNameResetEvent(member.id!!))
    }

    @Test
    fun `suspend action without a memo uses the default reason`() {
        val report = saveReport()
        flushAndClear()

        adminReportService.resolve(report.id, ResolveReportRequest(listOf(ReportAction.SUSPEND_MEMBER)), admin())

        val suspension = adminActionLogService.findByReport(report.id).first { it.action == AdminActionType.SUSPEND_MEMBER }
        assertThat(suspension.reason).isEqualTo("신고 조치")
    }

    @Test
    fun `suspend guards run before any other action`() {
        val adminReport = saveReport(reported = TestData.admin)
        val selfReport = saveReport(reported = TestData.admin)
        val pending = reload(TestData.member2).apply { markDeletionPending(Instant.now()) }
        val pendingReport = saveReport(reported = pending)
        flushAndClear()
        val otherAdmin = LoginMember(id = TestData.member.id!!, name = "other admin", isAdmin = true)
        val actions = ResolveReportRequest(listOf(ReportAction.RESET_NAME, ReportAction.SUSPEND_MEMBER))

        assertThat(assertThrows<ForbiddenException> {
            adminReportService.resolve(adminReport.id, actions, otherAdmin)
        }.message).isEqualTo("admin.suspend.admin")
        assertThat(assertThrows<ForbiddenException> {
            adminReportService.resolve(selfReport.id, actions, admin())
        }.message).isEqualTo("admin.suspend.self")
        assertThat(assertThrows<MemberSuspensionException> {
            adminReportService.resolve(pendingReport.id, actions, admin())
        }.message).isEqualTo("member.suspend.deletionPending")
        flushAndClear()

        assertThat(reload(TestData.admin).name).isEqualTo(TestData.admin.name)
        assertThat(reload(TestData.member2).name).isEqualTo(TestData.member2.name)
        assertThat(contentReportRepository.findAllById(listOf(adminReport.id, selfReport.id, pendingReport.id))
            .map { it.status }).containsOnly(ReportStatus.OPEN)
    }

    @Test
    fun `resolve closes the other open reports of the same target together`() {
        val primary = saveReport()
        val other = saveReport(reporter = TestData.admin)
        other.adminMemo = "다른 신고 메모"
        val canceled = saveReport(status = ReportStatus.CANCELED)
        val otherTarget = saveReport(reporter = TestData.member2, reported = TestData.member)
        flushAndClear()

        val detail = adminReportService.resolve(primary.id, recordOnly(memo = "대표 메모"), admin())
        flushAndClear()

        val closedOther = contentReportRepository.findById(other.id).orElseThrow()
        assertThat(closedOther.status).isEqualTo(ReportStatus.RESOLVED)
        assertThat(closedOther.actions).containsExactly(ReportAction.RECORD_ONLY)
        assertThat(closedOther.adminMemo).isEqualTo("다른 신고 메모")
        assertThat(closedOther.resolvedBy).isEqualTo(TestData.admin.id)
        assertThat(contentReportRepository.findById(canceled.id).orElseThrow().status).isEqualTo(ReportStatus.CANCELED)
        assertThat(contentReportRepository.findById(otherTarget.id).orElseThrow().status).isEqualTo(ReportStatus.OPEN)
        assertThat(detail.sameTargetOpenCount).isZero()

        val otherClose = adminActionLogService.findByReport(other.id).single()
        assertThat(otherClose.action).isEqualTo(AdminActionType.CLOSE_REPORT)
        assertThat(otherClose.details).containsEntry("primaryReportId", primary.id.toString())
        assertThat(events.stream(ReportReviewedEvent::class.java).toList()).containsExactlyInAnyOrder(
            ReportReviewedEvent(primary.id, TestData.member.id!!, "RESOLVED"),
            ReportReviewedEvent(other.id, TestData.admin.id!!, "RESOLVED"),
        )
    }

    @Test
    fun `resolve can leave the other open reports of the same target open`() {
        val primary = saveReport()
        val other = saveReport(reporter = TestData.admin)
        flushAndClear()

        val detail = adminReportService.resolve(
            primary.id, recordOnly().copy(includeSameTargetOpen = false), admin(),
        )

        assertThat(contentReportRepository.findById(other.id).orElseThrow().status).isEqualTo(ReportStatus.OPEN)
        assertThat(detail.sameTargetOpenCount).isEqualTo(1)
        assertThat(detail.sameTargetReports.map { it.id }).containsExactly(other.id)
    }

    @Test
    fun `a deleted reporter gets no notification`() {
        val reporter = memberRepository.save(Member("reporter", "reporter@duty.park", "pass"))
        val report = saveReport(reporter = reporter)
        flushAndClear()
        em.createNativeQuery("delete from member where id = :id").setParameter("id", reporter.id!!).executeUpdate()
        flushAndClear()

        adminReportService.dismiss(report.id, dismiss(), admin())

        assertThat(events.stream(ReportReviewedEvent::class.java).toList()).isEmpty()
    }

    @Test
    fun `dismiss closes without actions and records the reason`() {
        val report = saveReport()
        flushAndClear()

        val detail = adminReportService.dismiss(
            report.id,
            DismissReportRequest(reason = ReportDismissReason.INSUFFICIENT_INFO, memo = "근거 부족"),
            admin(),
        )

        assertThat(detail.status).isEqualTo(ReportStatus.DISMISSED)
        assertThat(detail.actions).isEmpty()
        assertThat(detail.dismissReason).isEqualTo(ReportDismissReason.INSUFFICIENT_INFO)
        assertThat(detail.adminMemo).isEqualTo("근거 부족")
        assertThat(detail.history.single().details).containsEntry("dismissReason", "INSUFFICIENT_INFO")
        assertThat(events.stream(ReportReviewedEvent::class.java).toList())
            .containsExactly(ReportReviewedEvent(report.id, TestData.member.id!!, "DISMISSED"))
    }

    @Test
    fun `change decision switches between resolved and dismissed without running actions`() {
        val report = saveReport()
        flushAndClear()
        adminReportService.dismiss(report.id, dismiss(), admin())
        flushAndClear()
        events.clear()

        val resolved = adminReportService.changeDecision(
            report.id,
            ChangeReportDecisionRequest(status = ReportStatus.RESOLVED, reason = "재검토 결과 위반"),
            admin(),
        )
        flushAndClear()

        assertThat(resolved.status).isEqualTo(ReportStatus.RESOLVED)
        assertThat(resolved.actions).containsExactly(ReportAction.RECORD_ONLY)
        assertThat(resolved.dismissReason).isNull()
        assertThat(resolved.resolvedById).isEqualTo(TestData.admin.id)
        val change = resolved.history.last()
        assertThat(change.action).isEqualTo(AdminActionType.CHANGE_REPORT_DECISION)
        assertThat(change.reason).isEqualTo("재검토 결과 위반")
        assertThat(change.details).containsEntry("fromStatus", "DISMISSED").containsEntry("toStatus", "RESOLVED")
            .containsEntry("fromDismissReason", "NOT_VIOLATION").containsEntry("toDismissReason", null)
        assertThat(reload(TestData.member2).status).isEqualTo(MemberStatus.ACTIVE)
        assertThat(events.stream(ReportReviewedEvent::class.java).toList()).isEmpty()

        val dismissed = adminReportService.changeDecision(
            report.id,
            ChangeReportDecisionRequest(
                status = ReportStatus.DISMISSED, dismissReason = ReportDismissReason.DUPLICATE, reason = "중복",
            ),
            admin(),
        )

        assertThat(dismissed.actions).isEmpty()
        assertThat(dismissed.dismissReason).isEqualTo(ReportDismissReason.DUPLICATE)
    }

    @Test
    fun `change decision is refused for open, canceled or unchanged reports`() {
        val open = saveReport()
        val canceled = saveReport(status = ReportStatus.CANCELED)
        val resolved = saveReport(status = ReportStatus.RESOLVED)
        flushAndClear()

        fun conflict(report: ContentReport, request: ChangeReportDecisionRequest) =
            assertThrows<ReportConflictException> { adminReportService.changeDecision(report.id, request, admin()) }.message

        val toResolved = ChangeReportDecisionRequest(status = ReportStatus.RESOLVED, reason = "사유")
        assertThat(conflict(open, toResolved)).isEqualTo("report.notClosed")
        assertThat(conflict(canceled, toResolved)).isEqualTo("report.canceled")
        assertThat(conflict(resolved, toResolved)).isEqualTo("report.decision.unchanged")
        assertThat(assertThrows<BadRequestException> {
            adminReportService.changeDecision(
                resolved.id, ChangeReportDecisionRequest(status = ReportStatus.DISMISSED, reason = "사유"), admin(),
            )
        }.message).isEqualTo("report.decision.dismissReasonRequired")
        assertThat(assertThrows<BadRequestException> {
            adminReportService.changeDecision(
                resolved.id,
                ChangeReportDecisionRequest(
                    status = ReportStatus.DISMISSED, dismissReason = ReportDismissReason.OTHER, reason = "  ",
                ),
                admin(),
            )
        }.message).isEqualTo("report.decision.reasonRequired")
    }

    @Test
    fun `update memo works in every status and writes no history`() {
        val canceled = saveReport(status = ReportStatus.CANCELED)
        flushAndClear()

        assertThat(adminReportService.updateMemo(canceled.id, "철회 메모", admin()).adminMemo).isEqualTo("철회 메모")
        flushAndClear()
        val cleared = adminReportService.updateMemo(canceled.id, " ", admin())

        assertThat(cleared.adminMemo).isNull()
        assertThat(cleared.status).isEqualTo(ReportStatus.CANCELED)
        assertThat(cleared.history).isEmpty()
    }

    @Test
    fun `detail lists the other reports of the same target newest first`() {
        val first = saveReport()
        val second = saveReport(reporter = TestData.admin, status = ReportStatus.DISMISSED)
        val third = saveReport(reporter = TestData.admin)
        saveReport(reporter = TestData.member2, reported = TestData.member)
        flushAndClear()

        val detail = adminReportService.findReport(first.id)

        assertThat(detail.sameTargetReports.map { it.id }).containsExactly(third.id, second.id)
        assertThat(detail.sameTargetOpenCount).isEqualTo(1)
        assertThat(detail.sameTargetReports.first().reporterName).isEqualTo(TestData.admin.name)
    }

    @Test
    fun `snapshot photo is served until it is purged`() {
        val report = saveReport()
        val directory = pathResolver.resolveReportEvidenceDirectory(report.id)
        Files.createDirectories(directory)
        Files.write(directory.resolve("photo.png"), byteArrayOf(1, 2, 3))
        report.snapshotPhotoPath = "REPORT_EVIDENCE/${report.id}/photo.png"
        report.status = ReportStatus.RESOLVED
        report.resolvedAt = LocalDateTime.now().minusDays(181)
        val recent = saveReport(status = ReportStatus.RESOLVED)
        recent.snapshotPhotoPath = "REPORT_EVIDENCE/${recent.id}/photo.png"
        recent.resolvedAt = LocalDateTime.now().minusDays(179)
        flushAndClear()

        assertThat(adminReportService.findReport(report.id).snapshotPhotoAvailable).isTrue()
        assertThat(Files.readAllBytes(adminReportService.findSnapshotPhoto(report.id))).containsExactly(1, 2, 3)

        val purged = retentionScheduler.purgeExpiredSnapshotPhotos(LocalDateTime.now())
        flushAndClear()

        assertThat(purged).isEqualTo(1)
        assertThat(Files.exists(directory)).isFalse()
        val detail = adminReportService.findReport(report.id)
        assertThat(detail.snapshotPhotoAvailable).isFalse()
        assertThat(detail.snapshotPhotoPurgedAt).isNotNull()
        assertThat(detail.contentSnapshot).isNotBlank()
        assertThrows<NoSuchElementException> { adminReportService.findSnapshotPhoto(report.id) }
        assertThat(contentReportRepository.findById(recent.id).orElseThrow().snapshotPhotoPath).isNotNull()
    }

    @Test
    fun `retention keeps snapshots of open reports`() {
        val report = saveReport()
        report.snapshotPhotoPath = "REPORT_EVIDENCE/${report.id}/photo.png"
        report.resolvedAt = LocalDateTime.now().minusDays(365)
        flushAndClear()

        assertThat(retentionScheduler.purgeExpiredSnapshotPhotos(LocalDateTime.now())).isZero()
    }

    @Test
    fun `missing snapshot photo is not found`() {
        val report = saveReport()
        flushAndClear()

        assertThat(adminReportService.findReport(report.id).snapshotPhotoAvailable).isFalse()
        assertThrows<NoSuchElementException> { adminReportService.findSnapshotPhoto(report.id) }
    }

    @Test
    fun `detail of a changed schedule lists the tagged members with their current names`() {
        val tagged = memberRepository.save(Member("tagged", "tagged@duty.park", "pass"))
        val former = memberRepository.save(Member("former", "former@duty.park", "pass"))
        val schedule = saveSchedule(TestData.member2)
        val report = saveReport(targetType = ReportTargetType.SCHEDULE, targetId = schedule.id.toString(), scheduleVersion = 0)
        val before = revisionService.capture(schedule)
        schedule.addTag(tagged)
        schedule.addTag(former)
        revisionService.recordChange(schedule, before, LoginMember(id = TestData.member2.id!!, name = TestData.member2.name))
        flushAndClear()
        reload(tagged).name = "tagged-now"
        accountCleaner.clean(listOf(former.id!!), emptyList())
        flushAndClear()

        val detail = objectMapper.readTree(objectMapper.writeValueAsString(adminReportService.findReport(report.id)))

        val snapshot = detail["currentScheduleSnapshot"]
        assertThat(snapshot.propertyNames()).containsExactlyInAnyOrder(
            "content", "displayContent", "description", "startDateTime", "endDateTime", "visibility",
            "ownerMemberId", "tags", "attachments")
        assertThat(snapshot["tags"]).isEqualTo(objectMapper.readTree(
            """[{"id":${tagged.id},"name":"tagged-now"},{"id":${former.id},"name":""}]"""))
    }

    private fun admin() = LoginMember(id = TestData.admin.id!!, email = TestData.admin.email, name = TestData.admin.name,
        isAdmin = true)

    private fun recordOnly(memo: String? = null) = ResolveReportRequest(actions = listOf(ReportAction.RECORD_ONLY), memo = memo)

    private fun deleteContent() = ResolveReportRequest(actions = listOf(ReportAction.DELETE_CONTENT))

    private fun dismiss() = DismissReportRequest(reason = ReportDismissReason.NOT_VIOLATION)

    private fun findIds(status: ReportStatus?) =
        adminReportService.findReports(status = status, reportedMemberId = null, page = 0, size = 10).content.map { it.id }

    private fun saveReport(
        reporter: Member = TestData.member,
        reported: Member = TestData.member2,
        targetType: ReportTargetType = ReportTargetType.MEMBER,
        targetId: String = reported.id!!.toString(),
        reason: ReportReason = ReportReason.SPAM,
        detail: String? = null,
        contentSnapshot: String = "이름: ${reported.name}\n프로필 사진: 없음(version 0)",
        status: ReportStatus = ReportStatus.OPEN,
        scheduleVersion: Long? = null,
    ): ContentReport {
        val report = ContentReport(
            reporter = reload(reporter),
            reportedMember = reload(reported),
            targetType = targetType,
            targetId = targetId,
            reason = reason,
            detail = detail,
            contentSnapshot = contentSnapshot,
            reporterName = reporter.name,
            reportedMemberName = reported.name,
            scheduleVersion = scheduleVersion,
        )
        report.status = status
        return contentReportRepository.save(report)
    }

    private fun saveSchedule(member: Member): Schedule {
        return scheduleRepository.save(
            Schedule(
                member = reload(member),
                content = "회식",
                description = "설명",
                startDateTime = LocalDateTime.of(2026, 8, 18, 10, 0),
                endDateTime = LocalDateTime.of(2026, 8, 18, 11, 0),
            )
        )
    }

    private fun saveTodo(member: Member): Todo {
        return todoRepository.save(
            Todo(
                member = reload(member),
                title = "할 일",
                content = "내용",
                position = 0,
            )
        )
    }

    private fun saveAttachment(contextType: AttachmentContextType, contextId: String) {
        attachmentRepository.save(
            Attachment(
                contextType = contextType,
                contextId = contextId,
                originalFilename = "photo.png",
                storedFilename = "stored-photo.png",
                contentType = "image/png",
                size = 100,
                storagePath = "/tmp/photo.png",
                orderIndex = 0,
                createdBy = TestData.member2.id!!,
            )
        )
    }

    private fun reload(member: Member): Member = memberRepository.findById(member.id!!).orElseThrow()

    private fun flushAndClear() {
        em.flush()
        em.clear()
    }

}
