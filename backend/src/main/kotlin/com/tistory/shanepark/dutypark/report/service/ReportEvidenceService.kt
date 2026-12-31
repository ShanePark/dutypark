package com.tistory.shanepark.dutypark.report.service

import com.tistory.shanepark.dutypark.attachment.service.StoragePathResolver
import com.tistory.shanepark.dutypark.common.config.logger
import com.tistory.shanepark.dutypark.common.logging.auditContext
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.service.ProfilePhotoService
import com.tistory.shanepark.dutypark.report.domain.entity.ContentReport
import org.springframework.stereotype.Service
import org.springframework.transaction.support.TransactionSynchronization
import org.springframework.transaction.support.TransactionSynchronizationManager
import org.springframework.util.FileSystemUtils
import java.nio.file.Files
import java.nio.file.Path
import java.time.LocalDateTime
import java.util.UUID

/**
 * Keeps a copy of a reported member's profile photo, so the admin still sees what was reported
 * after the member changes or removes it.
 */
@Service
class ReportEvidenceService(
    private val profilePhotoService: ProfilePhotoService,
    private val storagePathResolver: StoragePathResolver,
) {
    private val log = logger()

    /** A failed copy never blocks the report: the text snapshot is still recorded. */
    fun copyProfilePhoto(report: ContentReport, member: Member) {
        val memberId = member.id ?: return
        // No hasProfilePhoto() guard: a legacy PROFILE attachment is still served as the member's photo.
        try {
            val source = profilePhotoService.getProfilePhotoPath(memberId) ?: return
            if (!Files.isRegularFile(source)) return

            val directory = storagePathResolver.resolveReportEvidenceDirectory(report.id)
            Files.createDirectories(directory)
            val filename = "$SNAPSHOT_PHOTO_BASENAME${extensionOf(source)}"
            Files.copy(source, directory.resolve(filename))
            report.snapshotPhotoPath = "${storagePathResolver.reportEvidenceRelativeDirectory(report.id)}/$filename"
            deleteOnRollback(report.id)
        } catch (e: Exception) {
            log.warn(
                "Report snapshot photo copy failed {}",
                auditContext(
                    mapOf(
                        "event" to "report.snapshot_photo.copy_failed",
                        "reportId" to report.id,
                        "memberId" to memberId,
                        "exceptionType" to e.javaClass.name,
                    )
                ),
            )
        }
    }

    fun resolveSnapshotPhoto(report: ContentReport): Path? {
        val relativePath = report.snapshotPhotoPath ?: return null
        val root = storagePathResolver.getStorageRoot().toAbsolutePath().normalize()
        val path = root.resolve(relativePath).normalize()
        if (!path.startsWith(root) || !Files.isRegularFile(path)) return null
        return path
    }

    fun purgeSnapshotPhoto(report: ContentReport, now: LocalDateTime) {
        deleteDirectory(report.id)
        report.snapshotPhotoPath = null
        report.snapshotPhotoPurgedAt = now
    }

    private fun deleteOnRollback(reportId: UUID) {
        if (!TransactionSynchronizationManager.isSynchronizationActive()) return
        TransactionSynchronizationManager.registerSynchronization(object : TransactionSynchronization {
            override fun afterCompletion(status: Int) {
                if (status == TransactionSynchronization.STATUS_ROLLED_BACK) {
                    deleteDirectory(reportId)
                }
            }
        })
    }

    private fun deleteDirectory(reportId: UUID) {
        try {
            FileSystemUtils.deleteRecursively(storagePathResolver.resolveReportEvidenceDirectory(reportId))
        } catch (e: Exception) {
            log.warn(
                "Report snapshot photo deletion failed {}",
                auditContext(
                    mapOf(
                        "event" to "report.snapshot_photo.delete_failed",
                        "reportId" to reportId,
                        "exceptionType" to e.javaClass.name,
                    )
                ),
            )
        }
    }

    private fun extensionOf(path: Path): String {
        val name = path.fileName.toString()
        val dot = name.lastIndexOf('.')
        return if (dot > 0) name.substring(dot).lowercase() else ".png"
    }

    companion object {
        private const val SNAPSHOT_PHOTO_BASENAME = "photo"
    }
}
