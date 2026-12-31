package com.tistory.shanepark.dutypark.admin.controller

import com.tistory.shanepark.dutypark.RestDocsTest
import com.tistory.shanepark.dutypark.admin.domain.dto.SuspendMemberRequest
import com.tistory.shanepark.dutypark.member.service.RefreshTokenService
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.http.MediaType
import org.springframework.restdocs.mockmvc.MockMvcRestDocumentation.document
import org.springframework.restdocs.mockmvc.RestDocumentationRequestBuilders
import org.springframework.restdocs.payload.JsonFieldType
import org.springframework.restdocs.payload.PayloadDocumentation.fieldWithPath
import org.springframework.restdocs.payload.PayloadDocumentation.requestFields
import org.springframework.restdocs.payload.PayloadDocumentation.responseFields
import org.springframework.restdocs.payload.PayloadDocumentation.subsectionWithPath
import org.springframework.restdocs.request.RequestDocumentation.parameterWithName
import org.springframework.restdocs.request.RequestDocumentation.pathParameters
import org.springframework.restdocs.request.RequestDocumentation.queryParameters
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.status

class AdminControllerDocsTest : RestDocsTest() {

    @Autowired
    lateinit var refreshTokenService: RefreshTokenService

    @Test
    fun `admin member list`() {
        refreshTokenService.createRefreshToken(TestData.member.id!!, "127.0.0.1", "Test-Agent")
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/admin/api/members")
                .param("q", "dummy")
                .param("sort", "LAST_ACTIVE")
                .param("direction", "DESC")
                .param("status", "ACTIVE")
                .param("loginMethod", "EMAIL")
                .param("hasTeam", "true")
                .param("page", "0")
                .param("size", "20")
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.content[0].tokens").doesNotExist())
            .andDo(
                document(
                    "admin/members-list",
                    queryParameters(
                        parameterWithName("q").optional().description("이름·이메일 부분 일치 또는 회원 ID 정확히 일치"),
                        parameterWithName("sort").optional()
                            .description("정렬 기준(LAST_ACTIVE 기본, JOINED, NAME)"),
                        parameterWithName("direction").optional()
                            .description("정렬 방향(ASC, DESC). 생략하면 정렬 기준의 기본 방향"),
                        parameterWithName("status").optional()
                            .description("계정 상태(ACTIVE, SUSPENDED, DELETION_PENDING)"),
                        parameterWithName("loginMethod").optional()
                            .description("로그인 방식(EMAIL, KAKAO, NAVER, APPLE)"),
                        parameterWithName("hasTeam").optional().description("팀 소속 여부"),
                        parameterWithName("activeWithinDays").optional().description("최근 N일 이내 활동한 회원만"),
                        parameterWithName("joinedSince").optional()
                            .description("이 날짜(yyyy-MM-dd) 이후 가입한 회원만"),
                        parameterWithName("page").optional().description("페이지 번호(0부터)"),
                        parameterWithName("size").optional().description("페이지 크기(기본 20, 최대 100)"),
                    ),
                    responseFields(
                        fieldWithPath("content").description("회원 목록"),
                        fieldWithPath("content[].id").description("회원 ID"),
                        fieldWithPath("content[].name").description("회원 이름"),
                        fieldWithPath("content[].email").type(JsonFieldType.STRING).optional().description("이메일"),
                        fieldWithPath("content[].status").description("계정 상태"),
                        fieldWithPath("content[].teamId").type(JsonFieldType.NUMBER).optional().description("소속 팀 ID"),
                        fieldWithPath("content[].teamName").type(JsonFieldType.STRING).optional().description("소속 팀 이름"),
                        fieldWithPath("content[].hasProfilePhoto").description("프로필 사진 보유 여부"),
                        fieldWithPath("content[].profilePhotoVersion").description("프로필 사진 버전"),
                        fieldWithPath("content[].loginMethods").description("로그인 방식 목록(EMAIL 먼저)"),
                        fieldWithPath("content[].auxiliaryAccount").description("보조 계정 여부"),
                        fieldWithPath("content[].serviceAdmin").description("서비스 관리자 여부"),
                        fieldWithPath("content[].createdDate").description("가입 일시"),
                        fieldWithPath("content[].joinedBeforeSignupTracking")
                            .description("가입일 기록 이전에 가입해 가입일이 일괄 채워진 회원인지 여부"),
                        fieldWithPath("content[].lastLoginAt").type(JsonFieldType.STRING).optional()
                            .description("마지막 로그인 시각"),
                        fieldWithPath("content[].lastActiveAt").type(JsonFieldType.STRING).optional()
                            .description("마지막 활동 시각(최대 1시간 단위로 갱신)"),
                        fieldWithPath("content[].activeSessionCount").description("현재 유효한 세션 수"),
                        fieldWithPath("totalPages").description("전체 페이지 수"),
                        fieldWithPath("totalElements").description("전체 회원 수"),
                        fieldWithPath("first").description("첫 페이지 여부"),
                        fieldWithPath("last").description("마지막 페이지 여부"),
                        fieldWithPath("size").description("페이지 크기"),
                        fieldWithPath("number").description("현재 페이지 번호"),
                        fieldWithPath("numberOfElements").description("현재 페이지 항목 수"),
                        fieldWithPath("empty").description("빈 페이지 여부"),
                        subsectionWithPath("pageable").description("페이지 정보"),
                    )
                )
            )
    }

