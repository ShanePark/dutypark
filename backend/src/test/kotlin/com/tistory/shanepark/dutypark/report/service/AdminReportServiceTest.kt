package com.tistory.shanepark.dutypark.report.service

import ch.qos.logback.classic.Logger
import ch.qos.logback.classic.spi.ILoggingEvent
import ch.qos.logback.core.read.ListAppender
import com.tistory.shanepark.dutypark.common.logging.toAuditActor
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.repository.MemberRepository
import com.tistory.shanepark.dutypark.report.domain.dto.DismissReportRequest
import com.tistory.shanepark.dutypark.report.domain.dto.ResolveReportRequest
import com.tistory.shanepark.dutypark.report.domain.enums.ReportAction
import com.tistory.shanepark.dutypark.report.domain.enums.ReportDismissReason
import com.tistory.shanepark.dutypark.report.domain.entity.ContentReport
import com.tistory.shanepark.dutypark.report.domain.enums.ReportReason
import com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus
import com.tistory.shanepark.dutypark.report.domain.enums.ReportTargetType
import com.tistory.shanepark.dutypark.report.repository.ContentReportRepository
import com.tistory.shanepark.dutypark.schedule.domain.entity.Schedule
import com.tistory.shanepark.dutypark.schedule.repository.ScheduleRepository
import com.tistory.shanepark.dutypark.schedule.service.ScheduleService
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import com.tistory.shanepark.dutypark.todo.domain.entity.Todo
import com.tistory.shanepark.dutypark.todo.repository.TodoRepository
import com.tistory.shanepark.dutypark.todo.service.TodoService
import java.time.LocalDateTime
import java.util.Optional
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import org.mockito.kotlin.mock
import org.mockito.kotlin.verify
import org.mockito.kotlin.verifyNoInteractions
import org.mockito.kotlin.whenever
import org.slf4j.LoggerFactory

class AdminReportServiceTest {
    private val contentReportRepository: ContentReportRepository = mock()
    private val memberRepository: MemberRepository = mock()
    private val scheduleRepository: ScheduleRepository = mock()
    private val todoRepository: TodoRepository = mock()
    private val scheduleService: ScheduleService = mock()
    private val todoService: TodoService = mock()
    private val service = AdminReportService(
        contentReportRepository = contentReportRepository,
        memberRepository = memberRepository,
        scheduleRepository = scheduleRepository,
        todoRepository = todoRepository,
        scheduleService = scheduleService,
        todoService = todoService,
        scheduleRevisionService = mock(),
        profilePhotoService = mock(),
        adminService = mock(),
        adminActionLogService = mock(),
        reportEvidenceService = mock(),
        eventPublisher = mock(),
    )
    private val admin = LoginMember(id = 99L, name = "Admin")

    @Test
    fun `target deletion audit correlates report and moderator and omits already absent targets`() {
        val actor = LoginMember(id = 5L, name = "Admin", isImpersonating = true, originalMemberId = 9L)
        val todo = Todo(member = Member(name = "Owner"), title = "private title", content = "private content", position = 0)
        val first = report(ReportTargetType.TODO, todo.id.toString())
        val second = report(ReportTargetType.TODO, todo.id.toString())
        whenever(contentReportRepository.findByIdForUpdate(first.id)).thenReturn(Optional.of(first))
        whenever(contentReportRepository.findByIdForUpdate(second.id)).thenReturn(Optional.of(second))
        whenever(todoRepository.findById(todo.id)).thenReturn(Optional.of(todo), Optional.empty())
        val logger = LoggerFactory.getLogger(AdminReportService::class.java) as Logger
        val appender = ListAppender<ILoggingEvent>().apply { start() }
        logger.addAppender(appender)
        try {
            service.resolve(first.id, deleteContent(), actor)
            service.resolve(second.id, deleteContent(), actor)
            val deletions = appender.list.map { it.formattedMessage }.filter { it.contains("report.target_deleted") }
            assertThat(deletions).hasSize(1)
            assertThat(deletions.single()).contains(first.id.toString(), todo.id.toString(), "\"id\":5",
                "\"originalMemberId\":9", "SPAM")
                .doesNotContain("private title", "private content", "Reported content")
            verify(todoService).deleteTodoInternal(todo, actor = actor.toAuditActor())
        } finally {
            logger.detachAppender(appender)
        }
    }

    @Test
    fun `moderation audit records the decision without private memo or content`() {
        val report = report(ReportTargetType.MEMBER, "1")
        whenever(contentReportRepository.findByIdForUpdate(report.id)).thenReturn(Optional.of(report))
        val logger = LoggerFactory.getLogger(AdminReportService::class.java) as Logger
        val appender = ListAppender<ILoggingEvent>().apply { start() }
        logger.addAppender(appender)
        try {
            service.dismiss(
                report.id,
                DismissReportRequest(reason = ReportDismissReason.NOT_VIOLATION, memo = "private moderation memo"),
                admin,
            )
            val messages = appender.list.map { it.formattedMessage }
            assertThat(messages).hasSize(1)
            assertThat(messages.single()).contains("report.moderated", report.id.toString(), "\"id\":99", "OPEN",
                "DISMISSED", "NOT_VIOLATION")
                .doesNotContain("private moderation memo", "Reported content")
        } finally {
            logger.detachAppender(appender)
        }
    }

