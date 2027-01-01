package com.tistory.shanepark.dutypark.attachment.controller

import com.tistory.shanepark.dutypark.RestDocsTest
import com.tistory.shanepark.dutypark.attachment.domain.entity.Attachment
import com.tistory.shanepark.dutypark.attachment.domain.entity.AttachmentUploadSession
import com.tistory.shanepark.dutypark.attachment.domain.enums.AttachmentContextType
import com.tistory.shanepark.dutypark.attachment.dto.ReorderAttachmentsRequest
import com.tistory.shanepark.dutypark.attachment.repository.AttachmentRepository
import com.tistory.shanepark.dutypark.attachment.repository.AttachmentUploadSessionRepository
import com.tistory.shanepark.dutypark.attachment.service.StoragePathResolver
import com.tistory.shanepark.dutypark.schedule.domain.entity.Schedule
import com.tistory.shanepark.dutypark.schedule.repository.ScheduleRepository
import org.assertj.core.api.Assertions.assertThat
import org.hamcrest.Matchers
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource
import org.junit.jupiter.params.provider.NullSource
import org.junit.jupiter.params.provider.ValueSource
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.http.ContentDisposition
import org.springframework.http.HttpHeaders
import org.springframework.http.MediaType
import org.springframework.mock.web.MockMultipartFile
import org.springframework.restdocs.mockmvc.MockMvcRestDocumentation.document
import org.springframework.restdocs.payload.JsonFieldType
import org.springframework.restdocs.payload.PayloadDocumentation.fieldWithPath
import org.springframework.restdocs.payload.PayloadDocumentation.responseFields
import org.springframework.restdocs.request.RequestDocumentation.parameterWithName
import org.springframework.restdocs.request.RequestDocumentation.pathParameters
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.multipart
import org.springframework.test.web.servlet.result.MockMvcResultHandlers
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.content
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.status
import org.springframework.restdocs.mockmvc.RestDocumentationRequestBuilders.*
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.header
import java.nio.file.Files
import java.time.Clock
import java.time.LocalDateTime
import java.util.*

class AttachmentControllerEdgeCaseTest : RestDocsTest() {

    private val fixedDateTime = LocalDateTime.of(2025, 1, 15, 12, 0, 0)

    @Autowired
    lateinit var attachmentRepository: AttachmentRepository

    @Autowired
    lateinit var sessionRepository: AttachmentUploadSessionRepository

    @Autowired
    lateinit var scheduleRepository: ScheduleRepository

    @Autowired
    lateinit var pathResolver: StoragePathResolver

    @Autowired
    lateinit var clock: Clock

    @AfterEach
    fun cleanup() {
        attachmentRepository.deleteAll()
        sessionRepository.deleteAll()
        val storageRoot = pathResolver.getStorageRoot()
        if (Files.exists(storageRoot)) {
            Files.walk(storageRoot)
                .sorted(Comparator.reverseOrder())
                .forEach { Files.deleteIfExists(it) }
        }
    }

    @Test
    fun `upload to session owned by another user returns 401`() {
        val member = TestData.member
        val member2 = TestData.member2
        val jwt = getJwt(member)

        val session = sessionRepository.save(
            AttachmentUploadSession(
                contextType = AttachmentContextType.SCHEDULE,
                targetContextId = null,
                ownerId = member2.id!!,
                expiresAt = clock.instant().plusSeconds(86400)
            )
        )

        val file = MockMultipartFile(
            "file",
            "test.txt",
            "text/plain",
            "Hello World".toByteArray()
        )

        mockMvc.perform(
            multipart("/api/attachments")
                .file(file)
                .param("sessionId", session.id.toString())
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("attachment.session.forbidden"))
            .andDo(MockMvcResultHandlers.print())
    }

