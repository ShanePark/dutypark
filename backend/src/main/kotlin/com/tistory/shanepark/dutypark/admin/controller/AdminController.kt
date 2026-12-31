package com.tistory.shanepark.dutypark.admin.controller

import com.tistory.shanepark.dutypark.admin.domain.dto.AdminActionLogDto
import com.tistory.shanepark.dutypark.admin.domain.dto.AdminMemberDetailDto
import com.tistory.shanepark.dutypark.admin.domain.dto.AdminMemberDto
import com.tistory.shanepark.dutypark.admin.domain.dto.AdminMemberSearch
import com.tistory.shanepark.dutypark.admin.domain.dto.AdminMemberSummaryDto
import com.tistory.shanepark.dutypark.admin.domain.dto.EndAllSessionsResponse
import com.tistory.shanepark.dutypark.admin.domain.dto.SuspendMemberRequest
import com.tistory.shanepark.dutypark.admin.domain.enums.AdminLoginMethod
import com.tistory.shanepark.dutypark.admin.domain.enums.AdminMemberSort
import com.tistory.shanepark.dutypark.admin.service.AdminService
import com.tistory.shanepark.dutypark.common.domain.dto.PageResponse
import com.tistory.shanepark.dutypark.member.domain.annotation.Login
import com.tistory.shanepark.dutypark.member.domain.enums.MemberStatus
import com.tistory.shanepark.dutypark.member.service.RefreshTokenService
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import com.tistory.shanepark.dutypark.security.domain.dto.RefreshTokenDto
import org.springframework.data.domain.Sort
import org.springframework.format.annotation.DateTimeFormat
import org.springframework.http.HttpStatus
import org.springframework.web.bind.annotation.DeleteMapping
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.ResponseStatus
import org.springframework.web.bind.annotation.RestController
import java.time.LocalDate

@RestController
@RequestMapping("/admin/api/")
class AdminController(
    private val refreshTokenService: RefreshTokenService,
    private val adminService: AdminService,
) {
    @GetMapping("/refresh-tokens")
    fun findAllRefreshTokens(): List<RefreshTokenDto> {
        return refreshTokenService.findAllWithMemberOrderByLastUsedDesc()
    }

    @GetMapping("/members")
    fun findMembers(
        @RequestParam(required = false) q: String?,
        @RequestParam(required = false) keyword: String?,
        @RequestParam(defaultValue = "LAST_ACTIVE") sort: AdminMemberSort,
        @RequestParam(required = false) direction: Sort.Direction?,
        @RequestParam(required = false) status: MemberStatus?,
        @RequestParam(required = false) loginMethod: AdminLoginMethod?,
        @RequestParam(required = false) hasTeam: Boolean?,
        @RequestParam(required = false) activeWithinDays: Int?,
        @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) joinedSince: LocalDate?,
        @RequestParam(defaultValue = "0") page: Int,
        @RequestParam(defaultValue = "20") size: Int,
    ): PageResponse<AdminMemberDto> {
        val search = AdminMemberSearch(
            q = q ?: keyword,
            sort = sort,
            direction = direction,
            status = status,
            loginMethod = loginMethod,
            hasTeam = hasTeam,
            activeWithinDays = activeWithinDays,
            joinedSince = joinedSince,
        )
        return PageResponse(adminService.findMembers(search, page, size))
    }

    @GetMapping("/members/summary")
    fun memberSummary(): AdminMemberSummaryDto {
        return adminService.summary()
    }

    @GetMapping("/members/{memberId}")
    fun findMemberDetail(
        @PathVariable memberId: Long,
    ): AdminMemberDetailDto {
        return adminService.findMemberDetail(memberId)
    }

    @GetMapping("/members/{memberId}/sessions")
    fun findMemberSessions(
        @Login loginMember: LoginMember,
        @PathVariable memberId: Long,
        @RequestParam(defaultValue = "0") page: Int,
        @RequestParam(defaultValue = "5") size: Int,
    ): PageResponse<RefreshTokenDto> {
        return PageResponse(adminService.findSessions(memberId, loginMember, page, size))
    }

    @DeleteMapping("/members/{memberId}/sessions/{sessionId}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    fun endMemberSession(
        @Login loginMember: LoginMember,
        @PathVariable memberId: Long,
        @PathVariable sessionId: Long,
    ) {
        adminService.endSession(memberId, sessionId, loginMember)
    }

    @DeleteMapping("/members/{memberId}/sessions")
    fun endAllMemberSessions(
        @Login loginMember: LoginMember,
        @PathVariable memberId: Long,
    ): EndAllSessionsResponse {
        return EndAllSessionsResponse(adminService.endAllSessions(memberId, loginMember))
    }

    @PostMapping("/members/{memberId}/suspension")
    fun suspendMember(
        @Login loginMember: LoginMember,
        @PathVariable memberId: Long,
        @RequestBody(required = false) request: SuspendMemberRequest?,
    ) {
        adminService.suspendMember(memberId, request?.reason.orEmpty(), loginMember)
    }

    @DeleteMapping("/members/{memberId}/suspension")
    fun reinstateMember(
        @Login loginMember: LoginMember,
        @PathVariable memberId: Long,
    ) {
        adminService.reinstateMember(memberId, loginMember)
    }

    @GetMapping("/members/{memberId}/actions")
    fun findMemberActions(
        @PathVariable memberId: Long,
        @RequestParam(defaultValue = "0") page: Int,
        @RequestParam(defaultValue = "20") size: Int,
    ): PageResponse<AdminActionLogDto> {
        return PageResponse(adminService.findActions(memberId, page, size))
    }

}
