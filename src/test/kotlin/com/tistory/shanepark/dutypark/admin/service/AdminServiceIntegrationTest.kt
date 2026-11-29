package com.tistory.shanepark.dutypark.admin.service

import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.admin.domain.dto.AdminMemberSearch
import com.tistory.shanepark.dutypark.admin.domain.enums.AdminActionType
import com.tistory.shanepark.dutypark.admin.domain.enums.AdminLoginMethod
import com.tistory.shanepark.dutypark.admin.domain.enums.AdminMemberSort
import com.tistory.shanepark.dutypark.admin.exception.AdminConflictException
import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException
import com.tistory.shanepark.dutypark.common.exceptions.ForbiddenException
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.domain.entity.MemberSocialAccount
import com.tistory.shanepark.dutypark.member.domain.enums.MemberStatus
import com.tistory.shanepark.dutypark.member.domain.enums.SsoType
import com.tistory.shanepark.dutypark.member.repository.MemberSocialAccountRepository
import com.tistory.shanepark.dutypark.member.repository.RefreshTokenRepository
import com.tistory.shanepark.dutypark.member.service.RefreshTokenService
import com.tistory.shanepark.dutypark.report.domain.entity.ContentReport
import com.tistory.shanepark.dutypark.report.domain.enums.ReportReason
import com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus
import com.tistory.shanepark.dutypark.report.domain.enums.ReportTargetType
import com.tistory.shanepark.dutypark.report.repository.ContentReportRepository
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.data.domain.PageRequest
import org.springframework.data.domain.Sort
import java.time.LocalDate
import java.time.LocalDateTime

class AdminServiceIntegrationTest : DutyparkIntegrationTest() {

    @Autowired
    lateinit var adminService: AdminService

    @Autowired
    lateinit var adminActionLogService: AdminActionLogService

    @Autowired
    lateinit var refreshTokenService: RefreshTokenService

    @Autowired
    lateinit var refreshTokenRepository: RefreshTokenRepository

    @Autowired
    lateinit var memberSocialAccountRepository: MemberSocialAccountRepository

    @Autowired
    lateinit var contentReportRepository: ContentReportRepository

    @Test
    fun `default list puts recently active members first and never active members last`() {
        val now = LocalDateTime.now()
        memberRepository.recordLogin(TestData.member2.id!!, now.minusMinutes(5))
        memberRepository.recordLogin(TestData.member.id!!, now.minusDays(2))
        flushAndClear()

        val ids = adminService.findMembers(AdminMemberSearch(), 0, 20).content.map { it.id }

        assertThat(ids).containsExactly(TestData.member2.id, TestData.member.id, TestData.admin.id)
    }

    @Test
    fun `list sorts by name and join order in either direction`() {
        val byName = adminService.findMembers(AdminMemberSearch(sort = AdminMemberSort.NAME), 0, 20)
        val byNameDesc = adminService.findMembers(
            AdminMemberSearch(sort = AdminMemberSort.NAME, direction = Sort.Direction.DESC), 0, 20,
        )
        val byJoined = adminService.findMembers(AdminMemberSearch(sort = AdminMemberSort.JOINED), 0, 20)

        assertThat(byName.content.map { it.name }).containsExactly("admin", "dummy1", "dummy2")
        assertThat(byNameDesc.content.map { it.name }).containsExactly("dummy2", "dummy1", "admin")
        assertThat(byJoined.content.map { it.id })
            .containsExactly(TestData.admin.id, TestData.member2.id, TestData.member.id)
    }

    @Test
    fun `list search matches name, email or exact id and escapes wildcards`() {
        assertThat(search(AdminMemberSearch(q = "DUMMY"))).containsExactlyInAnyOrder(TestData.member.id, TestData.member2.id)
        assertThat(search(AdminMemberSearch(q = "test2@duty"))).containsExactly(TestData.member2.id)
        assertThat(search(AdminMemberSearch(q = TestData.admin.id.toString()))).contains(TestData.admin.id)
        assertThat(search(AdminMemberSearch(q = "%"))).isEmpty()
        assertThat(search(AdminMemberSearch(q = "dummy_"))).isEmpty()
    }

