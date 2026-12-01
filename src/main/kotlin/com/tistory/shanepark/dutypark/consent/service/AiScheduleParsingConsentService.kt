package com.tistory.shanepark.dutypark.consent.service

import com.tistory.shanepark.dutypark.common.config.logger
import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException
import com.tistory.shanepark.dutypark.common.logging.auditChangeAfterCommit
import com.tistory.shanepark.dutypark.common.logging.toAuditActor
import com.tistory.shanepark.dutypark.consent.domain.AiScheduleParsingConsentEvent
import com.tistory.shanepark.dutypark.consent.domain.AiScheduleParsingConsentEventType
import com.tistory.shanepark.dutypark.consent.dto.AiScheduleParsingConsentResponse
import com.tistory.shanepark.dutypark.consent.repository.AiScheduleParsingConsentEventRepository
import com.tistory.shanepark.dutypark.member.repository.MemberRepository
import com.tistory.shanepark.dutypark.policy.domain.dto.PolicyDto
import com.tistory.shanepark.dutypark.policy.domain.entity.PolicyVersion
import com.tistory.shanepark.dutypark.policy.domain.enums.PolicyLocale
import com.tistory.shanepark.dutypark.policy.domain.enums.PolicyType
import com.tistory.shanepark.dutypark.policy.service.PolicyService
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional

@Service
@Transactional(readOnly = true)
class AiScheduleParsingConsentService(
    private val consentEventRepository: AiScheduleParsingConsentEventRepository,
    private val memberRepository: MemberRepository,
    private val policyService: PolicyService,
) {
    private val log = logger()

    fun getConsent(memberId: Long, locale: PolicyLocale = PolicyLocale.KO): AiScheduleParsingConsentResponse {
        val currentPolicy = requireCurrentPolicy()
        return response(
            memberId,
            currentPolicy,
            consentEventRepository.findTopByMember_IdOrderByCreatedAtDescIdDesc(memberId),
            locale,
        )
    }

    fun hasCurrentConsent(memberId: Long): Boolean {
        policyService.getCurrentPolicy(PolicyType.AI_SCHEDULE_PARSING) ?: return false
        val latestEvent = consentEventRepository.findTopByMember_IdOrderByCreatedAtDescIdDesc(memberId) ?: return false
        return latestEvent.eventType == AiScheduleParsingConsentEventType.GRANTED
    }

    @Transactional
    fun updateConsent(
        memberId: Long,
        consented: Boolean,
        policyVersion: String?,
        ipAddress: String?,
        userAgent: String?,
        loginMember: LoginMember? = null,
        locale: PolicyLocale = PolicyLocale.KO,
    ): AiScheduleParsingConsentResponse {
        val currentPolicy = requireCurrentPolicy()
        if (consented && policyVersion != currentPolicy.version) {
            throw BadRequestException("consent.aiScheduleParsing.policyVersionMismatch")
        }

        val member = memberRepository.findMemberWithTeamForUpdate(memberId)
            .orElseThrow { NoSuchElementException("consent.member.notFound") }
        val latestEvent = consentEventRepository.findTopByMember_IdOrderByCreatedAtDescIdDesc(memberId)
        val requestedType = if (consented) AiScheduleParsingConsentEventType.GRANTED
        else AiScheduleParsingConsentEventType.REVOKED
        val isSameState = latestEvent?.eventType == requestedType &&
            (!consented || latestEvent.policyVersion == currentPolicy.version)
        if (isSameState) {
            return response(memberId, currentPolicy, latestEvent, locale)
        }

        val previousState = mapOf(
            "eventType" to latestEvent?.eventType,
            "policyVersion" to latestEvent?.policyVersion,
        )
        val savedEvent = consentEventRepository.save(
            AiScheduleParsingConsentEvent(
                member = member,
                eventType = requestedType,
                policyVersion = currentPolicy.version.takeIf { consented },
                ipAddress = ipAddress?.take(45),
                userAgent = userAgent?.take(500),
            )
        )
        log.auditChangeAfterCommit(
            event = "ai_schedule_parsing_consent_changed",
            actor = loginMember?.toAuditActor() ?: member.toAuditActor(),
            target = mapOf("memberId" to member.id),
            before = previousState,
            after = mapOf("eventType" to savedEvent.eventType, "policyVersion" to savedEvent.policyVersion),
        )
        return response(memberId, currentPolicy, savedEvent, locale)
    }

    private fun requireCurrentPolicy(): PolicyVersion =
        policyService.getCurrentPolicy(PolicyType.AI_SCHEDULE_PARSING)
            ?: throw NoSuchElementException("consent.aiScheduleParsing.policyUnavailable")

    private fun response(
        memberId: Long,
        currentPolicy: PolicyVersion,
        latestEvent: AiScheduleParsingConsentEvent?,
        locale: PolicyLocale,
    ): AiScheduleParsingConsentResponse {
        val consented = latestEvent?.eventType == AiScheduleParsingConsentEventType.GRANTED
        val previouslyConsentedToCurrentPolicy =
            consented && latestEvent.policyVersion == currentPolicy.version ||
                consentEventRepository.existsByMember_IdAndEventTypeAndPolicyVersion(
                    memberId,
                    AiScheduleParsingConsentEventType.GRANTED,
                    currentPolicy.version,
                )
        return AiScheduleParsingConsentResponse(
            policy = PolicyDto.from(currentPolicy, locale),
            consented = consented,
            previouslyConsentedToCurrentPolicy = previouslyConsentedToCurrentPolicy,
            currentPolicyVersion = currentPolicy.version,
            consentVersion = latestEvent?.policyVersion,
            needsRenewal = false,
            consentedAt = latestEvent?.createdAt?.takeIf { consented },
            revokedAt = latestEvent?.createdAt?.takeIf { !consented },
        )
    }
}
