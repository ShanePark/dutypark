package com.tistory.shanepark.dutypark.report.domain.dto

import com.tistory.shanepark.dutypark.member.domain.enums.Visibility
import com.tistory.shanepark.dutypark.schedule.domain.dto.ScheduleAttachmentSnapshot
import com.tistory.shanepark.dutypark.schedule.domain.dto.ScheduleMemberSnapshot
import com.tistory.shanepark.dutypark.schedule.domain.dto.ScheduleReportEvidence
import com.tistory.shanepark.dutypark.schedule.domain.dto.ScheduleSnapshot
import java.time.LocalDateTime

data class ScheduleReportChangeDto(
    val version: Long,
    val actorId: Long?,
    val actorName: String?,
    val source: String,
    val editedAt: LocalDateTime,
    val changedFields: List<String>,
)

/** A [ScheduleSnapshot] for moderation, which shows the tagged members by name. */
data class ScheduleReportSnapshotDto(
    val content: String,
    val displayContent: String,
    val description: String,
    val startDateTime: LocalDateTime,
    val endDateTime: LocalDateTime,
    val visibility: Visibility,
    val ownerMemberId: Long,
    val tags: List<ScheduleMemberSnapshot>,
    val attachments: List<ScheduleAttachmentSnapshot>,
) {
    companion object {
        /** A member missing from [memberNames] no longer exists and gets an empty name. */
        fun of(snapshot: ScheduleSnapshot, memberNames: Map<Long, String>) = ScheduleReportSnapshotDto(
            content = snapshot.content,
            displayContent = snapshot.displayContent,
            description = snapshot.description,
            startDateTime = snapshot.startDateTime,
            endDateTime = snapshot.endDateTime,
            visibility = snapshot.visibility,
            ownerMemberId = snapshot.ownerMemberId,
            tags = snapshot.tagIds.map { ScheduleMemberSnapshot(it, memberNames[it].orEmpty()) },
            attachments = snapshot.attachments,
        )
    }
}

/** Only the reported contents survive deletion. Earlier revisions contribute authorship metadata. */
data class ScheduleReportEvidenceDto(
    val version: Long,
    val snapshot: ScheduleReportSnapshotDto,
    val owner: ScheduleMemberSnapshot,
    val createdBy: ScheduleMemberSnapshot?,
    val history: List<ScheduleReportChangeDto>,
    val fieldAuthors: Map<String, ScheduleReportChangeDto>,
) {
    companion object {
        fun of(evidence: ScheduleReportEvidence, createdById: Long?, memberNames: Map<Long, String>): ScheduleReportEvidenceDto {
            var previous: ScheduleSnapshot? = null
            val fieldAuthors = linkedMapOf<String, ScheduleReportChangeDto>()
            val history = evidence.history.map { revision ->
                val fields = changedFields(previous, revision.snapshot)
                previous = revision.snapshot
                ScheduleReportChangeDto(revision.version, revision.actorId, revision.actorId?.let(memberNames::get),
                    revision.source, revision.editedAt, fields).also { change -> fields.forEach { fieldAuthors[it] = change } }
            }
            val ownerId = evidence.snapshot.ownerMemberId
            return ScheduleReportEvidenceDto(
                version = evidence.version,
                snapshot = ScheduleReportSnapshotDto.of(evidence.snapshot, memberNames),
                owner = ScheduleMemberSnapshot(ownerId, memberNames[ownerId].orEmpty()),
                createdBy = createdById?.let { ScheduleMemberSnapshot(it, memberNames[it].orEmpty()) },
                history = history,
                fieldAuthors = fieldAuthors,
            )
        }

        private fun changedFields(before: ScheduleSnapshot?, after: ScheduleSnapshot): List<String> = buildList {
            if (before?.content != after.content || before?.displayContent != after.displayContent) add("content")
            if (before?.description != after.description) add("description")
            if (before?.startDateTime != after.startDateTime) add("startDateTime")
            if (before?.endDateTime != after.endDateTime) add("endDateTime")
            if (before?.visibility != after.visibility) add("visibility")
            if (before?.tagIds != after.tagIds) add("tags")
            if (before?.attachments != after.attachments) add("attachments")
        }
    }
}