    @Test
    fun `list filters by status, team, login method, activity and join date`() {
        val ssoOnly = memberRepository.save(Member(name = "kakao only"))
        memberSocialAccountRepository.save(MemberSocialAccount(ssoOnly, SsoType.KAKAO, "kakao-sso-only"))
        memberSocialAccountRepository.save(MemberSocialAccount(TestData.member, SsoType.NAVER, "naver-dummy1"))
        TestData.member2.suspend()
        memberRepository.save(TestData.member2)
        flushAndClear()
        memberRepository.recordLogin(TestData.member.id!!, LocalDateTime.now().minusDays(3))
        memberRepository.recordLogin(TestData.admin.id!!, LocalDateTime.now().minusDays(20))
        flushAndClear()

        assertThat(search(AdminMemberSearch(status = MemberStatus.SUSPENDED))).containsExactly(TestData.member2.id)
        assertThat(search(AdminMemberSearch(hasTeam = false))).containsExactlyInAnyOrder(TestData.admin.id, ssoOnly.id)
        assertThat(search(AdminMemberSearch(loginMethod = AdminLoginMethod.KAKAO))).containsExactly(ssoOnly.id)
        assertThat(search(AdminMemberSearch(loginMethod = AdminLoginMethod.EMAIL))).doesNotContain(ssoOnly.id)
        assertThat(search(AdminMemberSearch(activeWithinDays = 7))).containsExactly(TestData.member.id)
        assertThat(search(AdminMemberSearch(activeWithinDays = 30)))
            .containsExactlyInAnyOrder(TestData.member.id, TestData.admin.id)
        assertThat(search(AdminMemberSearch(joinedSince = LocalDate.now().plusDays(2)))).isEmpty()
        assertThat(search(AdminMemberSearch(joinedSince = LocalDate.now().minusDays(1)))).hasSize(4)

        val dummy1 = adminService.findMembers(AdminMemberSearch(q = TestData.member.email), 0, 20).content.single()
        assertThat(dummy1.loginMethods).containsExactly(AdminLoginMethod.EMAIL, AdminLoginMethod.NAVER)
        assertThat(dummy1.teamName).isEqualTo(TestData.team.name)
    }

    @Test
    fun `list pages and counts valid sessions per member`() {
        refreshTokenService.createRefreshToken(TestData.member.id!!, "127.0.0.1", "agent")
        val expired = refreshTokenService.createRefreshToken(TestData.member.id!!, "127.0.0.1", "agent")
        expired.validUntil = LocalDateTime.now().minusDays(1)
        flushAndClear()

        val first = adminService.findMembers(AdminMemberSearch(sort = AdminMemberSort.NAME), 0, 2)
        val second = adminService.findMembers(AdminMemberSearch(sort = AdminMemberSort.NAME), 1, 2)

        assertThat(first.totalElements).isEqualTo(3)
        assertThat(first.totalPages).isEqualTo(2)
        assertThat(first.content.map { it.name }).containsExactly("admin", "dummy1")
        assertThat(first.content[1].activeSessionCount).isEqualTo(1)
        assertThat(second.content.map { it.name }).containsExactly("dummy2")
    }

    @Test
    fun `list rejects out of range paging and activity windows`() {
        assertThrows<BadRequestException> { adminService.findMembers(AdminMemberSearch(), -1, 20) }
        assertThrows<BadRequestException> { adminService.findMembers(AdminMemberSearch(), 0, 0) }
        assertThrows<BadRequestException> { adminService.findMembers(AdminMemberSearch(), 0, 101) }
        assertThrows<BadRequestException> { adminService.findMembers(AdminMemberSearch(activeWithinDays = 0), 0, 20) }
        assertThrows<BadRequestException> { adminService.findMembers(AdminMemberSearch(activeWithinDays = 366), 0, 20) }
    }

