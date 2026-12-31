package com.tistory.shanepark.dutypark.report.service

import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.attachment.domain.entity.Attachment
import com.tistory.shanepark.dutypark.attachment.domain.enums.AttachmentContextType
import com.tistory.shanepark.dutypark.attachment.repository.AttachmentRepository
import com.tistory.shanepark.dutypark.attachment.service.StoragePathResolver
import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException
import com.tistory.shanepark.dutypark.member.accountdeletion.worker.AccountDeletionDatabaseCleaner
import com.tistory.shanepark.dutypark.member.block.repository.MemberBlockRepository
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.report.domain.dto.CreateReportRequest
import com.tistory.shanepark.dutypark.report.domain.enums.ReportReason
import com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus
import com.tistory.shanepark.dutypark.report.domain.enums.ReportTargetType
import com.tistory.shanepark.dutypark.report.repository.ContentReportRepository
import com.tistory.shanepark.dutypark.schedule.domain.entity.Schedule
import com.tistory.shanepark.dutypark.schedule.repository.ScheduleRepository
import com.tistory.shanepark.dutypark.schedule.repository.ScheduleRevisionRepository
import com.tistory.shanepark.dutypark.schedule.service.ScheduleRevisionService
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import com.tistory.shanepark.dutypark.todo.domain.entity.Todo
import com.tistory.shanepark.dutypark.todo.repository.TodoRepository
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import org.springframework.beans.factory.annotation.Autowired
import java.nio.file.Files
import java.time.LocalDateTime
import java.util.UUID

class ReportServiceIntegrationTest : DutyparkIntegrationTest() {

    @Autowired
    lateinit var reportService: ReportService

    @Autowired
    lateinit var adminReportService: AdminReportService

    @Autowired
    lateinit var contentReportRepository: ContentReportRepository

    @Autowired
    lateinit var scheduleRepository: ScheduleRepository

    @Autowired
    lateinit var revisionService: ScheduleRevisionService

    @Autowired
    lateinit var revisionRepository: ScheduleRevisionRepository

    @Autowired
    lateinit var todoRepository: TodoRepository

    @Autowired
    lateinit var attachmentRepository: AttachmentRepository

    @Autowired
    lateinit var memberBlockRepository: MemberBlockRepository

    @Autowired
    lateinit var storagePathResolver: StoragePathResolver

    @Autowired
    lateinit var accountCleaner: AccountDeletionDatabaseCleaner

    @Test
    fun `report member stores member snapshot`() {
        val reporter = TestData.member
        val reported = TestData.member2
        reported.profilePhotoPath = "profile/photo.png"
        reported.profilePhotoVersion = 3
        memberRepository.save(reported)
        flushAndClear()

        val result = reportService.createReport(
            reporter.id!!,
            CreateReportRequest(
                targetType = ReportTargetType.MEMBER,
                targetId = reported.id!!.toString(),
                reason = ReportReason.IMPERSONATION,
                detail = null,
            )
        )
        flushAndClear()

        assertThat(result.isNew).isTrue()
        val report = contentReportRepository.findById(result.id).orElseThrow()
        assertThat(report.targetType).isEqualTo(ReportTargetType.MEMBER)
        assertThat(report.targetId).isEqualTo(reported.id!!.toString())
        assertThat(report.reason).isEqualTo(ReportReason.IMPERSONATION)
        assertThat(report.status).isEqualTo(ReportStatus.OPEN)
        assertThat(report.reporter?.id).isEqualTo(reporter.id)
        assertThat(report.reportedMember?.id).isEqualTo(reported.id)
        assertThat(report.reporterName).isEqualTo(reporter.name)
        assertThat(report.reportedMemberName).isEqualTo(reported.name)
        assertThat(report.contentSnapshot).isEqualTo("이름: ${reported.name}\n프로필 사진: 있음(version 3)")
    }

