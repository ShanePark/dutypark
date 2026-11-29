package com.tistory.shanepark.dutypark.member.service

import ch.qos.logback.classic.Logger
import ch.qos.logback.classic.spi.ILoggingEvent
import ch.qos.logback.core.read.ListAppender
import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.attachment.domain.entity.Attachment
import com.tistory.shanepark.dutypark.attachment.domain.enums.AttachmentContextType
import com.tistory.shanepark.dutypark.attachment.domain.enums.ThumbnailStatus
import com.tistory.shanepark.dutypark.attachment.repository.AttachmentRepository
import com.tistory.shanepark.dutypark.attachment.service.StoragePathResolver
import com.tistory.shanepark.dutypark.common.exceptions.AuthException
import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.assertThatThrownBy
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import org.slf4j.LoggerFactory
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.mock.web.MockMultipartFile
import org.springframework.test.context.transaction.TestTransaction
import org.springframework.transaction.support.TransactionSynchronizationUtils
import java.nio.file.Files
import java.nio.file.Path
import javax.imageio.ImageIO
import java.awt.image.BufferedImage
import java.io.ByteArrayOutputStream

class ProfilePhotoServiceTest : DutyparkIntegrationTest() {

    @Autowired
    lateinit var profilePhotoService: ProfilePhotoService

    @Autowired
    lateinit var storagePathResolver: StoragePathResolver

    @Autowired
    lateinit var attachmentRepository: AttachmentRepository

    private val createdDirectories = mutableListOf<Path>()

    @AfterEach
    fun cleanup() {
        createdDirectories.forEach { dir ->
            if (Files.exists(dir)) {
                Files.walk(dir)
                    .sorted(Comparator.reverseOrder())
                    .forEach { Files.deleteIfExists(it) }
            }
        }
        createdDirectories.clear()
    }

    @Test
    fun `getProfilePhotoPath returns original path when thumbnail is false`() {
        val member = TestData.member
        member.profilePhotoPath = "PROFILE/${member.id}/test-photo.png"
        memberRepository.save(member)

        val result = profilePhotoService.getProfilePhotoPath(member.id!!, thumbnail = false)

        assertThat(result).isNotNull
        assertThat(result.toString()).contains("PROFILE/${member.id}/test-photo.png")
        assertThat(result.toString()).doesNotContain("_thumb")
    }

    @Test
    fun `getProfilePhotoPath returns thumbnail path when thumbnail is true`() {
        val member = TestData.member
        member.profilePhotoPath = "PROFILE/${member.id}/test-photo.png"
        memberRepository.save(member)

        val result = profilePhotoService.getProfilePhotoPath(member.id!!, thumbnail = true)

        assertThat(result).isNotNull
        assertThat(result.toString()).contains("PROFILE/${member.id}/test-photo_thumb.png")
    }

    @Test
    fun `getProfilePhotoPath uses the matching legacy thumbnail when the current thumbnail is missing`() {
        val member = TestData.member
        val storedFilename = "legacy-photo.jpg"
        val thumbnailFilename = "thumb-legacy-photo.png"
        val profileDir = storagePathResolver.getStorageRoot().resolve("PROFILE/${member.id}")
        createdDirectories.add(profileDir)
        Files.createDirectories(profileDir)
        Files.writeString(profileDir.resolve(storedFilename), "legacy original")
        Files.writeString(profileDir.resolve(thumbnailFilename), "legacy thumbnail")

        member.profilePhotoPath = "PROFILE/${member.id}/$storedFilename"
        memberRepository.save(member)

        val attachment = Attachment(
            contextType = AttachmentContextType.PROFILE,
            contextId = member.id.toString(),
            uploadSessionId = null,
            originalFilename = "profile.jpg",
            storedFilename = storedFilename,
            contentType = "image/jpeg",
            size = 16,
            storagePath = profileDir.toString(),
            createdBy = member.id!!,
        ).also {
            it.thumbnailFilename = thumbnailFilename
            it.thumbnailContentType = "image/png"
            it.thumbnailStatus = ThumbnailStatus.COMPLETED
        }
        attachmentRepository.save(attachment)
        em.flush()
        em.clear()

        val result = profilePhotoService.getProfilePhotoPath(member.id!!, thumbnail = true)

        assertThat(result).isEqualTo(profileDir.resolve(thumbnailFilename))
    }