    @Test
    fun `upload with special characters in filename`() {
        val member = TestData.member
        val jwt = getJwt(member)

        val session = sessionRepository.save(
            AttachmentUploadSession(
                contextType = AttachmentContextType.SCHEDULE,
                targetContextId = null,
                ownerId = member.id!!,
                expiresAt = clock.instant().plusSeconds(86400)
            )
        )

        val specialFilename = "테스트 파일 (1) [중요].txt"
        val file = MockMultipartFile(
            "file",
            specialFilename,
            "text/plain",
            "Content with special chars".toByteArray()
        )

        mockMvc.perform(
            multipart("/api/attachments")
                .file(file)
                .param("sessionId", session.id.toString())
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andDo(MockMvcResultHandlers.print())
    }


    @Test
    fun `delete attachment owned by another user returns 401`() {
        val member = TestData.member
        val member2 = TestData.member2
        val jwt = getJwt(member)

        val session = sessionRepository.save(
            AttachmentUploadSession(
                contextType = AttachmentContextType.SCHEDULE,
                targetContextId = null,
                ownerId = member2.id!!,
                expiresAt = clock.instant().plusSeconds(86400)
            )
        )

        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = session.id,
                originalFilename = "test.txt",
                storedFilename = "uuid.txt",
                contentType = "text/plain",
                size = 100,
                storagePath = "/tmp/test",
                createdBy = member2.id!!,
                orderIndex = 0
            )
        )