    @Test
    fun `admin member summary`() {
        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/admin/api/members/summary")
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andDo(
                document(
                    "admin/members-summary",
                    responseFields(
                        fieldWithPath("totalMembers").description("전체 회원 수"),
                        fieldWithPath("newThisWeek").description("이번 주(월요일, Asia/Seoul) 가입자 수"),
                        fieldWithPath("newThisWeekSince").description("이번 주 집계 시작일"),
                        fieldWithPath("active7Days").description("최근 7일 활동 회원 수"),
                        fieldWithPath("active30Days").description("최근 30일 활동 회원 수"),
                        fieldWithPath("suspended").description("이용 정지 회원 수"),
                        fieldWithPath("deletionPending").description("탈퇴 처리 대기 회원 수"),
                    )
                )
            )
    }

    @Test
    fun `admin member detail`() {
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/admin/api/members/{memberId}", TestData.member.id!!)
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andDo(
                document(
                    "admin/members-detail",
                    pathParameters(
                        parameterWithName("memberId").description("상세 조회할 회원 ID")
                    ),
                    responseFields(
                        fieldWithPath("id").description("회원 ID"),
                        fieldWithPath("name").description("회원 이름"),
                        fieldWithPath("email").type(JsonFieldType.STRING).optional().description("이메일"),
                        fieldWithPath("teamId").type(JsonFieldType.NUMBER).optional().description("소속 팀 ID"),
                        fieldWithPath("teamName").type(JsonFieldType.STRING).optional().description("소속 팀 이름"),
                        fieldWithPath("status").description("계정 상태(ACTIVE, DELETION_PENDING, SUSPENDED)"),
                        fieldWithPath("calendarVisibility").description("캘린더 공개 범위"),
                        fieldWithPath("hasProfilePhoto").description("프로필 사진 보유 여부"),
                        fieldWithPath("profilePhotoVersion").description("프로필 사진 버전"),
                        fieldWithPath("serviceAdmin").description("서비스 관리자 여부"),
                        fieldWithPath("teamAdmin").description("팀장 여부"),
                        fieldWithPath("teamManager").description("팀 매니저 여부"),
                        fieldWithPath("auxiliaryAccount").description("보조 계정 여부"),
                        fieldWithPath("hasPassword").description("비밀번호 로그인 가능 여부"),
                        fieldWithPath("canChangePassword").description("관리자가 비밀번호를 변경할 수 있는지 여부"),
                        subsectionWithPath("authProviders").description("연결된 소셜 로그인 제공자 목록"),
                        fieldWithPath("loginMethods").description("로그인 방식 목록(EMAIL 먼저)"),
                        fieldWithPath("createdDate").description("가입 일시"),
                        fieldWithPath("joinedBeforeSignupTracking")
                            .description("가입일 기록 이전에 가입해 가입일이 일괄 채워진 회원인지 여부"),
                        fieldWithPath("lastLoginAt").type(JsonFieldType.STRING).optional()
                            .description("마지막 로그인 시각"),
                        fieldWithPath("lastActiveAt").type(JsonFieldType.STRING).optional()
                            .description("마지막 활동 시각(최대 1시간 단위로 갱신)"),
                        fieldWithPath("activeSessionCount").description("현재 유효한 세션 수"),
                        fieldWithPath("pushEnabledSessionCount").description("푸시 구독이 연결된 세션 수"),
                        fieldWithPath("deletionRequestedAt").type(JsonFieldType.STRING).optional()
                            .description("탈퇴 요청 시각"),
                        subsectionWithPath("deletionJob").type(JsonFieldType.OBJECT).optional()
                            .description("탈퇴 처리 작업 상태"),
                        fieldWithPath("reportsAgainst.totalCount").description("이 회원이 신고된 전체 건수"),
                        fieldWithPath("reportsAgainst.openCount").description("이 회원에 대한 미처리 신고 건수"),
                        fieldWithPath("totalScheduleCount").description("직접 등록한 일정 수"),
                        fieldWithPath("totalTodoCount").description("전체 TODO 수"),
                        fieldWithPath("friendCount").description("친구 수"),
                        fieldWithPath("familyCount").description("가족 표시된 친구 수"),
                        subsectionWithPath("managers").description("이 회원을 관리하는 계정(id, name)"),
                        subsectionWithPath("managedMembers").description("이 회원이 관리하는 계정(id, name)"),
                    )
                )
            )
    }

