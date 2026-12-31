package com.tistory.shanepark.dutypark.attachment.service

import com.tistory.shanepark.dutypark.attachment.dto.FinalizeSessionRequest
import com.tistory.shanepark.dutypark.attachment.domain.entity.Attachment
import com.tistory.shanepark.dutypark.attachment.domain.entity.AttachmentUploadSession
import com.tistory.shanepark.dutypark.attachment.domain.enums.AttachmentContextType
import com.tistory.shanepark.dutypark.attachment.domain.enums.ThumbnailStatus
import com.tistory.shanepark.dutypark.attachment.repository.AttachmentRepository
import com.tistory.shanepark.dutypark.common.exceptions.AuthException
import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.assertThatThrownBy
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test
import org.slf4j.LoggerFactory
import ch.qos.logback.classic.Logger as LogbackLogger
import ch.qos.logback.core.read.ListAppender
import ch.qos.logback.classic.spi.ILoggingEvent
import com.tistory.shanepark.dutypark.attachment.dto.ReorderAttachmentsRequest
import org.springframework.context.ApplicationEventPublisher
import org.springframework.mock.web.MockMultipartFile
import java.nio.file.Files
import java.nio.file.Path
import java.io.IOException
import java.time.Clock
import java.time.Instant
import java.time.ZoneId
import java.util.*

class AttachmentServiceTest {

    private lateinit var service: AttachmentService
    private lateinit var attachmentRepository: FakeAttachmentRepository
    private lateinit var validationService: AttachmentValidationService
    private lateinit var pathResolver: StoragePathResolver
    private lateinit var fileSystemService: FileSystemService
    private lateinit var fakeFileSpy: FakeFileSpy
    private lateinit var thumbnailService: ThumbnailService
    private lateinit var fakeThumbnailSpy: FakeThumbnailSpy
    private lateinit var permissionEvaluator: AttachmentPermissionEvaluator
    private lateinit var sessionService: AttachmentUploadSessionService
    private lateinit var tempDir: Path
    private lateinit var storageProperties: com.tistory.shanepark.dutypark.common.config.StorageProperties
    private val loginMember = LoginMember(id = 1L, name = "testuser")
    private val clock = Clock.fixed(Instant.parse("2025-10-22T01:00:00Z"), ZoneId.systemDefault())

    @BeforeEach
    fun setUp() {
        tempDir = Files.createTempDirectory("attachment-test")
        storageProperties = com.tistory.shanepark.dutypark.common.config.StorageProperties(
            root = tempDir.toString(),
            maxFileSize = org.springframework.util.unit.DataSize.ofMegabytes(50),
            blacklistExt = listOf("exe", "sh"),
            thumbnail = com.tistory.shanepark.dutypark.common.config.StorageProperties.ThumbnailProperties(maxSide = 200),
            sessionExpirationHours = 24
        )
        attachmentRepository = FakeAttachmentRepository()
        validationService = AttachmentValidationService(storageProperties)
        pathResolver = StoragePathResolver(storageProperties)
        fakeFileSpy = FakeFileSpy()
        fileSystemService = TestFileSystemService(fakeFileSpy)
        fakeThumbnailSpy = FakeThumbnailSpy()
        thumbnailService = TestThumbnailService(
            fakeThumbnailSpy,
            storageProperties,
            attachmentRepository,
            pathResolver,
            fileSystemService
        )
        permissionEvaluator = org.mockito.kotlin.mock()
        sessionService = org.mockito.kotlin.mock()
        val eventPublisher = org.mockito.kotlin.mock<ApplicationEventPublisher>()
        service = AttachmentService(
            attachmentRepository,
            validationService,
            pathResolver,
            fileSystemService,
            thumbnailService,
            permissionEvaluator,
            sessionService,
            eventPublisher,
            org.mockito.kotlin.mock(),
            org.mockito.kotlin.mock(),
        )
    }