    @Test
    fun `summary counts members by status, signup week and activity`() {
        TestData.member2.suspend()
        memberRepository.save(TestData.member2)
        flushAndClear()
        memberRepository.recordLogin(TestData.member.id!!, LocalDateTime.now().minusDays(1))
        memberRepository.recordLogin(TestData.admin.id!!, LocalDateTime.now().minusDays(10))
        flushAndClear()

        val summary = adminService.summary()

        assertThat(summary.totalMembers).isEqualTo(3)
        assertThat(summary.newThisWeek).isEqualTo(3)
        assertThat(summary.newThisWeekSince.dayOfWeek).isEqualTo(java.time.DayOfWeek.MONDAY)
        assertThat(summary.active7Days).isEqualTo(1)
        assertThat(summary.active30Days).isEqualTo(2)
        assertThat(summary.suspended).isEqualTo(1)
        assertThat(summary.deletionPending).isZero()
    }

    @Test
    fun `detail counts reports against the member`() {
        saveReport(ReportStatus.OPEN)
        saveReport(ReportStatus.RESOLVED)
        flushAndClear()

        val detail = adminService.findMemberDetail(TestData.member2.id!!)

        assertThat(detail.reportsAgainst.totalCount).isEqualTo(2)
        assertThat(detail.reportsAgainst.openCount).isEqualTo(1)
        assertThat(detail.loginMethods).containsExactly(AdminLoginMethod.EMAIL)
        assertThat(detail.canChangePassword).isTrue()
        assertThat(detail.deletionJob).isNull()
    }

    @Test
    fun `sessions are paged, newest use first, and flag the admin's current session`() {
        val adminSession = refreshTokenService.createRefreshToken(TestData.admin.id!!, "127.0.0.1", "admin-agent")
        val older = refreshTokenService.createRefreshToken(TestData.admin.id!!, "127.0.0.2", "agent")
        older.lastUsed = LocalDateTime.now().minusDays(3)
        adminSession.lastUsed = LocalDateTime.now()
        flushAndClear()

        val page = adminService.findSessions(TestData.admin.id!!, admin(sessionId = adminSession.id), 0, 1)

        assertThat(page.totalElements).isEqualTo(2)
        assertThat(page.content.single().id).isEqualTo(adminSession.id)
        assertThat(page.content.single().isCurrentLogin).isTrue()
        assertThrows<NoSuchElementException> { adminService.findSessions(Long.MAX_VALUE, admin(), 0, 5) }
    }

    @Test
    fun `ending one session deletes it and logs the action`() {
        val session = refreshTokenService.createRefreshToken(TestData.member.id!!, "127.0.0.1", "agent")
        flushAndClear()

        adminService.endSession(TestData.member.id!!, session.id!!, admin())
        flushAndClear()

        assertThat(refreshTokenRepository.findById(session.id!!)).isEmpty
        val log = actions(TestData.member).single()
        assertThat(log.action).isEqualTo(AdminActionType.END_SESSION)
        assertThat(log.details).containsEntry("clientType", "BROWSER")
    }

    @Test
    fun `ending a session protects the admin's current session and checks ownership`() {
        val adminSession = refreshTokenService.createRefreshToken(TestData.admin.id!!, "127.0.0.1", "agent")
        val otherSession = refreshTokenService.createRefreshToken(TestData.member2.id!!, "127.0.0.1", "agent")
        flushAndClear()

        val conflict = assertThrows<AdminConflictException> {
            adminService.endSession(TestData.admin.id!!, adminSession.id!!, admin(sessionId = adminSession.id))
        }
        assertThat(conflict.message).isEqualTo("admin.session.current")
        assertThrows<NoSuchElementException> {
            adminService.endSession(TestData.member.id!!, otherSession.id!!, admin())
        }
        assertThat(refreshTokenRepository.findById(adminSession.id!!)).isPresent
        assertThat(refreshTokenRepository.findById(otherSession.id!!)).isPresent
    }

    @Test
    fun `ending all sessions keeps the admin's current session and always logs once`() {
        val adminSession = refreshTokenService.createRefreshToken(TestData.admin.id!!, "127.0.0.1", "agent")
        refreshTokenService.createRefreshToken(TestData.admin.id!!, "127.0.0.2", "agent")
        flushAndClear()

        val deleted = adminService.endAllSessions(TestData.admin.id!!, admin(sessionId = adminSession.id))
        val none = adminService.endAllSessions(TestData.member.id!!, admin())
        flushAndClear()

        assertThat(deleted).isEqualTo(1)
        assertThat(none).isZero()
        assertThat(refreshTokenRepository.findAllByMemberIdOrderByLastUsedDesc(TestData.admin.id!!).map { it.id })
            .containsExactly(adminSession.id)
        assertThat(actions(TestData.member).single().details).containsEntry("deletedCount", 0)
    }

