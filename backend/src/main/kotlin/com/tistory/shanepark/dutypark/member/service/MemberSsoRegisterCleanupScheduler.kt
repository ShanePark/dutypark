package com.tistory.shanepark.dutypark.member.service

import com.tistory.shanepark.dutypark.common.config.logger
import com.tistory.shanepark.dutypark.member.repository.MemberSsoRegisterRepository
import org.springframework.scheduling.annotation.Scheduled
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import java.time.Clock
import java.time.LocalDateTime
import java.time.ZoneId

@Service
class MemberSsoRegisterCleanupScheduler(
    private val memberSsoRegisterRepository: MemberSsoRegisterRepository,
    private val clock: Clock,
) {
    private val log = logger()

    @Scheduled(cron = "0 35 3 * * *")
    @Transactional
    fun cleanupExpiredRegistrations() {
        // createdDate is stored in the system zone and stays valid for one day.
        val threshold = LocalDateTime.now(clock.withZone(ZoneId.systemDefault())).minusDays(1)
        val deleted = memberSsoRegisterRepository.deleteAllByCreatedDateBefore(threshold)
        if (deleted > 0) {
            log.info("Cleaned up {} expired social sign-up registrations", deleted)
        }
    }
}