    @Test
    fun `uploadFile should save attachment with generated filename`() {
        val sessionId = UUID.randomUUID()
        val session = AttachmentUploadSession(
            contextType = AttachmentContextType.SCHEDULE,
            targetContextId = null,
            ownerId = loginMember.id,
            expiresAt = Instant.now().plusSeconds(3600)
        )
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(session)

        val file = MockMultipartFile(
            "file",
            "test.png",
            "image/png",
            "test content".toByteArray()
        )

        val result = service.uploadFile(
            loginMember = loginMember,
            sessionId = sessionId,
            file = file
        )

        assertThat(result.id).isNotNull
        assertThat(result.contextType).isEqualTo(AttachmentContextType.SCHEDULE)
        assertThat(result.uploadSessionId).isEqualTo(sessionId)
        assertThat(result.contextId).isNull()
        assertThat(result.originalFilename).isEqualTo("test.png")
        assertThat(result.contentType).isEqualTo("image/png")
        assertThat(result.size).isEqualTo(12L)
        assertThat(result.storedFilename).isNotEqualTo("test.png")
        assertThat(result.storedFilename).endsWith(".png")
        assertThat(result.createdBy).isEqualTo(loginMember.id)
        assertThat(result.orderIndex).isEqualTo(0)
        assertThat(attachmentRepository.savedAttachments).hasSize(1)
        assertThat(fakeFileSpy.writtenFiles).hasSize(1)
    }

    @Test
    fun `uploadFile log identifies actor session context and uploaded attachment`() {
        val sessionId = UUID.randomUUID()
        val session = AttachmentUploadSession(
            contextType = AttachmentContextType.SCHEDULE,
            targetContextId = null,
            ownerId = loginMember.id,
            expiresAt = Instant.now().plusSeconds(3600)
        )
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(session)

        val logger = LoggerFactory.getLogger(AttachmentService::class.java) as LogbackLogger
        val appender = ListAppender<ILoggingEvent>().apply { start() }
        logger.addAppender(appender)
        val result = try {
            service.uploadFile(
                loginMember,
                sessionId,
                MockMultipartFile("file", "receipt.png", "image/png", byteArrayOf(1, 2, 3))
            )
        } finally {
            logger.detachAppender(appender)
        }

        assertThat(appender.list).hasSize(1)
        val message = appender.list.single().formattedMessage
        assertThat(message)
            .contains(loginMember.id.toString())
            .contains(loginMember.name)
            .contains(sessionId.toString())
            .contains("SCHEDULE")
            .contains(result.id.toString())
            .contains("receipt.png")
            .contains("3")
    }

    @Test
    fun `uploadFile failure log escapes filename and keeps safe exception diagnostics`() {
        val sessionId = UUID.randomUUID()
        val session = AttachmentUploadSession(
            contextType = AttachmentContextType.SCHEDULE,
            targetContextId = null,
            ownerId = loginMember.id,
            expiresAt = Instant.now().plusSeconds(3600)
        )
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(session)
        fakeFileSpy.writeFailure = {
            IOException("disk failed\nunsafe detail", IllegalStateException("cause\nunsafe detail"))
        }

        val logger = LoggerFactory.getLogger(AttachmentService::class.java) as LogbackLogger
        val appender = ListAppender<ILoggingEvent>().apply { start() }
        logger.addAppender(appender)
        try {
            assertThatThrownBy {
                service.uploadFile(
                    loginMember,
                    sessionId,
                    MockMultipartFile("file", "bad\nname.txt", "text/plain", byteArrayOf(1, 2, 3))
                )
            }.isInstanceOf(IOException::class.java)
        } finally {
            logger.detachAppender(appender)
        }

        assertThat(appender.list).hasSize(1)
        val event = appender.list.single()
        assertThat(event.throwableProxy).isNull()
        assertThat(event.formattedMessage)
            .doesNotContain("\n")
            .contains("bad\\nname.txt")
            .contains(loginMember.id.toString())
            .contains(loginMember.name)
            .contains(sessionId.toString())
            .contains("SCHEDULE")
            .contains("java.io.IOException")
            .contains("java.lang.IllegalStateException")
            .contains("stackFrames")
            .contains("AttachmentService.uploadFile")
            .doesNotContain("unsafe detail")
    }