    @Test
    fun `getProfilePhotoPath uses legacy attachment paths when profile path is null`() {
        val member = TestData.member
        val storedFilename = "legacy-photo.jpg"
        val thumbnailFilename = "thumb-legacy-photo.png"
        val profileDir = storagePathResolver.getStorageRoot().resolve("PROFILE/${member.id}")
        createdDirectories.add(profileDir)
        Files.createDirectories(profileDir)
        Files.writeString(profileDir.resolve(storedFilename), "legacy original")
        Files.writeString(profileDir.resolve(thumbnailFilename), "legacy thumbnail")

        member.profilePhotoPath = null
        memberRepository.save(member)

        val attachment = Attachment(
            contextType = AttachmentContextType.PROFILE,
            contextId = member.id.toString(),
            uploadSessionId = null,
            originalFilename = "profile.jpg",
            storedFilename = storedFilename,
            contentType = "image/jpeg",
            size = 16,
            storagePath = profileDir.toString(),
            createdBy = member.id!!,
        ).also {
            it.thumbnailFilename = thumbnailFilename
            it.thumbnailContentType = "image/png"
            it.thumbnailStatus = ThumbnailStatus.COMPLETED
        }
        attachmentRepository.save(attachment)
        em.flush()
        em.clear()

        assertThat(profilePhotoService.getProfilePhotoPath(member.id!!, thumbnail = false))
            .isEqualTo(profileDir.resolve(storedFilename))
        assertThat(profilePhotoService.getProfilePhotoPath(member.id!!, thumbnail = true))
            .isEqualTo(profileDir.resolve(thumbnailFilename))
    }