    @Test
    fun `suspension requires a reason within the limit`() {
        val blank = assertThrows<BadRequestException> { adminService.suspendMember(TestData.member.id!!, "  ", admin()) }
        val tooLong = assertThrows<BadRequestException> {
            adminService.suspendMember(TestData.member.id!!, "x".repeat(501), admin())
        }

        assertThat(blank.message).isEqualTo("admin.suspend.reasonRequired")
        assertThat(tooLong.message).isEqualTo("admin.suspend.reasonTooLong")
        assertThat(memberRepository.findById(TestData.member.id!!).orElseThrow().status).isEqualTo(MemberStatus.ACTIVE)
    }

    @Test
    fun `admins cannot suspend themselves or another service admin`() {
        val self = assertThrows<ForbiddenException> { adminService.suspendMember(TestData.admin.id!!, "test", admin()) }
        val otherAdminActor = LoginMember(id = TestData.member.id!!, name = TestData.member.name, isAdmin = true)
        val otherAdmin = assertThrows<ForbiddenException> {
            adminService.suspendMember(TestData.admin.id!!, "test", otherAdminActor)
        }

        assertThat(self.message).isEqualTo("admin.suspend.self")
        assertThat(otherAdmin.message).isEqualTo("admin.suspend.admin")
        assertThat(memberRepository.findById(TestData.admin.id!!).orElseThrow().status).isEqualTo(MemberStatus.ACTIVE)
    }

    @Test
    fun `suspension and reinstatement are logged with the reason, newest first`() {
        assertThat(adminService.suspendMember(TestData.member.id!!, "  spam  ", admin())).isTrue()
        assertThat(adminService.suspendMember(TestData.member.id!!, "again", admin())).isFalse()
        flushAndClear()
        adminService.reinstateMember(TestData.member.id!!, admin())
        adminService.reinstateMember(TestData.member.id!!, admin())
        flushAndClear()

        val page = adminService.findActions(TestData.member.id!!, 0, 20)

        assertThat(page.content.map { it.action })
            .containsExactly(AdminActionType.UNSUSPEND_MEMBER, AdminActionType.SUSPEND_MEMBER)
        val suspend = page.content[1]
        assertThat(suspend.reason).isEqualTo("spam")
        assertThat(suspend.actor.id).isEqualTo(TestData.admin.id)
        assertThat(suspend.targetMember?.name).isEqualTo(TestData.member.name)
        assertThat(suspend.details).containsEntry("previousStatus", "ACTIVE")
        assertThrows<BadRequestException> { adminService.findActions(TestData.member.id!!, 0, 101) }
    }

    private fun search(search: AdminMemberSearch): List<Long> =
        adminService.findMembers(search, 0, 100).content.map { it.id }

    private fun actions(member: Member) =
        adminActionLogService.findByTargetMember(member.id!!, PageRequest.of(0, 20)).content

    private fun admin(sessionId: Long? = null) = LoginMember(
        id = TestData.admin.id!!,
        email = TestData.admin.email,
        name = TestData.admin.name,
        isAdmin = true,
        sessionId = sessionId,
    )

    private fun saveReport(status: ReportStatus): ContentReport {
        val reporter = memberRepository.findById(TestData.member.id!!).orElseThrow()
        val reported = memberRepository.findById(TestData.member2.id!!).orElseThrow()
        return contentReportRepository.save(
            ContentReport(
                reporter = reporter,
                reportedMember = reported,
                targetType = ReportTargetType.MEMBER,
                targetId = reported.id.toString(),
                reason = ReportReason.SPAM,
                contentSnapshot = "이름: ${reported.name}",
                reporterName = reporter.name,
                reportedMemberName = reported.name,
            ).also { it.status = status }
        )
    }

    private fun flushAndClear() {
        em.flush()
        em.clear()
    }
}