    @Test
    fun `report member without profile photo records absence`() {
        val result = reportService.createReport(
            TestData.member.id!!,
            memberReportRequest(TestData.member2),
        )
        flushAndClear()

        val report = contentReportRepository.findById(result.id).orElseThrow()
        assertThat(report.contentSnapshot)
            .isEqualTo("이름: ${TestData.member2.name}\n프로필 사진: 없음(version 0)")
    }

    @Test
    fun `report member copies the current profile photo as evidence`() {
        val reported = reload(TestData.member2)
        val photoRelativePath = "PROFILE/${reported.id}/evidence-source.png"
        val photo = storagePathResolver.getStorageRoot().resolve(photoRelativePath)
        Files.createDirectories(photo.parent)
        Files.write(photo, byteArrayOf(7, 8, 9))
        reported.profilePhotoPath = photoRelativePath
        flushAndClear()

        val result = reportService.createReport(TestData.member.id!!, memberReportRequest(TestData.member2))
        flushAndClear()

        val report = contentReportRepository.findById(result.id).orElseThrow()
        assertThat(report.snapshotPhotoPath).isEqualTo("REPORT_EVIDENCE/${result.id}/photo.png")
        val copy = storagePathResolver.getStorageRoot().resolve(report.snapshotPhotoPath!!)
        assertThat(Files.readAllBytes(copy)).containsExactly(7, 8, 9)
        Files.write(photo, byteArrayOf(1))
        assertThat(Files.readAllBytes(copy)).containsExactly(7, 8, 9)
        assertThat(adminReportService.findReport(result.id).snapshotPhotoAvailable).isTrue()
    }