    @Test
    fun `getProfilePhotoPath does not substitute original for a legacy attachment without thumbnail`() {
        val member = TestData.member
        val storedFilename = "legacy-photo.jpg"
        val profileDir = storagePathResolver.getStorageRoot().resolve("PROFILE/${member.id}")
        createdDirectories.add(profileDir)
        Files.createDirectories(profileDir)
        Files.writeString(profileDir.resolve(storedFilename), "legacy original")

        member.profilePhotoPath = null
        memberRepository.save(member)
        attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.PROFILE,
                contextId = member.id.toString(),
                uploadSessionId = null,
                originalFilename = "profile.jpg",
                storedFilename = storedFilename,
                contentType = "image/jpeg",
                size = 16,
                storagePath = profileDir.toString(),
                createdBy = member.id!!,
            )
        )
        em.flush()
        em.clear()

        assertThat(profilePhotoService.getProfilePhotoPath(member.id!!, thumbnail = false))
            .isEqualTo(profileDir.resolve(storedFilename))
        assertThat(profilePhotoService.getProfilePhotoPath(member.id!!, thumbnail = true)).isNull()
    }

    @Test
    fun `getProfilePhotoPath returns null when no profile photo exists`() {
        val member = TestData.member
        member.profilePhotoPath = null
        memberRepository.save(member)

        val result = profilePhotoService.getProfilePhotoPath(member.id!!)

        assertThat(result).isNull()
    }

    @Test
    fun `deleteProfilePhoto removes legacy attachment and prevents it from being served`() {
        val member = TestData.member
        val storedFilename = "legacy-photo.jpg"
        val thumbnailFilename = "thumb-legacy-photo.png"
        val profileDir = storagePathResolver.getStorageRoot().resolve("PROFILE/${member.id}")
        createdDirectories.add(profileDir)
        Files.createDirectories(profileDir)
        val originalPath = profileDir.resolve(storedFilename)
        val thumbnailPath = profileDir.resolve(thumbnailFilename)
        Files.writeString(originalPath, "legacy original")
        Files.writeString(thumbnailPath, "legacy thumbnail")

        member.profilePhotoPath = null
        memberRepository.save(member)
        val attachment = Attachment(
            contextType = AttachmentContextType.PROFILE,
            contextId = member.id.toString(),
            uploadSessionId = null,
            originalFilename = "profile.jpg",
            storedFilename = storedFilename,
            contentType = "image/jpeg",
            size = 16,
            storagePath = profileDir.toString(),
            createdBy = member.id!!,
        ).also {
            it.thumbnailFilename = thumbnailFilename
            it.thumbnailContentType = "image/png"
            it.thumbnailStatus = ThumbnailStatus.COMPLETED
        }
        attachmentRepository.save(attachment)
        em.flush()
        em.clear()

        val loginMember = loginMember(member)

        profilePhotoService.deleteProfilePhoto(loginMember)
        em.flush()
        em.clear()

        assertThat(
            attachmentRepository.findAllByContextTypeAndContextId(
                AttachmentContextType.PROFILE,
                member.id.toString(),
            )
        ).isEmpty()
        assertThat(Files.exists(originalPath)).isFalse()
        assertThat(Files.exists(thumbnailPath)).isFalse()
        assertThat(profilePhotoService.getProfilePhotoPath(member.id!!)).isNull()
        assertThat(profilePhotoService.getProfilePhotoPath(member.id!!, thumbnail = true)).isNull()
    }

    @Test
    fun `file deletion failure logs safe diagnostics and still deletes profile photo`() {
        val member = TestData.member
        val relativePath = "PROFILE/${member.id}/undeletable.png"
        val nonEmptyDirectory = storagePathResolver.getStorageRoot().resolve(relativePath)
        createdDirectories.add(nonEmptyDirectory.parent)
        Files.createDirectories(nonEmptyDirectory)
        Files.writeString(nonEmptyDirectory.resolve("keep.txt"), "keep")
        member.profilePhotoPath = relativePath
        memberRepository.save(member)
        em.flush()

        val logger = LoggerFactory.getLogger(ProfilePhotoService::class.java) as Logger
        val appender = ListAppender<ILoggingEvent>().apply { start() }
        logger.addAppender(appender)

        try {
            profilePhotoService.deleteProfilePhoto(loginMember(member))
        } finally {
            logger.detachAppender(appender)
        }

        em.flush()
        em.clear()
        val updatedMember = memberRepository.findById(member.id!!).orElseThrow()
        assertThat(updatedMember.profilePhotoPath).isNull()
        assertThat(updatedMember.profilePhotoVersion).isEqualTo(1)
        assertThat(Files.exists(nonEmptyDirectory.resolve("keep.txt"))).isTrue
        assertThat(appender.list).hasSize(1)
        val event = appender.list.single()
        assertThat(event.formattedMessage)
            .contains(
                "\"actor\":{\"id\":${member.id},\"name\":\"${member.name}\"}",
                "\"operation\":\"delete_profile_photo_file\"",
                "\"relativePath\":\"$relativePath\"",
                "\"exceptionType\":\"java.nio.file.DirectoryNotEmptyException\"",
                "\"stackFrames\":[",
            )
            .doesNotContain("\"message\":")
        assertThat(event.throwableProxy).isNull()
    }

    @Test
    fun `getProfilePhotoPath returns null when member does not exist`() {
        val result = profilePhotoService.getProfilePhotoPath(999999L)

        assertThat(result).isNull()
    }

    @Test
    fun `setProfilePhoto saves photo and generates thumbnail`() {
        val member = TestData.member
        member.profilePhotoPath = null
        memberRepository.save(member)
        em.flush()
        em.clear()

        val imageBytes = createTestPngImage()
        val file = MockMultipartFile(
            "file",
            "test-profile.png",
            "image/png",
            imageBytes
        )
        val loginMember = loginMember(member)

        // Track the directory for cleanup
        val profileDir = storagePathResolver.getStorageRoot().resolve("PROFILE/${member.id}")
        createdDirectories.add(profileDir)

        profilePhotoService.setProfilePhoto(loginMember, file)
        em.flush()
        em.clear()

        val updatedMember = memberRepository.findById(member.id!!).orElseThrow()
        assertThat(updatedMember.profilePhotoPath).isNotNull
        assertThat(updatedMember.profilePhotoPath).startsWith("PROFILE/${member.id}/")
        assertThat(updatedMember.profilePhotoPath).endsWith(".png")

        // Verify files exist
        val originalPath = storagePathResolver.getStorageRoot().resolve(updatedMember.profilePhotoPath!!)
        assertThat(Files.exists(originalPath)).isTrue()

        val thumbnailPath = profilePhotoService.getProfilePhotoPath(member.id!!, thumbnail = true)
        assertThat(thumbnailPath).isNotNull
        assertThat(Files.exists(thumbnailPath!!)).isTrue()
    }

    @Test
    fun `setProfilePhoto increments profilePhotoVersion`() {
        val member = TestData.member
        member.profilePhotoPath = null
        member.profilePhotoVersion = 0
        memberRepository.save(member)
        em.flush()
        em.clear()

        val loginMember = loginMember(member)
        val profileDir = storagePathResolver.getStorageRoot().resolve("PROFILE/${member.id}")
        createdDirectories.add(profileDir)

        val imageBytes = createTestPngImage()
        val file = MockMultipartFile("file", "test.png", "image/png", imageBytes)
        profilePhotoService.setProfilePhoto(loginMember, file)
        em.flush()
        em.clear()

        val updatedMember = memberRepository.findById(member.id!!).orElseThrow()
        assertThat(updatedMember.profilePhotoVersion).isEqualTo(1)
    }

    @Test
    fun `setProfilePhoto increments version on each upload`() {
        val member = TestData.member
        member.profilePhotoPath = null
        member.profilePhotoVersion = 5
        memberRepository.save(member)
        em.flush()
        em.clear()

        val loginMember = loginMember(member)
        val profileDir = storagePathResolver.getStorageRoot().resolve("PROFILE/${member.id}")
        createdDirectories.add(profileDir)

        // When - First upload
        val firstImage = createTestPngImage()
        val firstFile = MockMultipartFile("file", "first.png", "image/png", firstImage)
        profilePhotoService.setProfilePhoto(loginMember, firstFile)
        em.flush()
        em.clear()

        var updatedMember = memberRepository.findById(member.id!!).orElseThrow()
        assertThat(updatedMember.profilePhotoVersion).isEqualTo(6)

        // When - Second upload
        val secondImage = createTestPngImage()
        val secondFile = MockMultipartFile("file", "second.png", "image/png", secondImage)
        profilePhotoService.setProfilePhoto(loginMember, secondFile)
        em.flush()
        em.clear()

        updatedMember = memberRepository.findById(member.id!!).orElseThrow()
        assertThat(updatedMember.profilePhotoVersion).isEqualTo(7)
    }

    @Test
    fun `setProfilePhoto replaces existing photo`() {
        val member = TestData.member
        member.profilePhotoPath = null
        memberRepository.save(member)
        em.flush()
        em.clear()

        val loginMember = loginMember(member)
        val profileDir = storagePathResolver.getStorageRoot().resolve("PROFILE/${member.id}")
        createdDirectories.add(profileDir)

        // Upload first photo
        val firstImage = createTestPngImage()
        val firstFile = MockMultipartFile("file", "first.png", "image/png", firstImage)
        profilePhotoService.setProfilePhoto(loginMember, firstFile)
        em.flush()
        em.clear()

        val firstMember = memberRepository.findById(member.id!!).orElseThrow()
        val firstPhotoPath = firstMember.profilePhotoPath!!
        val firstOriginalPath = storagePathResolver.getStorageRoot().resolve(firstPhotoPath)

        // When - Upload second photo
        val secondImage = createTestPngImage()
        val secondFile = MockMultipartFile("file", "second.png", "image/png", secondImage)
        profilePhotoService.setProfilePhoto(loginMember, secondFile)
        em.flush()
        em.clear()

        val updatedMember = memberRepository.findById(member.id!!).orElseThrow()
        assertThat(updatedMember.profilePhotoPath).isNotNull
        assertThat(updatedMember.profilePhotoPath).isNotEqualTo(firstPhotoPath)

        // Old files should be deleted
        assertThat(Files.exists(firstOriginalPath)).isFalse()

        // New files should exist
        val newOriginalPath = storagePathResolver.getStorageRoot().resolve(updatedMember.profilePhotoPath!!)
        assertThat(Files.exists(newOriginalPath)).isTrue()
    }

    @Test
    fun `deleteProfilePhoto removes photo and files`() {
        val member = TestData.member
        member.profilePhotoPath = null
        memberRepository.save(member)
        em.flush()
        em.clear()

        val loginMember = loginMember(member)
        val profileDir = storagePathResolver.getStorageRoot().resolve("PROFILE/${member.id}")
        createdDirectories.add(profileDir)

        // Upload photo first
        val imageBytes = createTestPngImage()
        val file = MockMultipartFile("file", "test.png", "image/png", imageBytes)
        profilePhotoService.setProfilePhoto(loginMember, file)
        em.flush()
        em.clear()

        val memberWithPhoto = memberRepository.findById(member.id!!).orElseThrow()
        val photoPath = memberWithPhoto.profilePhotoPath!!
        val originalPath = storagePathResolver.getStorageRoot().resolve(photoPath)
        assertThat(Files.exists(originalPath)).isTrue()

        profilePhotoService.deleteProfilePhoto(loginMember)
        em.flush()
        em.clear()

        val updatedMember = memberRepository.findById(member.id!!).orElseThrow()
        assertThat(updatedMember.profilePhotoPath).isNull()
        assertThat(Files.exists(originalPath)).isFalse()
    }

    @Test
    fun `deleteProfilePhoto increments profilePhotoVersion`() {
        val member = TestData.member
        member.profilePhotoPath = null
        member.profilePhotoVersion = 0
        memberRepository.save(member)
        em.flush()
        em.clear()

        val loginMember = loginMember(member)
        val profileDir = storagePathResolver.getStorageRoot().resolve("PROFILE/${member.id}")
        createdDirectories.add(profileDir)

        // Upload photo first (version becomes 1)
        val imageBytes = createTestPngImage()
        val file = MockMultipartFile("file", "test.png", "image/png", imageBytes)
        profilePhotoService.setProfilePhoto(loginMember, file)
        em.flush()
        em.clear()

        val memberWithPhoto = memberRepository.findById(member.id!!).orElseThrow()
        assertThat(memberWithPhoto.profilePhotoVersion).isEqualTo(1)

        // When - delete photo (version becomes 2)
        profilePhotoService.deleteProfilePhoto(loginMember)
        em.flush()
        em.clear()

        val updatedMember = memberRepository.findById(member.id!!).orElseThrow()
        assertThat(updatedMember.profilePhotoPath).isNull()
        assertThat(updatedMember.profilePhotoVersion).isEqualTo(2)
    }

    @Test
    fun `setProfilePhoto rejects non-image files`() {
        val member = TestData.member
        memberRepository.save(member)
        val loginMember = loginMember(member)

        val file = MockMultipartFile(
            "file",
            "document.pdf",
            "application/pdf",
            "fake pdf content".toByteArray()
        )

        assertThatThrownBy {
            profilePhotoService.setProfilePhoto(loginMember, file)
        }.isInstanceOf(IllegalArgumentException::class.java)
            .hasMessageContaining("image")
    }

    @Test
    fun `removeProfilePhotoByAdmin keeps legacy profile files when the transaction rolls back`() {
        val member = TestData.member
        val legacy = createLegacyProfilePhoto(member.id!!)

        profilePhotoService.removeProfilePhotoByAdmin(
            memberRepository.findById(member.id!!).orElseThrow(),
            loginMember(member),
        )
        em.flush()

        assertThat(attachmentRepository.findById(legacy.attachmentId)).isEmpty
        assertThat(legacy.original).exists()
        assertThat(legacy.thumbnail).exists()

        TestTransaction.flagForRollback()
        TestTransaction.end()

        assertThat(legacy.original).exists()
        assertThat(legacy.thumbnail).exists()
    }

    @Test
    fun `removeProfilePhotoByAdmin deletes legacy profile files after commit`() {
        val member = TestData.member
        val legacy = createLegacyProfilePhoto(member.id!!)

        profilePhotoService.removeProfilePhotoByAdmin(
            memberRepository.findById(member.id!!).orElseThrow(),
            loginMember(member),
        )
        em.flush()

        TransactionSynchronizationUtils.triggerAfterCommit()

        assertThat(legacy.original).doesNotExist()
        assertThat(legacy.thumbnail).doesNotExist()
    }

    private data class LegacyProfilePhoto(val attachmentId: java.util.UUID, val original: Path, val thumbnail: Path)

    private fun createLegacyProfilePhoto(memberId: Long): LegacyProfilePhoto {
        val storedFilename = "legacy-photo.jpg"
        val thumbnailFilename = "thumb-legacy-photo.png"
        val profileDir = storagePathResolver.getStorageRoot().resolve("PROFILE/$memberId")
        createdDirectories.add(profileDir)
        Files.createDirectories(profileDir)
        val original = Files.writeString(profileDir.resolve(storedFilename), "legacy original")
        val thumbnail = Files.writeString(profileDir.resolve(thumbnailFilename), "legacy thumbnail")

        val attachment = attachmentRepository.save(
            Attachment(
                contextType = AttachmentContextType.PROFILE,
                contextId = memberId.toString(),
                uploadSessionId = null,
                originalFilename = "profile.jpg",
                storedFilename = storedFilename,
                contentType = "image/jpeg",
                size = 16,
                storagePath = profileDir.toString(),
                createdBy = memberId,
            ).also {
                it.thumbnailFilename = thumbnailFilename
                it.thumbnailContentType = "image/png"
                it.thumbnailStatus = ThumbnailStatus.COMPLETED
            }
        )
        em.flush()
        em.clear()
        return LegacyProfilePhoto(attachment.id, original, thumbnail)
    }

    private fun createTestPngImage(): ByteArray {
        val image = BufferedImage(100, 100, BufferedImage.TYPE_INT_ARGB)
        val graphics = image.createGraphics()
        graphics.fillRect(0, 0, 100, 100)
        graphics.dispose()

        val outputStream = ByteArrayOutputStream()
        ImageIO.write(image, "png", outputStream)
        return outputStream.toByteArray()
    }
}