    @Test
    fun `finalizeSession failure log escapes filename and keeps safe exception diagnostics`() {
        val sessionId = UUID.randomUUID()
        val contextId = UUID.randomUUID().toString()
        val session = AttachmentUploadSession(
            contextType = AttachmentContextType.SCHEDULE,
            targetContextId = null,
            ownerId = loginMember.id,
            expiresAt = Instant.now().plusSeconds(3600)
        )
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(session)
        val tempSessionDir = pathResolver.resolveTemporaryDirectory(sessionId)
        Files.createDirectories(tempSessionDir)
        val kept = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = sessionId,
                originalFilename = "kept.txt",
                storedFilename = "kept.txt",
                contentType = "text/plain",
                size = 1,
                storagePath = tempSessionDir.toString(),
                createdBy = loginMember.id
            )
        )
        val deleted = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = sessionId,
                originalFilename = "bad\nname.txt",
                storedFilename = "bad-name.txt",
                contentType = "text/plain",
                size = 1,
                storagePath = tempSessionDir.toString(),
                createdBy = loginMember.id
            )
        )
        Files.write(tempSessionDir.resolve(kept.storedFilename), byteArrayOf(1))
        Files.createDirectories(tempSessionDir.resolve(deleted.storedFilename))
        Files.write(tempSessionDir.resolve(deleted.storedFilename).resolve("child.txt"), byteArrayOf(1))

        val logger = LoggerFactory.getLogger(AttachmentService::class.java) as LogbackLogger
        val appender = ListAppender<ILoggingEvent>().apply { start() }
        logger.addAppender(appender)
        try {
            assertThatThrownBy {
                service.finalizeSession(
                    loginMember,
                    sessionId,
                    FinalizeSessionRequest(contextId, listOf(kept.id))
                )
            }.isInstanceOf(IllegalStateException::class.java)
        } finally {
            logger.detachAppender(appender)
        }

        assertThat(appender.list).hasSize(1)
        val event = appender.list.single()
        assertThat(event.throwableProxy).isNull()
        assertThat(event.formattedMessage)
            .doesNotContain("\n")
            .contains(loginMember.id.toString())
            .contains(loginMember.name)
            .contains(sessionId.toString())
            .contains(contextId)
            .contains("SCHEDULE")
            .contains("java.nio.file.")
            .contains("stackFrames")
            .contains("AttachmentService.deleteTempAttachment")
    }

    @Test
    fun `reorder log records actor and each changed order`() {
        val contextId = UUID.randomUUID().toString()
        val first = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = contextId,
                originalFilename = "first.txt",
                storedFilename = "first-stored.txt",
                contentType = "text/plain",
                size = 1,
                storagePath = tempDir.toString(),
                orderIndex = 0,
                createdBy = loginMember.id
            )
        )
        val second = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = contextId,
                originalFilename = "second.txt",
                storedFilename = "second-stored.txt",
                contentType = "text/plain",
                size = 2,
                storagePath = tempDir.toString(),
                orderIndex = 1,
                createdBy = loginMember.id
            )
        )

        val logger = LoggerFactory.getLogger(AttachmentService::class.java) as LogbackLogger
        val appender = ListAppender<ILoggingEvent>().apply { start() }
        logger.addAppender(appender)
        try {
            service.reorderAttachments(
                loginMember,
                ReorderAttachmentsRequest(
                    contextType = AttachmentContextType.SCHEDULE,
                    contextId = contextId,
                    orderedAttachmentIds = listOf(second.id, first.id)
                )
            )
        } finally {
            logger.detachAppender(appender)
        }

        val messages = appender.list.map { it.formattedMessage }
        assertThat(messages).hasSize(2)
        assertThat(messages.joinToString("\n"))
            .contains(loginMember.id.toString())
            .contains(loginMember.name)
            .contains(contextId)
            .contains(first.id.toString())
            .contains(second.id.toString())
            .contains("\"before\":0")
            .contains("\"after\":1")
            .contains("\"before\":1")
            .contains("\"after\":0")
    }

    @Test
    fun `uploadFile should set thumbnail status to PENDING for image files`() {
        val sessionId = UUID.randomUUID()
        val session = AttachmentUploadSession(
            contextType = AttachmentContextType.SCHEDULE,
            targetContextId = null,
            ownerId = loginMember.id,
            expiresAt = Instant.now().plusSeconds(3600)
        )
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(session)

        val file = MockMultipartFile(
            "file",
            "image.jpg",
            "image/jpeg",
            "image content".toByteArray()
        )

        fakeThumbnailSpy.canGenerateResult = true
        fakeThumbnailSpy.generateResult = true

        val result = service.uploadFile(
            loginMember = loginMember,
            sessionId = sessionId,
            file = file
        )

        assertThat(result.thumbnailStatus).isIn(ThumbnailStatus.PENDING, ThumbnailStatus.COMPLETED)
    }

    @Test
    fun `uploadFile should set thumbnail status to NONE for non-image files`() {
        val sessionId = UUID.randomUUID()
        val session = AttachmentUploadSession(
            contextType = AttachmentContextType.SCHEDULE,
            targetContextId = null,
            ownerId = loginMember.id,
            expiresAt = Instant.now().plusSeconds(3600)
        )
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(session)

        val file = MockMultipartFile(
            "file",
            "document.pdf",
            "application/pdf",
            "pdf content".toByteArray()
        )

        fakeThumbnailSpy.canGenerateResult = false

        val result = service.uploadFile(
            loginMember = loginMember,
            sessionId = sessionId,
            file = file
        )

        assertThat(result.thumbnailStatus).isEqualTo(ThumbnailStatus.NONE)
    }

    @Test
    fun `uploadFile should set orderIndex based on existing attachments in session`() {
        val sessionId = UUID.randomUUID()
        val session = AttachmentUploadSession(
            contextType = AttachmentContextType.SCHEDULE,
            targetContextId = null,
            ownerId = loginMember.id,
            expiresAt = Instant.now().plusSeconds(3600)
        )
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(session)

        val file1 = MockMultipartFile("file", "file1.txt", "text/plain", "content1".toByteArray())
        val file2 = MockMultipartFile("file", "file2.txt", "text/plain", "content2".toByteArray())
        val file3 = MockMultipartFile("file", "file3.txt", "text/plain", "content3".toByteArray())

        val attachment1 = service.uploadFile(loginMember, sessionId, file1)
        val attachment2 = service.uploadFile(loginMember, sessionId, file2)
        val attachment3 = service.uploadFile(loginMember, sessionId, file3)

        assertThat(attachment1.orderIndex).isEqualTo(0)
        assertThat(attachment2.orderIndex).isEqualTo(1)
        assertThat(attachment3.orderIndex).isEqualTo(2)
    }

    @Test
    fun `synchronizeContextAttachments should remove attachments missing from ordered ids when session is empty`() {
        val sessionId = UUID.randomUUID()
        val scheduleId = UUID.randomUUID().toString()
        val session = AttachmentUploadSession(
            contextType = AttachmentContextType.SCHEDULE,
            targetContextId = null,
            ownerId = loginMember.id,
            expiresAt = clock.instant().plusSeconds(3600)
        )
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(session)

        val storagePath = pathResolver.resolveContextDirectory(AttachmentContextType.SCHEDULE, scheduleId).toString()
        val kept = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = scheduleId,
                uploadSessionId = null,
                originalFilename = "keep.txt",
                storedFilename = "keep.txt",
                contentType = "text/plain",
                size = 10,
                storagePath = storagePath,
                orderIndex = 0,
                createdBy = loginMember.id
            )
        )
        val removed = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = scheduleId,
                uploadSessionId = null,
                originalFilename = "remove.txt",
                storedFilename = "remove.txt",
                contentType = "text/plain",
                size = 10,
                storagePath = storagePath,
                orderIndex = 1,
                createdBy = loginMember.id
            )
        )

        service.synchronizeContextAttachments(
            loginMember = loginMember,
            contextType = AttachmentContextType.SCHEDULE,
            contextId = scheduleId,
            attachmentSessionId = sessionId,
            orderedAttachmentIds = listOf(kept.id)
        )

        assertThat(attachmentRepository.findById(kept.id)).isPresent
        assertThat(attachmentRepository.findById(removed.id)).isEmpty
        org.mockito.kotlin.verify(sessionService).deleteSession(sessionId)
    }

    @Test
    fun `synchronizeContextAttachments should delete storage directory when all attachments removed`() {
        val sessionId = UUID.randomUUID()
        val scheduleId = UUID.randomUUID().toString()
        val session = AttachmentUploadSession(
            contextType = AttachmentContextType.SCHEDULE,
            targetContextId = null,
            ownerId = loginMember.id,
            expiresAt = clock.instant().plusSeconds(3600)
        )
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(session)

        val storageDir = pathResolver.resolveContextDirectory(AttachmentContextType.SCHEDULE, scheduleId)
        Files.createDirectories(storageDir)

        attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = scheduleId,
                uploadSessionId = null,
                originalFilename = "remove.txt",
                storedFilename = "remove.txt",
                contentType = "text/plain",
                size = 10,
                storagePath = storageDir.toString(),
                orderIndex = 0,
                createdBy = loginMember.id
            )
        )

        service.synchronizeContextAttachments(
            loginMember = loginMember,
            contextType = AttachmentContextType.SCHEDULE,
            contextId = scheduleId,
            attachmentSessionId = sessionId,
            orderedAttachmentIds = emptyList()
        )

        assertThat(Files.exists(storageDir)).isFalse()
    }

    @Test
    fun `synchronizeContextAttachments should delete existing attachments when ordered ids are empty`() {
        val scheduleId = UUID.randomUUID().toString()
        val storageDir = pathResolver.resolveContextDirectory(AttachmentContextType.SCHEDULE, scheduleId)
        Files.createDirectories(storageDir)

        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = scheduleId,
                uploadSessionId = null,
                originalFilename = "remove.txt",
                storedFilename = "remove.txt",
                contentType = "text/plain",
                size = 10,
                storagePath = storageDir.toString(),
                orderIndex = 0,
                createdBy = loginMember.id
            )
        )

        service.synchronizeContextAttachments(
            loginMember = loginMember,
            contextType = AttachmentContextType.SCHEDULE,
            contextId = scheduleId,
            attachmentSessionId = null,
            orderedAttachmentIds = emptyList()
        )

        assertThat(attachmentRepository.findById(attachment.id)).isEmpty
        assertThat(Files.exists(storageDir)).isFalse()
    }

    @Test
    fun `uploadFile rejects an existing TEAM session before writing storage`() {
        val sessionId = UUID.randomUUID()
        val session = AttachmentUploadSession(
            contextType = AttachmentContextType.TEAM,
            targetContextId = null,
            ownerId = loginMember.id,
            expiresAt = Instant.now().plusSeconds(3600)
        )
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(session)
        val file = MockMultipartFile("file", "test.png", "image/png", "test content".toByteArray())

        assertThatThrownBy { service.uploadFile(loginMember, sessionId, file) }
            .isInstanceOf(BadRequestException::class.java)
            .hasMessage("common.badRequest")

        assertThat(fakeFileSpy.writtenFiles).isEmpty()
        assertThat(attachmentRepository.savedAttachments).isEmpty()
        assertThat(Files.exists(pathResolver.resolveTemporaryDirectory(sessionId))).isFalse()
    }

    @Test
    fun `discardSession still cleans up an existing TEAM session`() {
        val sessionId = UUID.randomUUID()
        val session = AttachmentUploadSession(
            contextType = AttachmentContextType.TEAM,
            targetContextId = null,
            ownerId = loginMember.id,
            expiresAt = clock.instant().plusSeconds(3600)
        )
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(session)
        val tempDir = pathResolver.resolveTemporaryDirectory(sessionId)
        Files.createDirectories(tempDir)
        val attachment = Attachment(
            contextType = AttachmentContextType.TEAM,
            contextId = null,
            uploadSessionId = sessionId,
            originalFilename = "file1.txt",
            storedFilename = "stored1.txt",
            contentType = "text/plain",
            size = 100,
            storagePath = tempDir.toString(),
            orderIndex = 0,
            createdBy = loginMember.id
        )
        attachmentRepository.save(attachment)

        service.discardSession(loginMember, sessionId)

        assertThat(attachmentRepository.findAllByUploadSessionId(sessionId)).isEmpty()
        assertThat(Files.exists(tempDir)).isFalse()
        org.mockito.kotlin.verify(sessionService).deleteSession(sessionId)
    }

    @Test
    fun `discardSession should delete all session attachments and temporary directory`() {
        val sessionId = UUID.randomUUID()
        val session = AttachmentUploadSession(
            contextType = AttachmentContextType.SCHEDULE,
            targetContextId = null,
            ownerId = loginMember.id,
            expiresAt = clock.instant().plusSeconds(3600)
        )
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(session)

        val tempDir = pathResolver.resolveTemporaryDirectory(sessionId)
        Files.createDirectories(tempDir)

        val attachment1 = Attachment(
            contextType = AttachmentContextType.SCHEDULE,
            contextId = null,
            uploadSessionId = sessionId,
            originalFilename = "file1.txt",
            storedFilename = "stored1.txt",
            contentType = "text/plain",
            size = 100,
            storagePath = tempDir.toString(),
            orderIndex = 0,
            createdBy = loginMember.id
        )
        val attachment2 = Attachment(
            contextType = AttachmentContextType.SCHEDULE,
            contextId = null,
            uploadSessionId = sessionId,
            originalFilename = "file2.png",
            storedFilename = "stored2.png",
            contentType = "image/png",
            size = 200,
            storagePath = tempDir.toString(),
            orderIndex = 1,
            createdBy = loginMember.id,
            thumbnailStatus = ThumbnailStatus.COMPLETED,
            thumbnailFilename = "thumb2.png",
            thumbnailContentType = "image/png"
        )

        Files.write(tempDir.resolve("stored1.txt"), "content1".toByteArray())
        Files.write(tempDir.resolve("stored2.png"), "content2".toByteArray())
        Files.write(tempDir.resolve("thumb2.png"), "thumbnail2".toByteArray())

        attachmentRepository.save(attachment1)
        attachmentRepository.save(attachment2)

        assertThat(Files.exists(tempDir)).isTrue()
        assertThat(attachmentRepository.count()).isEqualTo(2)

        service.discardSession(loginMember, sessionId)

        assertThat(attachmentRepository.count()).isEqualTo(0)
        assertThat(Files.exists(tempDir)).isFalse()
        org.mockito.kotlin.verify(sessionService).deleteSession(sessionId)
    }

    @Test
    fun `findById requires login for session attachment`() {
        val sessionId = UUID.randomUUID()
        val session = AttachmentUploadSession(
            contextType = AttachmentContextType.SCHEDULE,
            targetContextId = null,
            ownerId = loginMember.id,
            expiresAt = clock.instant().plusSeconds(3600)
        )
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(session)
        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = sessionId,
                originalFilename = "session.txt",
                storedFilename = "session.txt",
                contentType = "text/plain",
                size = 1,
                storagePath = tempDir.toString(),
                createdBy = loginMember.id
            )
        )

        assertThatThrownBy { service.findById(null, attachment.id) }
            .isInstanceOf(AuthException::class.java)
            .hasMessage("attachment.session.auth.required")
    }

    @Test
    fun `findById returns code-first bad request when session is missing`() {
        val sessionId = UUID.randomUUID()
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(null)
        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = sessionId,
                originalFilename = "session.txt",
                storedFilename = "session.txt",
                contentType = "text/plain",
                size = 1,
                storagePath = tempDir.toString(),
                createdBy = loginMember.id
            )
        )

        assertThatThrownBy { service.findById(loginMember, attachment.id) }
            .isInstanceOf(BadRequestException::class.java)
            .hasMessage("attachment.session.notFound")
    }

    @Test
    fun `deleteAttachment returns code-first bad request when session is missing`() {
        val sessionId = UUID.randomUUID()
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(null)
        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = sessionId,
                originalFilename = "session.txt",
                storedFilename = "session.txt",
                contentType = "text/plain",
                size = 1,
                storagePath = tempDir.toString(),
                createdBy = loginMember.id
            )
        )

        assertThatThrownBy { service.deleteAttachment(loginMember, attachment.id) }
            .isInstanceOf(BadRequestException::class.java)
            .hasMessage("attachment.session.notFound")
    }

    @Test
    fun `finalizeSession returns code-first bad request when target context mismatches`() {
        val sessionId = UUID.randomUUID()
        val session = AttachmentUploadSession(
            contextType = AttachmentContextType.SCHEDULE,
            targetContextId = "expected-context",
            ownerId = loginMember.id,
            expiresAt = clock.instant().plusSeconds(3600)
        )
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(session)

        assertThatThrownBy {
            service.finalizeSession(
                loginMember = loginMember,
                sessionId = sessionId,
                request = FinalizeSessionRequest(
                    contextId = "actual-context",
                    orderedAttachmentIds = emptyList()
                )
            )
        }
            .isInstanceOf(BadRequestException::class.java)
            .hasMessage("attachment.session.contextMismatch")
    }

    @Test
    fun `synchronizeContextAttachments returns code-first bad request when session context mismatches`() {
        val sessionId = UUID.randomUUID()
        val session = AttachmentUploadSession(
            contextType = AttachmentContextType.TODO,
            targetContextId = null,
            ownerId = loginMember.id,
            expiresAt = clock.instant().plusSeconds(3600)
        )
        org.mockito.kotlin.whenever(sessionService.findById(sessionId)).thenReturn(session)

        assertThatThrownBy {
            service.synchronizeContextAttachments(
                loginMember = loginMember,
                contextType = AttachmentContextType.SCHEDULE,
                contextId = UUID.randomUUID().toString(),
                attachmentSessionId = sessionId,
                orderedAttachmentIds = emptyList()
            )
        }
            .isInstanceOf(BadRequestException::class.java)
            .hasMessage("attachment.session.contextMismatch")
    }

    class FakeAttachmentRepository : AttachmentRepository {
        val savedAttachments = mutableListOf<Attachment>()
        val attachments = mutableMapOf<UUID, Attachment>()

        override fun <S : Attachment> save(entity: S): S {
            val attachmentId = entity.id
            val field = Attachment::class.java.superclass.getDeclaredField("id")
            field.isAccessible = true
            attachments[attachmentId] = entity
            savedAttachments.add(entity)
            return entity
        }

        override fun findAllByUploadSessionId(uploadSessionId: UUID): List<Attachment> {
            return attachments.values.filter { it.uploadSessionId == uploadSessionId }
        }

        override fun findAllByContextTypeAndContextIdIn(
            contextType: AttachmentContextType,
            contextIds: Collection<String>
        ): List<Attachment> {
            return attachments.values.filter { it.contextType == contextType && it.contextId in contextIds }
        }

        override fun findContextIdsWithAttachments(
            contextType: AttachmentContextType,
            contextIds: Collection<String>,
        ): List<String> {
            return findAllByContextTypeAndContextIdIn(contextType, contextIds).mapNotNull { it.contextId }.distinct()
        }

        override fun findAllByContextTypeAndContextIdOrderByOrderIndexAsc(
            contextType: AttachmentContextType,
            contextId: String
        ): List<Attachment> {
            return attachments.values
                .filter { it.contextType == contextType && it.contextId == contextId }
                .sortedBy { it.orderIndex }
        }

        override fun findAllByContextTypeAndContextId(
            contextType: AttachmentContextType,
            contextId: String
        ): List<Attachment> {
            return attachments.values.filter { it.contextType == contextType && it.contextId == contextId }
        }

        override fun existsByContextTypeAndContextId(
            contextType: AttachmentContextType,
            contextId: String
        ): Boolean {
            return attachments.values.any { it.contextType == contextType && it.contextId == contextId }
        }

        override fun findById(id: UUID): Optional<Attachment> {
            return Optional.ofNullable(attachments[id])
        }

        override fun <S : Attachment> saveAll(entities: MutableIterable<S>): MutableList<S> {
            val result = mutableListOf<S>()
            entities.forEach { result.add(save(it)) }
            return result
        }

        override fun findAll(): MutableList<Attachment> = attachments.values.toMutableList()
        override fun findAllById(ids: MutableIterable<UUID>): MutableList<Attachment> =
            throw UnsupportedOperationException()

        override fun count(): Long = attachments.size.toLong()
        override fun deleteById(id: UUID) {
            attachments.remove(id)
        }

        override fun delete(entity: Attachment) {
            attachments.remove(entity.id)
        }

        override fun deleteAllById(ids: MutableIterable<UUID>) {
            ids.forEach { attachments.remove(it) }
        }

        override fun deleteAll(entities: MutableIterable<Attachment>) {
            entities.forEach { attachments.remove(it.id) }
        }

        override fun deleteAll() {
            attachments.clear()
        }

        override fun existsById(id: UUID): Boolean = attachments.containsKey(id)
        override fun flush() {}
        override fun <S : Attachment> saveAndFlush(entity: S): S = throw UnsupportedOperationException()
        override fun <S : Attachment> saveAllAndFlush(entities: MutableIterable<S>): MutableList<S> =
            throw UnsupportedOperationException()

        override fun deleteAllInBatch(entities: MutableIterable<Attachment>) = throw UnsupportedOperationException()
        override fun deleteAllByIdInBatch(ids: MutableIterable<UUID>) = throw UnsupportedOperationException()
        override fun deleteAllInBatch() = throw UnsupportedOperationException()
        override fun getOne(id: UUID): Attachment = throw UnsupportedOperationException()
        override fun getById(id: UUID): Attachment = throw UnsupportedOperationException()
        override fun getReferenceById(id: UUID): Attachment = throw UnsupportedOperationException()
        override fun <S : Attachment> findAll(example: org.springframework.data.domain.Example<S>): MutableList<S> =
            throw UnsupportedOperationException()

        override fun <S : Attachment> findAll(
            example: org.springframework.data.domain.Example<S>,
            sort: org.springframework.data.domain.Sort
        ): MutableList<S> = throw UnsupportedOperationException()

        override fun <S : Attachment> findAll(
            example: org.springframework.data.domain.Example<S>,
            pageable: org.springframework.data.domain.Pageable
        ): org.springframework.data.domain.Page<S> = throw UnsupportedOperationException()

        override fun <S : Attachment> count(example: org.springframework.data.domain.Example<S>): Long =
            throw UnsupportedOperationException()

        override fun <S : Attachment> exists(example: org.springframework.data.domain.Example<S>): Boolean =
            throw UnsupportedOperationException()

        override fun <S : Attachment, R : Any?> findBy(
            example: org.springframework.data.domain.Example<S>,
            queryFunction: java.util.function.Function<org.springframework.data.repository.query.FluentQuery.FetchableFluentQuery<S>, R>
        ): R = throw UnsupportedOperationException()

        override fun findAll(sort: org.springframework.data.domain.Sort): MutableList<Attachment> =
            throw UnsupportedOperationException()

        override fun findAll(pageable: org.springframework.data.domain.Pageable): org.springframework.data.domain.Page<Attachment> =
            throw UnsupportedOperationException()

        override fun <S : Attachment> findOne(example: org.springframework.data.domain.Example<S>): Optional<S> =
            throw UnsupportedOperationException()
    }

    class FakeFileSpy {
        val writtenFiles = mutableListOf<Path>()
        var writeFailure: (() -> IOException)? = null
    }

    class TestFileSystemService(private val spy: FakeFileSpy) : FileSystemService() {
        override fun writeFile(file: org.springframework.web.multipart.MultipartFile, targetPath: Path): Path {
            spy.writtenFiles.add(targetPath)
            spy.writeFailure?.invoke()?.let { throw it }
            return super.writeFile(file, targetPath)
        }
    }

    class FakeThumbnailSpy {
        var canGenerateResult = false
        var generateResult = false
        var generateCalls = 0
    }

    class TestThumbnailService(
        private val spy: FakeThumbnailSpy,
        storageProperties: com.tistory.shanepark.dutypark.common.config.StorageProperties,
        attachmentRepository: AttachmentRepository,
        pathResolver: StoragePathResolver,
        fileSystemService: FileSystemService
    ) : ThumbnailService(
        emptyList(),
        storageProperties,
        attachmentRepository,
        pathResolver,
        fileSystemService
    ) {
        override fun canGenerateThumbnail(contentType: String): Boolean {
            return spy.canGenerateResult
        }

        override fun generateThumbnail(sourcePath: Path, targetPath: Path, contentType: String): Boolean {
            spy.generateCalls++
            if (spy.generateResult) {
                Files.write(targetPath, "thumbnail".toByteArray())
            }
            return spy.generateResult
        }
    }
}
