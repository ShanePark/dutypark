package com.tistory.shanepark.dutypark.member.service

import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.member.domain.entity.MemberSsoRegister
import com.tistory.shanepark.dutypark.member.domain.enums.SsoType
import com.tistory.shanepark.dutypark.member.repository.MemberSsoRegisterRepository
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.test.util.ReflectionTestUtils
import java.time.LocalDateTime

class MemberSsoRegisterCleanupSchedulerTest : DutyparkIntegrationTest() {

    @Autowired
    lateinit var scheduler: MemberSsoRegisterCleanupScheduler

    @Autowired
    lateinit var repository: MemberSsoRegisterRepository

    @Test
    fun `cleanup deletes only registrations that can no longer complete a sign-up`() {
        val now = LocalDateTime.now()
        val expired = saveRegistration("expired", now.minusDays(1).minusMinutes(1))
        val usable = saveRegistration("usable", now.minusDays(1).plusMinutes(1))
        em.flush()
        em.clear()

        scheduler.cleanupExpiredRegistrations()

        assertThat(repository.findByUuid(expired.uuid)).isEmpty
        assertThat(repository.findByUuid(usable.uuid)).hasValueSatisfying { assertThat(it.isValid()).isTrue() }
    }

    private fun saveRegistration(ssoId: String, createdDate: LocalDateTime): MemberSsoRegister {
        val registration = MemberSsoRegister(SsoType.KAKAO, ssoId)
        ReflectionTestUtils.setField(registration, "createdDate", createdDate)
        return repository.save(registration)
    }
}
