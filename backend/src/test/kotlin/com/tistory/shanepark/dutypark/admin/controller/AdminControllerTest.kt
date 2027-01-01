package com.tistory.shanepark.dutypark.admin.controller

import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.member.domain.entity.MemberSocialAccount
import com.tistory.shanepark.dutypark.member.domain.enums.SsoType
import com.tistory.shanepark.dutypark.member.repository.MemberSocialAccountRepository
import com.tistory.shanepark.dutypark.member.repository.RefreshTokenRepository
import com.tistory.shanepark.dutypark.member.service.RefreshTokenService
import com.tistory.shanepark.dutypark.schedule.domain.entity.Schedule
import com.tistory.shanepark.dutypark.schedule.repository.ScheduleRepository
import com.tistory.shanepark.dutypark.todo.domain.entity.Todo
import com.tistory.shanepark.dutypark.todo.domain.entity.TodoStatus
import com.tistory.shanepark.dutypark.todo.repository.TodoRepository
import org.junit.jupiter.api.Test
import org.hamcrest.Matchers.hasItem
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc
import org.springframework.http.HttpHeaders
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.status
import java.time.LocalDate
import java.time.LocalDateTime

@AutoConfigureMockMvc
class AdminControllerTest : DutyparkIntegrationTest() {

    private val fixedDateTime = LocalDateTime.of(2025, 1, 15, 12, 0, 0)

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var refreshTokenService: RefreshTokenService

    @Autowired
    lateinit var refreshTokenRepository: RefreshTokenRepository

    @Autowired
    lateinit var scheduleRepository: ScheduleRepository

    @Autowired
    lateinit var todoRepository: TodoRepository

    @Autowired
    lateinit var memberSocialAccountRepository: MemberSocialAccountRepository