        mockMvc.perform(
            delete("/api/attachments/{id}", attachment.id)
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("attachment.session.forbidden"))
            .andDo(MockMvcResultHandlers.print())
    }

    @Test
    fun `download session attachment without login returns code-first unauthorized`() {
        val session = sessionRepository.save(
            AttachmentUploadSession(
                contextType = AttachmentContextType.SCHEDULE,
                targetContextId = null,
                ownerId = TestData.member.id!!,
                expiresAt = clock.instant().plusSeconds(86400)
            )
        )

        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = session.id,
                originalFilename = "session.txt",
                storedFilename = "session.txt",
                contentType = "text/plain",
                size = 100,
                storagePath = pathResolver.resolveTemporaryDirectory(session.id).toString(),
                createdBy = TestData.member.id!!,
                orderIndex = 0
            )
        )

        mockMvc.perform(
            get("/api/attachments/{id}/download", attachment.id)
        ).andExpect(status().isUnauthorized)
            .andExpect(jsonPath("$.code").value("attachment.session.auth.required"))
            .andDo(
                document(
                    "attachments/download-session-unauthorized",
                    pathParameters(
                        parameterWithName("id").description("Session attachment ID to download")
                    ),
                    responseFields(*errorResponseFields("Error code (`attachment.session.auth.required`)"))
                )
            )
    }

    @Test
    fun `download session attachment returns code-first bad request when session row is missing`() {
        val missingSessionId = UUID.randomUUID()
        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = missingSessionId,
                originalFilename = "missing-session.txt",
                storedFilename = "missing-session.txt",
                contentType = "text/plain",
                size = 100,
                storagePath = pathResolver.resolveTemporaryDirectory(missingSessionId).toString(),
                createdBy = TestData.member.id!!,
                orderIndex = 0
            )
        )

        mockMvc.perform(
            get("/api/attachments/{id}/download", attachment.id)
                .header(HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.member)}")
        ).andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("attachment.session.notFound"))
            .andDo(
                document(
                    "attachments/download-session-missing-session",
                    pathParameters(
                        parameterWithName("id").description("Session attachment ID to download")
                    ),
                    responseFields(*errorResponseFields("Error code (`attachment.session.notFound`)"))
                )
            )
    }

    @Test
    fun `delete session attachment returns code-first bad request when session row is missing`() {
        val missingSessionId = UUID.randomUUID()
        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = missingSessionId,
                originalFilename = "missing-session.txt",
                storedFilename = "missing-session.txt",
                contentType = "text/plain",
                size = 100,
                storagePath = pathResolver.resolveTemporaryDirectory(missingSessionId).toString(),
                createdBy = TestData.member.id!!,
                orderIndex = 0
            )
        )

        mockMvc.perform(
            delete("/api/attachments/{id}", attachment.id)
                .header(HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.member)}")
        ).andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("attachment.session.notFound"))
            .andDo(
                document(
                    "attachments/delete-session-missing-session",
                    pathParameters(
                        parameterWithName("id").description("Session attachment ID to delete")
                    ),
                    responseFields(*errorResponseFields("Error code (`attachment.session.notFound`)"))
                )
            )
    }

    @Test
    fun `reorder with empty attachment list succeeds`() {
        val member = TestData.member
        val jwt = getJwt(member)

        val schedule = scheduleRepository.save(
            Schedule(
                member = member,
                content = "Test schedule",
                startDateTime = fixedDateTime,
                endDateTime = fixedDateTime.plusHours(1)
            )
        )

        val request = ReorderAttachmentsRequest(
            contextType = AttachmentContextType.SCHEDULE,
            contextId = schedule.id.toString(),
            orderedAttachmentIds = emptyList()
        )
        val json = objectMapper.writeValueAsString(request)

        mockMvc.perform(
            post("/api/attachments/reorder")
                .accept("application/json")
                .contentType("application/json")
                .content(json)
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andDo(MockMvcResultHandlers.print())

        assertThat(attachmentRepository.findAll()).isEmpty()
    }

    @Test
    fun `list attachments for non-existent context returns empty list`() {
        val member = TestData.member
        val jwt = getJwt(member)

        mockMvc.perform(
            get("/api/attachments")
                .param("contextType", "SCHEDULE")
                .param("contextId", UUID.randomUUID().toString())
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andExpect(content().json("[]"))
            .andDo(MockMvcResultHandlers.print())
    }

    @Test
    fun `list attachments without required parameters returns bad request code`() {
        mockMvc.perform(get("/api/attachments"))
            .andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.status").value(400))
            .andExpect(jsonPath("$.code").value("common.badRequest"))
    }

    @Test
    fun `upload without a file part returns bad request code`() {
        mockMvc.perform(
            multipart("/api/attachments")
                .param("sessionId", UUID.randomUUID().toString())
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.member)}")
        ).andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.status").value(400))
            .andExpect(jsonPath("$.code").value("common.badRequest"))
    }

    @Test
    fun `upload that is not multipart returns bad request code`() {
        mockMvc.perform(
            post("/api/attachments")
                .param("sessionId", UUID.randomUUID().toString())
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.member)}")
        ).andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.status").value(400))
            .andExpect(jsonPath("$.code").value("common.badRequest"))
    }

    @Test
    fun `download attachment with filename containing newlines is sanitized`() {
        val member = TestData.member
        val jwt = getJwt(member)

        val session = sessionRepository.save(
            AttachmentUploadSession(
                contextType = AttachmentContextType.SCHEDULE,
                targetContextId = null,
                ownerId = member.id!!,
                expiresAt = clock.instant().plusSeconds(86400)
            )
        )

        val maliciousFilename = "test\r\nContent-Type: text/html\r\n\r\n<script>alert('xss')</script>.txt"
        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = session.id,
                originalFilename = maliciousFilename,
                storedFilename = "safe-uuid.txt",
                contentType = "text/plain",
                size = 100,
                storagePath = pathResolver.resolveTemporaryDirectory(session.id).toString(),
                createdBy = member.id!!,
                orderIndex = 0
            )
        )

        val tempDir = pathResolver.resolveTemporaryDirectory(session.id)
        Files.createDirectories(tempDir)
        Files.write(tempDir.resolve("safe-uuid.txt"), "safe content".toByteArray())

        mockMvc.perform(
            get("/api/attachments/{id}/download", attachment.id)
                .header(org.springframework.http.HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andExpect(header().string(HttpHeaders.CONTENT_DISPOSITION, Matchers.not(Matchers.containsString("\r"))))
            .andExpect(header().string(HttpHeaders.CONTENT_DISPOSITION, Matchers.not(Matchers.containsString("\n"))))
            .andDo(MockMvcResultHandlers.print())
    }

    @Test
    fun `download returns 404 when file is missing`() {
        val member = TestData.member
        val jwt = getJwt(member)

        val session = sessionRepository.save(
            AttachmentUploadSession(
                contextType = AttachmentContextType.SCHEDULE,
                targetContextId = null,
                ownerId = member.id!!,
                expiresAt = clock.instant().plusSeconds(86400)
            )
        )

        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = session.id,
                originalFilename = "missing.txt",
                storedFilename = "missing.txt",
                contentType = "text/plain",
                size = 100,
                storagePath = pathResolver.resolveTemporaryDirectory(session.id).toString(),
                createdBy = member.id!!,
                orderIndex = 0
            )
        )

        mockMvc.perform(
            get("/api/attachments/{id}/download", attachment.id)
                .header(HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isNotFound)
    }

    @Test
    fun `download forces attachment disposition even when inline is requested`() {
        val member = TestData.member
        val jwt = getJwt(member)

        val session = sessionRepository.save(
            AttachmentUploadSession(
                contextType = AttachmentContextType.SCHEDULE,
                targetContextId = null,
                ownerId = member.id!!,
                expiresAt = clock.instant().plusSeconds(86400)
            )
        )

        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = session.id,
                originalFilename = "inline.txt",
                storedFilename = "inline.txt",
                contentType = "text/plain",
                size = 100,
                storagePath = pathResolver.resolveTemporaryDirectory(session.id).toString(),
                createdBy = member.id!!,
                orderIndex = 0
            )
        )

        val tempDir = pathResolver.resolveTemporaryDirectory(session.id)
        Files.createDirectories(tempDir)
        Files.write(tempDir.resolve("inline.txt"), "content".toByteArray())

        mockMvc.perform(
            get("/api/attachments/{id}/download", attachment.id)
                .param("inline", "true")
                .header(HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andExpect(header().string(HttpHeaders.CONTENT_DISPOSITION, org.hamcrest.Matchers.startsWith("attachment;")))
            .andDo(MockMvcResultHandlers.print())
    }

    @Test
    fun `download encodes unicode filename in content disposition`() {
        val member = TestData.member
        val jwt = getJwt(member)
        val session = sessionRepository.save(
            AttachmentUploadSession(
                contextType = AttachmentContextType.SCHEDULE,
                targetContextId = null,
                ownerId = member.id!!,
                expiresAt = clock.instant().plusSeconds(86400)
            )
        )
        val originalFilename = "사용량\u202f현황.png"
        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = session.id,
                originalFilename = originalFilename,
                storedFilename = "usage.png",
                contentType = "image/png",
                size = 4,
                storagePath = pathResolver.resolveTemporaryDirectory(session.id).toString(),
                createdBy = member.id!!,
                orderIndex = 0
            )
        )
        val tempDir = pathResolver.resolveTemporaryDirectory(session.id)
        Files.createDirectories(tempDir)
        Files.write(tempDir.resolve("usage.png"), byteArrayOf(1, 2, 3, 4))

        val response = mockMvc.perform(
            get("/api/attachments/{id}/download", attachment.id)
                .param("inline", "true")
                .header(HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andReturn()
            .response

        val contentDisposition = response.getHeader(HttpHeaders.CONTENT_DISPOSITION)!!
        assertThat(contentDisposition).contains("attachment; filename=\"______.png\"")
        assertThat(contentDisposition).doesNotContain(originalFilename)
        assertThat(contentDisposition.all { it.code < 128 }).isTrue()
        assertThat(ContentDisposition.parse(contentDisposition).filename).isEqualTo(originalFilename)
    }

    @ParameterizedTest
    @NullSource
    @ValueSource(strings = ["image/png", "text/html"])
    fun `generated thumbnail is always served as PNG`(storedContentType: String?) {
        val member = TestData.member
        val jwt = getJwt(member)

        val session = sessionRepository.save(
            AttachmentUploadSession(
                contextType = AttachmentContextType.SCHEDULE,
                targetContextId = null,
                ownerId = member.id!!,
                expiresAt = clock.instant().plusSeconds(86400)
            )
        )

        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = session.id,
                originalFilename = "image.png",
                storedFilename = "image.png",
                contentType = "image/png",
                size = 100,
                storagePath = pathResolver.resolveTemporaryDirectory(session.id).toString(),
                thumbnailFilename = "thumb.png",
                thumbnailContentType = storedContentType,
                createdBy = member.id!!,
                orderIndex = 0
            )
        )

        val tempDir = pathResolver.resolveTemporaryDirectory(session.id)
        Files.createDirectories(tempDir)
        Files.write(tempDir.resolve("thumb.png"), "thumb".toByteArray())

        mockMvc.perform(
            get("/api/attachments/{id}/thumbnail", attachment.id)
                .header(HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andExpect(header().string(HttpHeaders.CONTENT_TYPE, MediaType.IMAGE_PNG_VALUE))
    }

    @Test
    fun `thumbnail returns 404 when generated thumbnail file is missing even if original exists`() {
        val member = TestData.member
        val jwt = getJwt(member)

        val session = sessionRepository.save(
            AttachmentUploadSession(
                contextType = AttachmentContextType.SCHEDULE,
                targetContextId = null,
                ownerId = member.id!!,
                expiresAt = clock.instant().plusSeconds(86400)
            )
        )

        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = session.id,
                originalFilename = "image.png",
                storedFilename = "image.png",
                contentType = "image/png",
                size = 100,
                storagePath = pathResolver.resolveTemporaryDirectory(session.id).toString(),
                thumbnailFilename = "thumb.png",
                thumbnailContentType = "image/png",
                createdBy = member.id!!,
                orderIndex = 0
            )
        )

        val tempDir = pathResolver.resolveTemporaryDirectory(session.id)
        Files.createDirectories(tempDir)
        Files.write(tempDir.resolve("image.png"), "original".toByteArray())

        mockMvc.perform(
            get("/api/attachments/{id}/thumbnail", attachment.id)
                .header(HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isNotFound)
    }

    @Test
    fun `thumbnail returns 404 when original is missing`() {
        val member = TestData.member
        val jwt = getJwt(member)

        val session = sessionRepository.save(
            AttachmentUploadSession(
                contextType = AttachmentContextType.SCHEDULE,
                targetContextId = null,
                ownerId = member.id!!,
                expiresAt = clock.instant().plusSeconds(86400)
            )
        )

        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = session.id,
                originalFilename = "image.png",
                storedFilename = "image.png",
                contentType = "image/png",
                size = 100,
                storagePath = pathResolver.resolveTemporaryDirectory(session.id).toString(),
                thumbnailFilename = null,
                createdBy = member.id!!,
                orderIndex = 0
            )
        )

        mockMvc.perform(
            get("/api/attachments/{id}/thumbnail", attachment.id)
                .header(HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isNotFound)
    }

    @ParameterizedTest
    @CsvSource(
        "payload.html, text/html",
        "payload.svg, image/svg+xml",
        "payload.png, image/png"
    )
    fun `active content originals are downloadable but never served as thumbnails`(
        filename: String,
        contentType: String
    ) {
        val member = TestData.member
        val jwt = getJwt(member)
        val session = sessionRepository.save(
            AttachmentUploadSession(
                contextType = AttachmentContextType.SCHEDULE,
                targetContextId = null,
                ownerId = member.id!!,
                expiresAt = clock.instant().plusSeconds(86400)
            )
        )
        val payload = "<svg xmlns=\"http://www.w3.org/2000/svg\"><script>alert(document.domain)</script></svg>".toByteArray()
        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.SCHEDULE,
                contextId = null,
                uploadSessionId = session.id,
                originalFilename = filename,
                storedFilename = filename,
                contentType = contentType,
                size = payload.size.toLong(),
                storagePath = pathResolver.resolveTemporaryDirectory(session.id).toString(),
                createdBy = member.id!!,
                orderIndex = 0
            )
        )
        val tempDir = pathResolver.resolveTemporaryDirectory(session.id)
        Files.createDirectories(tempDir)
        Files.write(tempDir.resolve(filename), payload)

        mockMvc.perform(
            get("/api/attachments/{id}/download", attachment.id)
                .param("inline", "true")
                .header(HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isOk)
            .andExpect(header().string(HttpHeaders.CONTENT_DISPOSITION, Matchers.startsWith("attachment;")))
            .andExpect(content().bytes(payload))

        mockMvc.perform(
            get("/api/attachments/{id}/thumbnail", attachment.id)
                .header(HttpHeaders.AUTHORIZATION, "Bearer $jwt")
        ).andExpect(status().isNotFound)
    }

    private fun errorResponseFields(codeDescription: String) = arrayOf(
        fieldWithPath("status").type(JsonFieldType.NUMBER).description("HTTP status code"),
        fieldWithPath("code").type(JsonFieldType.STRING).description(codeDescription),
        fieldWithPath("details").type(JsonFieldType.OBJECT).optional().description("Additional error details"),
        fieldWithPath("fieldErrors").type(JsonFieldType.ARRAY).optional().description("Field validation errors")
    )
}
