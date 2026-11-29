package com.tistory.shanepark.dutypark.security.service

import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.admin.domain.enums.AdminActionType
import com.tistory.shanepark.dutypark.admin.service.AdminActionLogService
import com.tistory.shanepark.dutypark.security.domain.dto.LoginDto
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import com.tistory.shanepark.dutypark.security.domain.dto.PasswordChangeDto
import com.tistory.shanepark.dutypark.security.repository.LoginAttemptRepository
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.data.domain.PageRequest
import org.springframework.mock.web.MockHttpServletRequest
import java.time.LocalDateTime
import java.time.temporal.ChronoUnit

class MemberActivityTimestampIntegrationTest : DutyparkIntegrationTest() {

    @Autowired
    lateinit var authService: AuthService

    @Autowired
    lateinit var adminActionLogService: AdminActionLogService

    @Autowired
    lateinit var loginAttemptRepository: LoginAttemptRepository

    @BeforeEach
    fun cleanup() {
        loginAttemptRepository.deleteAll()
    }

    @Test
    fun `password login records both login and activity time`() {
        val before = LocalDateTime.now().minusSeconds(1)

        authService.getTokenResponse(LoginDto(TestData.member.email, TestData.testPass, false), request())
        flushAndClear()

        val member = memberRepository.findById(TestData.member.id!!).orElseThrow()
        assertThat(member.lastLoginAt).isAfter(before)
        assertThat(member.lastActiveAt).isEqualTo(member.lastLoginAt)
    }

    @Test
    fun `refresh updates activity at most once per hour`() {
        val token = authService.getTokenResponse(LoginDto(TestData.member.email, TestData.testPass, false), request())
        flushAndClear()
        val recent = LocalDateTime.now().minusMinutes(30).truncatedTo(ChronoUnit.SECONDS)
        memberRepository.recordLogin(TestData.member.id!!, recent)
        flushAndClear()

        val refreshed = authService.refreshAccessToken(token.refreshToken, request())
        flushAndClear()
        assertThat(memberRepository.findById(TestData.member.id!!).orElseThrow().lastActiveAt).isEqualTo(recent)

        val stale = LocalDateTime.now().minusHours(2).truncatedTo(ChronoUnit.SECONDS)
        memberRepository.recordLogin(TestData.member.id!!, stale)
        flushAndClear()

        authService.refreshAccessToken(refreshed.refreshToken, request())
        flushAndClear()
        val member = memberRepository.findById(TestData.member.id!!).orElseThrow()
        assertThat(member.lastActiveAt).isAfter(stale.plusHours(1))
        assertThat(member.lastLoginAt).isEqualTo(stale)
    }

    @Test
    fun `admin password change is logged against the member`() {
        val actor = LoginMember(id = TestData.admin.id!!, name = TestData.admin.name, isAdmin = true)

        authService.changePassword(
            PasswordChangeDto(memberId = TestData.member.id!!, currentPassword = null, newPassword = "newPassword1"),
            byAdmin = true,
            actor = actor,
        )
        flushAndClear()

        val log = adminActionLogService.findByTargetMember(TestData.member.id!!, PageRequest.of(0, 5)).content.single()
        assertThat(log.action).isEqualTo(AdminActionType.CHANGE_PASSWORD)
        assertThat(log.actor.id).isEqualTo(TestData.admin.id)
        assertThat(log.details).containsEntry("revokedSessions", true)
    }

    @Test
    fun `self service password change is not an admin action`() {
        val self = LoginMember(id = TestData.member.id!!, name = TestData.member.name)

        authService.changePassword(
            PasswordChangeDto(
                memberId = TestData.member.id!!,
                currentPassword = TestData.testPass,
                newPassword = "newPassword1",
            ),
            actor = self,
        )
        flushAndClear()

        assertThat(adminActionLogService.findByTargetMember(TestData.member.id!!, PageRequest.of(0, 5)).content)
            .isEmpty()
    }

    private fun request() = MockHttpServletRequest().apply { remoteAddr = "203.0.113.20" }

    private fun flushAndClear() {
        em.flush()
        em.clear()
    }
}