    @Test
    fun `delete content passes admin identity to schedule and todo attachment cleanup`() {
        val actor = LoginMember(id = 5L, name = "Admin", isImpersonating = true, originalMemberId = 9L)
        val owner = Member(name = "Owner")
        val schedule = Schedule(
            member = owner,
            content = "schedule",
            startDateTime = LocalDateTime.of(2026, 9, 27, 9, 0),
            endDateTime = LocalDateTime.of(2026, 9, 27, 10, 0),
            position = 0,
        )
        val scheduleReport = report(ReportTargetType.SCHEDULE, schedule.id.toString())
        whenever(contentReportRepository.findByIdForUpdate(scheduleReport.id)).thenReturn(Optional.of(scheduleReport))
        whenever(scheduleRepository.findByIdForUpdate(schedule.id)).thenReturn(Optional.of(schedule))

        service.resolve(scheduleReport.id, deleteContent(), actor)

        verify(scheduleService).deleteScheduleInternal(schedule, actor = actor.toAuditActor())

        val todo = Todo(
            member = owner,
            title = "todo",
            content = "content",
            position = 0,
        )
        val todoReport = report(ReportTargetType.TODO, todo.id.toString())
        whenever(contentReportRepository.findByIdForUpdate(todoReport.id)).thenReturn(Optional.of(todoReport))
        whenever(todoRepository.findById(todo.id)).thenReturn(Optional.of(todo))

        service.resolve(todoReport.id, deleteContent(), actor)

        verify(todoService).deleteTodoInternal(todo, actor = actor.toAuditActor())
    }

    @Test
    fun `moderation cannot delete a newer schedule using evidence from an older version`() {
        val schedule = Schedule(
            member = Member(name = "Owner"), content = "Changed schedule",
            startDateTime = LocalDateTime.of(2026, 11, 23, 9, 0),
            endDateTime = LocalDateTime.of(2026, 11, 23, 10, 0),
        )
        val report = scheduleReport(schedule)
        whenever(contentReportRepository.findByIdForUpdate(report.id)).thenReturn(Optional.of(report))
        whenever(scheduleRepository.findByIdForUpdate(schedule.id)).thenReturn(Optional.of(schedule))

        val exception = assertThrows<ReportTargetVersionChangedException> {
            service.resolve(report.id, deleteContent(), admin)
        }

        assertThat(exception.message).isEqualTo("report.target.versionChanged")
        assertThat(report.status).isEqualTo(ReportStatus.OPEN)
        verifyNoInteractions(scheduleService)
    }

    @Test
    fun `moderation can delete an explicitly reviewed current version but not a version changed since`() {
        val schedule = Schedule(
            member = Member(name = "Owner"), content = "Current content",
            startDateTime = LocalDateTime.of(2026, 11, 23, 9, 0),
            endDateTime = LocalDateTime.of(2026, 11, 23, 10, 0),
        ).apply { version = 3L }
        val reviewed = scheduleReport(schedule)
        val stale = scheduleReport(schedule)
        whenever(contentReportRepository.findByIdForUpdate(reviewed.id)).thenReturn(Optional.of(reviewed))
        whenever(contentReportRepository.findByIdForUpdate(stale.id)).thenReturn(Optional.of(stale))
        whenever(scheduleRepository.findByIdForUpdate(schedule.id)).thenReturn(Optional.of(schedule))

        service.resolve(reviewed.id, deleteContent(expectedScheduleVersion = 3L), admin)

        verify(scheduleService).deleteScheduleInternal(schedule, actor = admin.toAuditActor())
        schedule.version = 4L
        assertThrows<ReportTargetVersionChangedException> {
            service.resolve(stale.id, deleteContent(expectedScheduleVersion = 3L), admin)
        }
    }

    private fun deleteContent(expectedScheduleVersion: Long? = null) = ResolveReportRequest(
        actions = listOf(ReportAction.DELETE_CONTENT),
        expectedScheduleVersion = expectedScheduleVersion,
    )

    private fun scheduleReport(schedule: Schedule) = ContentReport(
        reporter = null, reportedMember = null,
        targetType = ReportTargetType.SCHEDULE, targetId = schedule.id.toString(),
        reason = ReportReason.SPAM, contentSnapshot = "Reported version",
        reporterName = "Reporter", reportedMemberName = "", scheduleVersion = 1L,
    )

    private fun report(targetType: ReportTargetType, targetId: String) = ContentReport(
        reporter = null,
        reportedMember = null,
        targetType = targetType,
        targetId = targetId,
        reason = ReportReason.SPAM,
        contentSnapshot = "Reported content",
        reporterName = "Reporter",
        reportedMemberName = "Reported member",
    )
}