    @Test
    fun `report member copies a legacy profile attachment photo as evidence`() {
        val reported = reload(TestData.member2)
        val profileDir = storagePathResolver.getStorageRoot().resolve("PROFILE/${reported.id}")
        Files.createDirectories(profileDir)
        Files.write(profileDir.resolve("legacy-evidence-source.jpg"), byteArrayOf(4, 5, 6))
        attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.PROFILE,
                contextId = reported.id.toString(),
                uploadSessionId = null,
                originalFilename = "profile.jpg",
                storedFilename = "legacy-evidence-source.jpg",
                contentType = "image/jpeg",
                size = 3,
                storagePath = profileDir.toString(),
                createdBy = reported.id!!,
            )
        )
        flushAndClear()

        val result = reportService.createReport(TestData.member.id!!, memberReportRequest(TestData.member2))
        flushAndClear()

        val report = contentReportRepository.findById(result.id).orElseThrow()
        assertThat(report.snapshotPhotoPath).isEqualTo("REPORT_EVIDENCE/${result.id}/photo.jpg")
        val copy = storagePathResolver.getStorageRoot().resolve(report.snapshotPhotoPath!!)
        assertThat(Files.readAllBytes(copy)).containsExactly(4, 5, 6)
    }

    @Test
    fun `report member without a photo file stores no evidence copy`() {
        val reported = reload(TestData.member2)
        reported.profilePhotoPath = "PROFILE/${reported.id}/missing.png"
        flushAndClear()

        val result = reportService.createReport(TestData.member.id!!, memberReportRequest(TestData.member2))
        flushAndClear()

        assertThat(contentReportRepository.findById(result.id).orElseThrow().snapshotPhotoPath).isNull()
        assertThat(adminReportService.findReport(result.id).snapshotPhotoAvailable).isFalse()
    }

    @Test
    fun `report schedule stores title description and attachment names`() {
        val schedule = saveSchedule(TestData.member2, content = "회식", description = "장소는 여기")
        saveAttachment(AttachmentContextType.SCHEDULE, schedule.id.toString(), "photo1.png", orderIndex = 0)
        saveAttachment(AttachmentContextType.SCHEDULE, schedule.id.toString(), "photo2.png", orderIndex = 1)
        flushAndClear()

        val result = reportService.createReport(
            TestData.member.id!!,
            CreateReportRequest(
                targetType = ReportTargetType.SCHEDULE,
                targetId = schedule.id.toString(),
                reason = ReportReason.SPAM,
                detail = null,
            )
        )
        flushAndClear()

        val report = contentReportRepository.findById(result.id).orElseThrow()
        assertThat(report.reportedMember?.id).isEqualTo(TestData.member2.id)
        assertThat(report.reportedMemberName).isEqualTo(TestData.member2.name)
        assertThat(report.scheduleVersion).isEqualTo(0L)
        assertThat(report.scheduleEvidence).contains("회식", "장소는 여기")
        assertThat(report.contentSnapshot)
            .isEqualTo("제목: 회식\n내용: 장소는 여기\n첨부: photo1.png, photo2.png")
    }

    @Test
    fun `report schedule without attachment records none`() {
        val schedule = saveSchedule(TestData.member2, content = "회식", description = "")
        flushAndClear()

        val result = reportService.createReport(
            TestData.member.id!!,
            CreateReportRequest(
                targetType = ReportTargetType.SCHEDULE,
                targetId = schedule.id.toString(),
                reason = ReportReason.SPAM,
                detail = null,
            )
        )
        flushAndClear()

        val report = contentReportRepository.findById(result.id).orElseThrow()
        assertThat(report.contentSnapshot).isEqualTo("제목: 회식\n내용: \n첨부: 없음")
    }

    @Test
    fun `schedule report preserves full description as evidence`() {
        val schedule = saveSchedule(TestData.member2, content = "긴 일정", description = "가".repeat(400))
        flushAndClear()

        val result = reportService.createReport(
            TestData.member.id!!,
            CreateReportRequest(
                targetType = ReportTargetType.SCHEDULE,
                targetId = schedule.id.toString(),
                reason = ReportReason.SPAM,
                detail = null,
            )
        )
        flushAndClear()

        val report = contentReportRepository.findById(result.id).orElseThrow()
        assertThat(report.contentSnapshot).isEqualTo("제목: 긴 일정\n내용: ${"가".repeat(400)}\n첨부: 없음")
    }

    @Test
    fun `report pins the requested version independently from later changes and deletion`() {
        val schedule = saveSchedule(TestData.member2, content = "Before", description = "Original body")
        revisionService.ensureBaseline(schedule)
        val before = revisionService.capture(schedule)
        schedule.content = "Reported title"
        schedule.description = "Reported body"
        revisionService.recordChange(schedule, before, LoginMember(id = TestData.member.id!!, name = TestData.member.name))
        val reportedVersion = schedule.version
        val after = revisionService.capture(schedule)
        schedule.description = "Later body"
        revisionService.recordChange(schedule, after, LoginMember(id = TestData.member2.id!!, name = TestData.member2.name))
        flushAndClear()

        val result = reportService.createReport(
            TestData.member.id!!,
            CreateReportRequest(ReportTargetType.SCHEDULE, schedule.id.toString(), ReportReason.SPAM,
                scheduleVersion = reportedVersion),
        )
        flushAndClear()
        val report = contentReportRepository.findById(result.id).orElseThrow()
        assertThat(report.scheduleVersion).isEqualTo(reportedVersion)
        assertThat(report.reportedMember).isNull()
        assertThat(report.contentSnapshot).contains("Reported title", "Reported body").doesNotContain("Later body")
        val detail = adminReportService.findReport(result.id)
        assertThat(detail.targetVersionChanged).isTrue()
        assertThat(detail.currentScheduleVersion).isEqualTo(schedule.version)
        assertThat(detail.currentScheduleSnapshot?.description).isEqualTo("Later body")
        val evidence = report.scheduleEvidence
        assertThat(evidence).contains("Reported body", TestData.member.name).doesNotContain("Later body", "Original body")

        scheduleRepository.deleteById(schedule.id)
        flushAndClear()

        assertThat(revisionRepository.findAllByScheduleIdAndVersionLessThanEqualOrderByVersionAsc(schedule.id, Long.MAX_VALUE)).isEmpty()
        assertThat(contentReportRepository.findById(result.id).orElseThrow().scheduleEvidence).isEqualTo(evidence)
    }

    @Test
    fun `owner can report delegated changes after editing time and cannot accidentally block themselves`() {
        val schedule = saveSchedule(TestData.member, content = "My schedule", description = "Original")
        revisionService.ensureBaseline(schedule)
        val before = revisionService.capture(schedule)
        schedule.description = "Delegated edit"
        revisionService.recordChange(schedule, before, LoginMember(id = TestData.member2.id!!, name = TestData.member2.name))
        val delegated = revisionService.capture(schedule)
        schedule.startDateTime = schedule.startDateTime.plusHours(1)
        schedule.endDateTime = schedule.endDateTime.plusHours(1)
        revisionService.recordChange(schedule, delegated, LoginMember(id = TestData.member.id!!, name = TestData.member.name))
        flushAndClear()
        val request = CreateReportRequest(ReportTargetType.SCHEDULE, schedule.id.toString(), ReportReason.HARASSMENT,
            alsoBlock = true, scheduleVersion = schedule.version)

        val first = reportService.createReport(TestData.member.id!!, request)
        val duplicate = reportService.createReport(TestData.member.id!!, request)
        flushAndClear()

        assertThat(first.isNew).isTrue()
        assertThat(duplicate.id).isEqualTo(first.id)
        assertThat(duplicate.isNew).isFalse()
        assertThat(memberBlockRepository.findAll()).isEmpty()
        val evidence = objectMapper.readTree(contentReportRepository.findById(first.id).orElseThrow().scheduleEvidence)
        assertThat(evidence["snapshot"]["description"].asText()).isEqualTo("Delegated edit")
        assertThat(evidence["fieldAuthors"]["description"]["actorId"].asLong()).isEqualTo(TestData.member2.id)
        assertThat(evidence["fieldAuthors"]["startDateTime"]["actorId"].asLong()).isEqualTo(TestData.member.id)
    }

    @Test
    fun `schedule evidence names members as they are at report time and keeps its stored shape`() {
        val owner = TestData.member2
        val tagged = memberRepository.save(Member("tagged", "tagged@duty.park", "pass"))
        val editor = memberRepository.save(Member("editor", "editor@duty.park", "pass"))
        val former = memberRepository.save(Member("former", "former@duty.park", "pass"))
        val schedule = saveSchedule(owner, content = "Shared", description = "Original")
        schedule.createdById = editor.id
        schedule.addTag(tagged)
        schedule.addTag(former)
        revisionService.recordCreation(schedule, LoginMember(id = editor.id!!, name = editor.name))
        listOf(former, editor).forEach { actor ->
            val before = revisionService.capture(schedule)
            schedule.description = "Edited by ${actor.id}"
            revisionService.recordChange(schedule, before, LoginMember(id = actor.id!!, name = actor.name))
        }
        flushAndClear()
        reload(owner).name = "owner-now"
        reload(tagged).name = "tagged-now"
        reload(editor).name = "editor-now"
        accountCleaner.clean(listOf(former.id!!), emptyList())
        flushAndClear()

        val reportId = reportService.createReport(TestData.member.id!!,
            CreateReportRequest(ReportTargetType.SCHEDULE, schedule.id.toString(), ReportReason.SPAM)).id
        flushAndClear()
        reload(editor).name = "editor-later"
        flushAndClear()

        val evidence = objectMapper.readTree(contentReportRepository.findById(reportId).orElseThrow().scheduleEvidence)
        assertThat(evidence.propertyNames()).containsExactlyInAnyOrder(
            "version", "snapshot", "owner", "createdBy", "history", "fieldAuthors")
        assertThat(evidence["snapshot"].propertyNames()).containsExactlyInAnyOrder(
            "content", "displayContent", "description", "startDateTime", "endDateTime", "visibility",
            "ownerMemberId", "tags", "attachments")
        assertThat(evidence["snapshot"]["tags"]).isEqualTo(objectMapper.readTree(
            """[{"id":${tagged.id},"name":"tagged-now"},{"id":${former.id},"name":""}]"""))
        assertThat(evidence["owner"]).isEqualTo(objectMapper.readTree("""{"id":${owner.id},"name":"owner-now"}"""))
        assertThat(evidence["createdBy"]).isEqualTo(objectMapper.readTree("""{"id":${editor.id},"name":"editor-now"}"""))
        val history = evidence["history"].toList()
        assertThat(history).allSatisfy {
            assertThat(it.propertyNames()).containsExactlyInAnyOrder(
                "version", "actorId", "actorName", "source", "editedAt", "changedFields")
        }
        assertThat(history.map { it["actorId"].asLong() }).containsExactly(editor.id, former.id, editor.id)
        assertThat(history.map { it["actorName"].stringValue(null) }).containsExactly("editor-now", null, "editor-now")
        assertThat(history.first()["changedFields"].values().map { it.asString() }).contains("tags")
        assertThat(evidence["fieldAuthors"]["description"]["actorName"].asString()).isEqualTo("editor-now")
    }

    @Test
    fun `owner-authored schedule report preserves combined blocking`() {
        val schedule = saveSchedule(TestData.member2, content = "Owner authored", description = "")
        flushAndClear()

        val result = reportService.createReport(TestData.member.id!!,
            CreateReportRequest(ReportTargetType.SCHEDULE, schedule.id.toString(), ReportReason.SPAM,
                alsoBlock = true, scheduleVersion = 0))
        flushAndClear()

        assertThat(result.isNew).isTrue()
        assertThat(memberBlockRepository.existsBetween(TestData.member.id!!, TestData.member2.id!!)).isTrue()
        assertThat(contentReportRepository.findById(result.id).orElseThrow().reportedMember?.id)
            .isEqualTo(TestData.member2.id)
    }

    @Test
    fun `reports for different versions of a schedule are distinct`() {
        val schedule = saveSchedule(TestData.member2, content = "Version zero", description = "")
        revisionService.ensureBaseline(schedule)
        val first = reportService.createReport(TestData.member.id!!,
            CreateReportRequest(ReportTargetType.SCHEDULE, schedule.id.toString(), ReportReason.SPAM, scheduleVersion = 0))
        val before = revisionService.capture(schedule)
        schedule.content = "Version one"
        revisionService.recordChange(schedule, before, LoginMember(id = TestData.member2.id!!, name = TestData.member2.name))
        flushAndClear()

        val second = reportService.createReport(TestData.member.id!!,
            CreateReportRequest(ReportTargetType.SCHEDULE, schedule.id.toString(), ReportReason.SPAM, scheduleVersion = 1))

        assertThat(second.isNew).isTrue()
        assertThat(second.id).isNotEqualTo(first.id)
    }

    @Test
    fun `report todo stores title content and attachment names`() {
        val todo = saveTodo(TestData.member2, title = "할 일", content = "설명")
        saveAttachment(AttachmentContextType.TODO, todo.id.toString(), "doc.pdf")
        flushAndClear()

        val result = reportService.createReport(
            TestData.member.id!!,
            CreateReportRequest(
                targetType = ReportTargetType.TODO,
                targetId = todo.id.toString(),
                reason = ReportReason.HARASSMENT,
                detail = "불쾌합니다",
            )
        )
        flushAndClear()

        val report = contentReportRepository.findById(result.id).orElseThrow()
        assertThat(report.reportedMember?.id).isEqualTo(TestData.member2.id)
        assertThat(report.detail).isEqualTo("불쾌합니다")
        assertThat(report.contentSnapshot).isEqualTo("제목: 할 일\n내용: 설명\n첨부: doc.pdf")
    }

    @Test
    fun `reporting own member profile throws report-self`() {
        val exception = assertThrows<BadRequestException> {
            reportService.createReport(TestData.member.id!!, memberReportRequest(TestData.member))
        }

        assertThat(exception.message).isEqualTo("report.self")
        assertThat(contentReportRepository.findAll()).isEmpty()
    }

    @Test
    fun `reporting own schedule throws report-self`() {
        val schedule = saveSchedule(TestData.member, content = "내 일정", description = "")
        flushAndClear()

        val exception = assertThrows<BadRequestException> {
            reportService.createReport(
                TestData.member.id!!,
                CreateReportRequest(
                    targetType = ReportTargetType.SCHEDULE,
                    targetId = schedule.id.toString(),
                    reason = ReportReason.SPAM,
                    detail = null,
                )
            )
        }

        assertThat(exception.message).isEqualTo("report.self")
    }

    @Test
    fun `reporting own todo throws report-self`() {
        val todo = saveTodo(TestData.member, title = "내 할 일", content = "")
        flushAndClear()

        val exception = assertThrows<BadRequestException> {
            reportService.createReport(
                TestData.member.id!!,
                CreateReportRequest(
                    targetType = ReportTargetType.TODO,
                    targetId = todo.id.toString(),
                    reason = ReportReason.SPAM,
                    detail = null,
                )
            )
        }

        assertThat(exception.message).isEqualTo("report.self")
    }

    @Test
    fun `OTHER reason without detail throws report-detail-required`() {
        val exception = assertThrows<BadRequestException> {
            reportService.createReport(
                TestData.member.id!!,
                memberReportRequest(TestData.member2, reason = ReportReason.OTHER, detail = "  "),
            )
        }

        assertThat(exception.message).isEqualTo("report.detail.required")
        assertThat(contentReportRepository.findAll()).isEmpty()
    }

    @Test
    fun `OTHER reason with detail is accepted`() {
        val result = reportService.createReport(
            TestData.member.id!!,
            memberReportRequest(TestData.member2, reason = ReportReason.OTHER, detail = "기타 사유"),
        )
        flushAndClear()

        assertThat(contentReportRepository.findById(result.id).orElseThrow().detail).isEqualTo("기타 사유")
    }

    @Test
    fun `duplicate open report returns the existing report id`() {
        val first = reportService.createReport(TestData.member.id!!, memberReportRequest(TestData.member2))
        flushAndClear()

        val second = reportService.createReport(TestData.member.id!!, memberReportRequest(TestData.member2))
        flushAndClear()

        assertThat(second.isNew).isFalse()
        assertThat(second.id).isEqualTo(first.id)
        assertThat(contentReportRepository.findAll()).hasSize(1)
    }

    @Test
    fun `report is created again once the previous one is no longer open`() {
        val first = reportService.createReport(TestData.member.id!!, memberReportRequest(TestData.member2))
        flushAndClear()
        contentReportRepository.findById(first.id).orElseThrow().status = ReportStatus.RESOLVED
        flushAndClear()

        val second = reportService.createReport(TestData.member.id!!, memberReportRequest(TestData.member2))
        flushAndClear()

        assertThat(second.isNew).isTrue()
        assertThat(second.id).isNotEqualTo(first.id)
        assertThat(contentReportRepository.findAll()).hasSize(2)
    }

    @Test
    fun `alsoBlock blocks the content owner and removes the friendship`() {
        val reporter = TestData.member
        val reported = TestData.member2
        makeThemFriend(reporter, reported)
        flushAndClear()

        reportService.createReport(
            reporter.id!!,
            memberReportRequest(reported).copy(alsoBlock = true),
        )
        flushAndClear()

        assertThat(memberBlockRepository.existsByBlockerIdAndBlockedId(reporter.id!!, reported.id!!)).isTrue()
        assertThat(
            friendRelationRepository.findByMemberAndFriend(reload(reporter), reload(reported))
        ).isNull()
        assertThat(
            friendRelationRepository.findByMemberAndFriend(reload(reported), reload(reporter))
        ).isNull()
    }

    @Test
    fun `report without alsoBlock does not block`() {
        reportService.createReport(TestData.member.id!!, memberReportRequest(TestData.member2))
        flushAndClear()

        assertThat(memberBlockRepository.findAll()).isEmpty()
    }

    @Test
    fun `reporting an unknown member throws`() {
        assertThrows<NoSuchElementException> {
            reportService.createReport(
                TestData.member.id!!,
                CreateReportRequest(
                    targetType = ReportTargetType.MEMBER,
                    targetId = "-1",
                    reason = ReportReason.SPAM,
                    detail = null,
                )
            )
        }
    }

    @Test
    fun `reporting an unknown schedule throws`() {
        assertThrows<NoSuchElementException> {
            reportService.createReport(
                TestData.member.id!!,
                CreateReportRequest(
                    targetType = ReportTargetType.SCHEDULE,
                    targetId = "01912e3d-0000-7000-8000-000000000000",
                    reason = ReportReason.SPAM,
                    detail = null,
                )
            )
        }
    }

    @Test
    fun `reporting a malformed target id throws`() {
        assertThrows<NoSuchElementException> {
            reportService.createReport(
                TestData.member.id!!,
                CreateReportRequest(
                    targetType = ReportTargetType.TODO,
                    targetId = "not-a-uuid",
                    reason = ReportReason.SPAM,
                    detail = null,
                )
            )
        }
    }

    @Test
    fun `report survives member deletion with null foreign keys`() {
        val reporter = memberRepository.save(Member("reporter", "reporter@duty.park", "pass"))
        val reported = memberRepository.save(Member("reported", "reported@duty.park", "pass"))
        flushAndClear()
        val result = reportService.createReport(reporter.id!!, memberReportRequest(reported))
        flushAndClear()

        em.createNativeQuery("delete from member where id in (:ids)")
            .setParameter("ids", listOf(reporter.id!!, reported.id!!))
            .executeUpdate()
        flushAndClear()

        val report = contentReportRepository.findById(result.id).orElseThrow()
        assertThat(report.reporter).isNull()
        assertThat(report.reportedMember).isNull()
        assertThat(report.reporterName).isEqualTo("reporter")
        assertThat(report.reportedMemberName).isEqualTo("reported")
    }

    @Test
    fun `cancel own open report withdraws it and keeps the record`() {
        val created = reportService.createReport(TestData.member.id!!, memberReportRequest(TestData.member2))
        flushAndClear()

        val canceled = reportService.cancelReport(TestData.member.id!!, created.id)
        flushAndClear()

        assertThat(canceled.id).isEqualTo(created.id)
        assertThat(canceled.status).isEqualTo(ReportStatus.CANCELED)
        assertThat(canceled.resolvedAt).isNotNull()

        val saved = contentReportRepository.findById(created.id).orElseThrow()
        assertThat(saved.status).isEqualTo(ReportStatus.CANCELED)
        assertThat(saved.resolvedAt).isNotNull()
        // resolvedBy 는 처리한 관리자 자리라 본인 철회에는 남지 않는다.
        assertThat(saved.resolvedBy).isNull()
    }

    @Test
    fun `canceling a report of another reporter throws not found`() {
        val created = reportService.createReport(TestData.member.id!!, memberReportRequest(TestData.member2))
        flushAndClear()

        val exception = assertThrows<NoSuchElementException> {
            reportService.cancelReport(TestData.member2.id!!, created.id)
        }

        assertThat(exception.message).isEqualTo("common.notFound")
        assertThat(contentReportRepository.findById(created.id).orElseThrow().status).isEqualTo(ReportStatus.OPEN)
    }

    @Test
    fun `canceling an unknown report throws not found`() {
        val exception = assertThrows<NoSuchElementException> {
            reportService.cancelReport(TestData.member.id!!, UUID.randomUUID())
        }

        assertThat(exception.message).isEqualTo("common.notFound")
    }

    @Test
    fun `canceling a report the admin already handled throws report-cancel-notOpen`() {
        assertCancelRejected(TestData.member2, ReportStatus.RESOLVED)
        assertCancelRejected(TestData.admin, ReportStatus.DISMISSED)
    }

    @Test
    fun `canceling an already canceled report throws report-cancel-notOpen`() {
        val created = reportService.createReport(TestData.member.id!!, memberReportRequest(TestData.member2))
        flushAndClear()
        reportService.cancelReport(TestData.member.id!!, created.id)
        flushAndClear()

        val exception = assertThrows<BadRequestException> {
            reportService.cancelReport(TestData.member.id!!, created.id)
        }

        assertThat(exception.message).isEqualTo("report.cancel.notOpen")
    }

    @Test
    fun `canceling a report leaves the block it created in place`() {
        val created = reportService.createReport(
            TestData.member.id!!,
            memberReportRequest(TestData.member2).copy(alsoBlock = true),
        )
        flushAndClear()

        reportService.cancelReport(TestData.member.id!!, created.id)
        flushAndClear()

        assertThat(memberBlockRepository.existsByBlockerIdAndBlockedId(TestData.member.id!!, TestData.member2.id!!))
            .isTrue()
    }

    @Test
    fun `report is created again once the previous one is canceled`() {
        val first = reportService.createReport(TestData.member.id!!, memberReportRequest(TestData.member2))
        flushAndClear()
        reportService.cancelReport(TestData.member.id!!, first.id)
        flushAndClear()

        val second = reportService.createReport(TestData.member.id!!, memberReportRequest(TestData.member2))
        flushAndClear()

        assertThat(second.isNew).isTrue()
        assertThat(second.id).isNotEqualTo(first.id)
        assertThat(contentReportRepository.findAll()).hasSize(2)
    }

    private fun assertCancelRejected(target: Member, status: ReportStatus) {
        val created = reportService.createReport(TestData.member.id!!, memberReportRequest(target))
        flushAndClear()
        contentReportRepository.findById(created.id).orElseThrow().status = status
        flushAndClear()

        val exception = assertThrows<BadRequestException> {
            reportService.cancelReport(TestData.member.id!!, created.id)
        }

        assertThat(exception.message).isEqualTo("report.cancel.notOpen")
        assertThat(contentReportRepository.findById(created.id).orElseThrow().status).isEqualTo(status)
    }

    private fun memberReportRequest(
        target: Member,
        reason: ReportReason = ReportReason.SPAM,
        detail: String? = null,
    ) = CreateReportRequest(
        targetType = ReportTargetType.MEMBER,
        targetId = target.id!!.toString(),
        reason = reason,
        detail = detail,
    )

    private fun saveSchedule(member: Member, content: String, description: String): Schedule {
        return scheduleRepository.save(
            Schedule(
                member = reload(member),
                content = content,
                description = description,
                startDateTime = LocalDateTime.of(2026, 8, 18, 10, 0),
                endDateTime = LocalDateTime.of(2026, 8, 18, 11, 0),
            )
        )
    }

    private fun saveTodo(member: Member, title: String, content: String): Todo {
        return todoRepository.save(
            Todo(
                member = reload(member),
                title = title,
                content = content,
                position = 0,
            )
        )
    }

    private fun saveAttachment(
        contextType: AttachmentContextType,
        contextId: String,
        originalFilename: String,
        orderIndex: Int = 0,
    ) {
        attachmentRepository.save(
            Attachment(
                contextType = contextType,
                contextId = contextId,
                originalFilename = originalFilename,
                storedFilename = "stored-$originalFilename",
                contentType = "image/png",
                size = 100,
                storagePath = "/tmp/$originalFilename",
                orderIndex = orderIndex,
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