    @Test
    fun `admin member sessions`() {
        refreshTokenService.createRefreshToken(TestData.member.id!!, "127.0.0.1", "Test-Agent")
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/admin/api/members/{memberId}/sessions", TestData.member.id!!)
                .param("page", "0")
                .param("size", "5")
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.content[0].token").doesNotExist())
            .andDo(
                document(
                    "admin/members-sessions",
                    pathParameters(parameterWithName("memberId").description("회원 ID")),
                    queryParameters(
                        parameterWithName("page").optional().description("페이지 번호(0부터)"),
                        parameterWithName("size").optional().description("페이지 크기(기본 5, 최대 100)"),
                    ),
                    responseFields(
                        fieldWithPath("content").description("유효한 세션, 최근 사용 순"),
                        fieldWithPath("content[].id").description("세션 ID"),
                        fieldWithPath("content[].memberId").description("회원 ID"),
                        fieldWithPath("content[].memberName").description("회원 이름"),
                        fieldWithPath("content[].validUntil").description("만료 시각"),
                        fieldWithPath("content[].createdDate").description("로그인 시각"),
                        fieldWithPath("content[].lastUsed").type(JsonFieldType.STRING).optional()
                            .description("마지막 사용 시각"),
                        fieldWithPath("content[].remoteAddr").type(JsonFieldType.STRING).optional()
                            .description("접속 IP"),
                        subsectionWithPath("content[].userAgent").type(JsonFieldType.OBJECT).optional()
                            .description("User-Agent 정보"),
                        fieldWithPath("content[].clientType").description("클라이언트 종류(BROWSER, IOS_APP)"),
                        fieldWithPath("content[].isCurrentLogin")
                            .description("요청한 관리자의 현재 세션인지 여부"),
                        fieldWithPath("totalPages").description("전체 페이지 수"),
                        fieldWithPath("totalElements").description("전체 세션 수"),
                        fieldWithPath("first").description("첫 페이지 여부"),
                        fieldWithPath("last").description("마지막 페이지 여부"),
                        fieldWithPath("size").description("페이지 크기"),
                        fieldWithPath("number").description("현재 페이지 번호"),
                        fieldWithPath("numberOfElements").description("현재 페이지 항목 수"),
                        fieldWithPath("empty").description("빈 페이지 여부"),
                        subsectionWithPath("pageable").description("페이지 정보"),
                    )
                )
            )
    }