    @Test
    fun `non-admin cannot access refresh token list`() {
        mockMvc.perform(
            MockMvcRequestBuilders.get("/admin/api/refresh-tokens")
                .header(HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.member)}")
        )
            .andExpect(status().isForbidden)
    }

    @Test
    fun `admin sees only valid refresh tokens`() {
        val validToken = refreshTokenService.createRefreshToken(
            memberId = TestData.member.id!!,
            remoteAddr = "127.0.0.1",
            userAgent = "Test-Agent"
        )
        val expiredToken = refreshTokenService.createRefreshToken(
            memberId = TestData.member2.id!!,
            remoteAddr = "127.0.0.1",
            userAgent = "Test-Agent"
        )
        expiredToken.validUntil = fixedDateTime.minusDays(1)
        refreshTokenRepository.save(expiredToken)
        em.flush()
        em.clear()

        mockMvc.perform(
            MockMvcRequestBuilders.get("/admin/api/refresh-tokens")
                .header(HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.admin)}")
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.length()").value(2))
            .andExpect(jsonPath("$[*].id").value(hasItem(validToken.id!!.toInt())))
            .andExpect(jsonPath("$[0].token").doesNotExist())
    }

    @Test
    fun `admin refresh token list reports the client each session was created from`() {
        val appToken = refreshTokenService.createRefreshToken(
            memberId = TestData.member.id!!,
            remoteAddr = "127.0.0.1",
            userAgent = "Dutypark/1 CFNetwork/3826.500.111.2.2 Darwin/24.4.0"
        )
        val browserToken = refreshTokenService.createRefreshToken(
            memberId = TestData.member2.id!!,
            remoteAddr = "127.0.0.1",
            userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 " +
                    "(KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        )
        em.flush()
        em.clear()

        mockMvc.perform(
            MockMvcRequestBuilders.get("/admin/api/refresh-tokens")
                .header(HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.admin)}")
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$[?(@.id == ${appToken.id})].clientType").value(hasItem("IOS_APP")))
            .andExpect(jsonPath("$[?(@.id == ${browserToken.id})].clientType").value(hasItem("BROWSER")))
    }

    @Test
    fun `admin can search members with keyword and sees only the valid session count`() {
        refreshTokenService.createRefreshToken(
            memberId = TestData.member.id!!,
            remoteAddr = "127.0.0.1",
            userAgent = "Test-Agent"
        )
        val expiredToken = refreshTokenService.createRefreshToken(
            memberId = TestData.member.id!!,
            remoteAddr = "127.0.0.1",
            userAgent = "Test-Agent"
        )
        expiredToken.validUntil = fixedDateTime.minusDays(1)
        refreshTokenRepository.save(expiredToken)
        em.flush()
        em.clear()

        mockMvc.perform(
            MockMvcRequestBuilders.get("/admin/api/members")
                .param("keyword", TestData.member.name)
                .param("page", "0")
                .param("size", "10")
                .header(HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.admin)}")
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.content.length()").value(1))
            .andExpect(jsonPath("$.content[0].id").value(TestData.member.id))
            .andExpect(jsonPath("$.content[0].name").value(TestData.member.name))
            .andExpect(jsonPath("$.content[0].activeSessionCount").value(1))
            .andExpect(jsonPath("$.content[0].loginMethods[0]").value("EMAIL"))
            .andExpect(jsonPath("$.content[0].tokens").doesNotExist())
    }

    @Test
    fun `admin search with unmatched keyword returns empty page`() {
        mockMvc.perform(
            MockMvcRequestBuilders.get("/admin/api/members")
                .param("keyword", "no-such-member")
                .param("page", "0")
                .param("size", "10")
                .header(HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.admin)}")
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.content.length()").value(0))
            .andExpect(jsonPath("$.empty").value(true))
    }

    @Test
    fun `member list rejects an oversized page`() {
        mockMvc.perform(
            MockMvcRequestBuilders.get("/admin/api/members")
                .param("size", "101")
                .header(HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.admin)}")
        )
            .andExpect(status().isBadRequest)
    }

    @Test
    fun `non-admin cannot use the member management api`() {
        mockMvc.perform(
            MockMvcRequestBuilders.get("/admin/api/members/summary")
                .header(HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.member)}")
        )
            .andExpect(status().isForbidden)
        mockMvc.perform(
            MockMvcRequestBuilders.delete("/admin/api/members/{memberId}/sessions", TestData.member2.id!!)
                .header(HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.member)}")
        )
            .andExpect(status().isForbidden)
    }

    @Test
    fun `non-admin cannot use the report moderation api`() {
        mockMvc.perform(
            MockMvcRequestBuilders.get("/admin/api/reports")
                .header(HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.member)}")
        )
            .andExpect(status().isForbidden)
    }

    @Test
    fun `admin can fetch member detail with aggregate stats`() {
        val validToken = refreshTokenService.createRefreshToken(
            memberId = TestData.member.id!!,
            remoteAddr = "127.0.0.1",
            userAgent = "Test-Agent"
        )
        validToken.subscribePush("https://push.example/${validToken.id}", "p256dh", "auth")
        refreshTokenRepository.save(validToken)

        val expiredToken = refreshTokenService.createRefreshToken(
            memberId = TestData.member.id!!,
            remoteAddr = "127.0.0.2",
            userAgent = "Old-Agent"
        )
        expiredToken.validUntil = fixedDateTime.minusDays(1)
        expiredToken.lastUsed = fixedDateTime.minusDays(2)
        refreshTokenRepository.save(expiredToken)

        scheduleRepository.save(
            Schedule(
                member = TestData.member,
                content = "지난 일정",
                startDateTime = fixedDateTime.minusDays(5),
                endDateTime = fixedDateTime.minusDays(5).plusHours(1),
                position = 0,
            )
        )
        todoRepository.save(
            Todo(
                member = TestData.member,
                title = "미완료",
                content = "todo content",
                position = 0,
                status = TodoStatus.TODO,
                dueDate = LocalDate.now().minusDays(1),
            )
        )
        todoRepository.save(
            Todo(
                member = TestData.member,
                title = "완료",
                content = "todo content",
                position = 1,
                status = TodoStatus.DONE,
                dueDate = LocalDate.now().plusDays(1),
            )
        )

        makeThemFriend(TestData.member, TestData.member2)
        friendRelationRepository.findByMemberAndFriend(TestData.member, TestData.member2)?.isFamily = true
        friendRelationRepository.findByMemberAndFriend(TestData.member2, TestData.member)?.isFamily = true
        makeManagerRelation(manager = TestData.member2, managed = TestData.member)
        makeManagerRelation(manager = TestData.member, managed = TestData.admin)
        memberSocialAccountRepository.save(MemberSocialAccount(TestData.member, SsoType.KAKAO, "kakao-admin-detail"))

        em.flush()
        em.clear()

        mockMvc.perform(
            MockMvcRequestBuilders.get("/admin/api/members/{memberId}", TestData.member.id!!)
                .header(HttpHeaders.AUTHORIZATION, "Bearer ${getJwt(TestData.admin)}")
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.id").value(TestData.member.id))
            .andExpect(jsonPath("$.calendarVisibility").value("FRIENDS"))
            .andExpect(jsonPath("$.serviceAdmin").value(false))
            .andExpect(jsonPath("$.teamAdmin").value(false))
            .andExpect(jsonPath("$.teamManager").value(false))
            .andExpect(jsonPath("$.auxiliaryAccount").value(false))
            .andExpect(jsonPath("$.hasPassword").value(true))
            .andExpect(jsonPath("$.canChangePassword").value(true))
            .andExpect(jsonPath("$.authProviders[0]").value("KAKAO"))
            .andExpect(jsonPath("$.loginMethods[0]").value("EMAIL"))
            .andExpect(jsonPath("$.loginMethods[1]").value("KAKAO"))
            .andExpect(jsonPath("$.activeSessionCount").value(1))
            .andExpect(jsonPath("$.pushEnabledSessionCount").value(1))
            .andExpect(jsonPath("$.totalScheduleCount").value(1))
            .andExpect(jsonPath("$.totalTodoCount").value(2))
            .andExpect(jsonPath("$.friendCount").value(1))
            .andExpect(jsonPath("$.familyCount").value(1))
            .andExpect(jsonPath("$.managers[0].id").value(TestData.member2.id))
            .andExpect(jsonPath("$.managers[0].name").value(TestData.member2.name))
            .andExpect(jsonPath("$.managedMembers[0].name").value(TestData.admin.name))
            .andExpect(jsonPath("$.reportsAgainst.totalCount").value(0))
            .andExpect(jsonPath("$.deletionJob").doesNotExist())
            .andExpect(jsonPath("$.dDays").doesNotExist())
            .andExpect(jsonPath("$.totalNotificationCount").doesNotExist())
            .andExpect(jsonPath("$.lastModifiedDate").doesNotExist())
    }
}
