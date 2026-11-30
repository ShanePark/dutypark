package com.tistory.shanepark.dutypark.push.apns.service

import com.tistory.shanepark.dutypark.common.config.logger
import com.tistory.shanepark.dutypark.common.logging.auditChangeAfterCommit
import com.tistory.shanepark.dutypark.common.logging.auditEventAfterCommit
import com.tistory.shanepark.dutypark.common.logging.toAuditActor
import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException
import com.tistory.shanepark.dutypark.common.exceptions.ForbiddenException
import com.tistory.shanepark.dutypark.member.repository.RefreshTokenRepository
import com.tistory.shanepark.dutypark.push.apns.domain.entity.ApnsInstallation
import com.tistory.shanepark.dutypark.push.apns.domain.repository.ApnsInstallationRepository
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import com.tistory.shanepark.dutypark.security.domain.entity.RefreshToken
import org.springframework.beans.factory.annotation.Value
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional

@Service
@Transactional
class ApnsInstallationService(
    private val apnsInstallationRepository: ApnsInstallationRepository,
    private val refreshTokenRepository: RefreshTokenRepository,
    @param:Value("\${dutypark.apns.bundle-ids:$DEFAULT_BUNDLE_IDS}")
    private val allowedBundleIds: List<String> = DEFAULT_BUNDLE_IDS.split(','),
) {
    private val log = logger()

    fun register(
        loginMember: LoginMember,
        refreshTokenValue: String,
        deviceToken: String,
        sandbox: Boolean,
        bundleId: String? = null,
    ) {
        val normalizedToken = deviceToken.trim()
        val refreshToken = requireCurrentRefreshToken(loginMember, refreshTokenValue)
        val resolvedBundleId = bundleId ?: ApnsInstallation.RELEASE_BUNDLE_ID
        if (resolvedBundleId !in allowedBundleIds) throw BadRequestException()
        val existing = apnsInstallationRepository.findByDeviceToken(normalizedToken)
        val before = existing?.let {
            mapOf("refreshTokenId" to it.refreshToken.id, "sandbox" to it.sandbox, "bundleId" to it.bundleId)
        }
        val installation = existing?.apply {
            this.refreshToken = refreshToken
            this.sandbox = sandbox
            this.bundleId = resolvedBundleId
        } ?: ApnsInstallation(
            refreshToken = refreshToken,
            deviceToken = normalizedToken,
            sandbox = sandbox,
            bundleId = resolvedBundleId,
        )

        apnsInstallationRepository.save(installation)
        val target = mapOf("installationId" to installation.id, "memberId" to refreshToken.member.id)
        val after = mapOf("refreshTokenId" to refreshToken.id, "sandbox" to sandbox, "bundleId" to resolvedBundleId)
        if (before == null) {
            log.auditEventAfterCommit("apns_installation_registered", loginMember.toAuditActor(), target, after)
        } else {
            log.auditChangeAfterCommit("apns_installation_updated", loginMember.toAuditActor(), target, before, after)
        }
    }

    fun unregister(loginMember: LoginMember, refreshTokenValue: String, deviceToken: String): Boolean {
        val refreshToken = requireCurrentRefreshToken(loginMember, refreshTokenValue)
        val deletedCount = apnsInstallationRepository.deleteByRefreshTokenIdAndDeviceToken(
            refreshToken.id!!,
            deviceToken.trim(),
        )
        if (deletedCount > 0) {
            log.auditEventAfterCommit(
                "apns_installation_removed", loginMember.toAuditActor(),
                mapOf("refreshTokenId" to refreshToken.id, "memberId" to refreshToken.member.id),
                mapOf("deletedCount" to deletedCount),
            )
        }
        return deletedCount > 0
    }

    private fun requireCurrentRefreshToken(loginMember: LoginMember, tokenValue: String): RefreshToken {
        val refreshToken = refreshTokenRepository.findByToken(tokenValue)
            ?.takeIf(RefreshToken::isValid)
            ?: throw ForbiddenException("auth.refresh.invalid")
        val sessionOwnerId = if (loginMember.isImpersonating) {
            loginMember.originalMemberId
        } else {
            loginMember.id
        }
        if (sessionOwnerId == null || refreshToken.member.id != sessionOwnerId) {
            throw ForbiddenException("auth.refresh.invalid")
        }
        return refreshToken
    }

    companion object {
        const val DEFAULT_BUNDLE_IDS = "io.github.shanepark.dutypark,io.github.shanepark.dutypark.dev"
    }
}