    @Test
    fun `admin ends one member session`() {
        val token = refreshTokenService.createRefreshToken(TestData.member.id!!, "127.0.0.1", "Test-Agent")
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.delete(
                "/admin/api/members/{memberId}/sessions/{sessionId}",
                TestData.member.id!!,
                token.id!!,
            )
                .withAuth(TestData.admin)
        )
            .andExpect(status().isNoContent)
            .andDo(
                document(
                    "admin/members-end-session",
                    pathParameters(
                        parameterWithName("memberId").description("회원 ID"),
                        parameterWithName("sessionId").description("종료할 세션 ID"),
                    )
                )
            )
    }

    @Test
    fun `admin ends every member session`() {
        refreshTokenService.createRefreshToken(TestData.member.id!!, "127.0.0.1", "Test-Agent")
        refreshTokenService.createRefreshToken(TestData.member.id!!, "127.0.0.2", "Test-Agent")
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.delete("/admin/api/members/{memberId}/sessions", TestData.member.id!!)
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.deletedCount").value(2))
            .andDo(
                document(
                    "admin/members-end-all-sessions",
                    pathParameters(parameterWithName("memberId").description("회원 ID")),
                    responseFields(
                        fieldWithPath("deletedCount").description("종료된 세션 수(요청한 관리자의 현재 세션 제외)"),
                    )
                )
            )
    }

    @Test
    fun `admin suspends a member`() {
        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/admin/api/members/{memberId}/suspension", TestData.member.id!!)
                .contentType(MediaType.APPLICATION_JSON)
                .content(objectMapper.writeValueAsString(SuspendMemberRequest(reason = "반복적인 스팸")))
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andDo(
                document(
                    "admin/members-suspend",
                    pathParameters(
                        parameterWithName("memberId").description("이용 정지할 회원 ID")
                    ),
                    requestFields(
                        fieldWithPath("reason").type(JsonFieldType.STRING)
                            .description("정지 사유(필수, 최대 500자). 회원에게는 공개되지 않음"),
                    )
                )
            )
    }

    @Test
    fun `admin lifts a member suspension`() {
        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/admin/api/members/{memberId}/suspension", TestData.member.id!!)
                .contentType(MediaType.APPLICATION_JSON)
                .content(objectMapper.writeValueAsString(SuspendMemberRequest(reason = "반복적인 스팸")))
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)

        mockMvc.perform(
            RestDocumentationRequestBuilders.delete("/admin/api/members/{memberId}/suspension", TestData.member.id!!)
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andDo(
                document(
                    "admin/members-reinstate",
                    pathParameters(
                        parameterWithName("memberId").description("이용 정지를 해제할 회원 ID")
                    )
                )
            )
    }

    @Test
    fun `admin member action history`() {
        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/admin/api/members/{memberId}/suspension", TestData.member.id!!)
                .contentType(MediaType.APPLICATION_JSON)
                .content(objectMapper.writeValueAsString(SuspendMemberRequest(reason = "반복적인 스팸")))
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/admin/api/members/{memberId}/actions", TestData.member.id!!)
                .param("page", "0")
                .param("size", "20")
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.admin)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.content[0].action").value("SUSPEND_MEMBER"))
            .andExpect(jsonPath("$.content[0].reason").value("반복적인 스팸"))
            .andDo(
                document(
                    "admin/members-actions",
                    pathParameters(parameterWithName("memberId").description("회원 ID")),
                    queryParameters(
                        parameterWithName("page").optional().description("페이지 번호(0부터)"),
                        parameterWithName("size").optional().description("페이지 크기(기본 20, 최대 100)"),
                    ),
                    responseFields(
                        fieldWithPath("content").description("이 회원에 대한 관리자 조치, 최신순"),
                        fieldWithPath("content[].id").description("조치 기록 ID"),
                        fieldWithPath("content[].action").description("조치 종류"),
                        fieldWithPath("content[].actor.id").type(JsonFieldType.NUMBER).optional()
                            .description("조치한 관리자 ID(탈퇴 시 null)"),
                        fieldWithPath("content[].actor.name").description("조치 당시 관리자 이름"),
                        fieldWithPath("content[].targetMember.id").type(JsonFieldType.NUMBER).optional()
                            .description("대상 회원 ID(탈퇴 시 null)"),
                        fieldWithPath("content[].targetMember.name").description("조치 당시 대상 회원 이름"),
                        fieldWithPath("content[].reportId").type(JsonFieldType.STRING).optional()
                            .description("관련 신고 ID"),
                        fieldWithPath("content[].reason").type(JsonFieldType.STRING).optional()
                            .description("조치 사유"),
                        subsectionWithPath("content[].details").type(JsonFieldType.OBJECT).optional()
                            .description("조치별 부가 정보"),
                        fieldWithPath("content[].createdAt").description("조치 시각"),
                        fieldWithPath("totalPages").description("전체 페이지 수"),
                        fieldWithPath("totalElements").description("전체 조치 수"),
                        fieldWithPath("first").description("첫 페이지 여부"),
                        fieldWithPath("last").description("마지막 페이지 여부"),
                        fieldWithPath("size").description("페이지 크기"),
                        fieldWithPath("number").description("현재 페이지 번호"),
                        fieldWithPath("numberOfElements").description("현재 페이지 항목 수"),
                        fieldWithPath("empty").description("빈 페이지 여부"),
                        subsectionWithPath("pageable").description("페이지 정보"),
                    )
                )
            )
    }
}
