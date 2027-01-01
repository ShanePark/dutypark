package com.tistory.shanepark.dutypark.admin.service

import com.tistory.shanepark.dutypark.admin.domain.dto.AdminActionLogDto
import com.tistory.shanepark.dutypark.admin.domain.dto.AdminActionPartyDto
import com.tistory.shanepark.dutypark.admin.domain.entity.AdminActionLog
import com.tistory.shanepark.dutypark.admin.domain.enums.AdminActionType
import com.tistory.shanepark.dutypark.admin.repository.AdminActionLogRepository
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.repository.MemberRepository
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import org.springframework.data.domain.Page
import org.springframework.data.domain.Pageable
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import tools.jackson.databind.json.JsonMapper
import java.util.UUID

@Service
@Transactional
class AdminActionLogService(
    private val adminActionLogRepository: AdminActionLogRepository,
    private val memberRepository: MemberRepository,
    private val jsonMapper: JsonMapper,
) {

    fun record(
        actor: LoginMember,
        action: AdminActionType,
        targetMember: Member?,
        reportId: UUID? = null,
        reason: String? = null,
        details: Map<String, Any?>? = null,
    ): AdminActionLog {
        return adminActionLogRepository.save(
            AdminActionLog(
                actor = memberRepository.getReferenceById(actor.id),
                actorName = actor.name.take(NAME_MAX_LENGTH),
                targetMember = targetMember,
                targetMemberName = targetMember?.name?.take(NAME_MAX_LENGTH),
                reportId = reportId,
                action = action,
                reason = reason?.trim()?.ifEmpty { null }?.take(AdminActionLog.REASON_MAX_LENGTH),
                details = details?.let(jsonMapper::writeValueAsString),
            )
        )
    }

    @Transactional(readOnly = true)
    fun findByTargetMember(memberId: Long, pageable: Pageable): Page<AdminActionLogDto> {
        return adminActionLogRepository.findAllByTargetMemberIdOrderByCreatedAtDescIdDesc(memberId, pageable)
            .map(::toDto)
    }

    @Transactional(readOnly = true)
    fun findByReport(reportId: UUID): List<AdminActionLogDto> {
        return adminActionLogRepository.findAllByReportIdOrderByCreatedAtAscIdAsc(reportId).map(::toDto)
    }

    private fun toDto(log: AdminActionLog): AdminActionLogDto {
        return AdminActionLogDto(
            id = log.id!!,
            action = log.action,
            actor = AdminActionPartyDto(id = log.actor?.id, name = log.actorName),
            targetMember = log.targetMemberName?.let { AdminActionPartyDto(id = log.targetMember?.id, name = it) },
            reportId = log.reportId,
            reason = log.reason,
            details = log.details?.let(::parseDetails),
            createdAt = log.createdAt,
        )
    }

    @Suppress("UNCHECKED_CAST")
    private fun parseDetails(json: String): Map<String, Any?>? {
        return runCatching { jsonMapper.readValue(json, Map::class.java) as Map<String, Any?> }.getOrNull()
    }

    companion object {
        private const val NAME_MAX_LENGTH = 50
    }
}
