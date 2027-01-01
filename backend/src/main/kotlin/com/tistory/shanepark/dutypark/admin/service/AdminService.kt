package com.tistory.shanepark.dutypark.admin.service

import com.tistory.shanepark.dutypark.admin.domain.dto.AdminActionLogDto
import com.tistory.shanepark.dutypark.admin.domain.dto.AdminDeletionJobDto
import com.tistory.shanepark.dutypark.admin.domain.dto.AdminMemberDetailDto
import com.tistory.shanepark.dutypark.admin.domain.dto.AdminMemberDto
import com.tistory.shanepark.dutypark.admin.domain.dto.AdminMemberRefDto
import com.tistory.shanepark.dutypark.admin.domain.dto.AdminMemberSearch
import com.tistory.shanepark.dutypark.admin.domain.dto.AdminMemberSummaryDto
import com.tistory.shanepark.dutypark.admin.domain.dto.AdminReportsAgainstDto
import com.tistory.shanepark.dutypark.admin.domain.enums.AdminActionType
import com.tistory.shanepark.dutypark.admin.domain.enums.AdminLoginMethod
import com.tistory.shanepark.dutypark.admin.exception.AdminConflictException
import com.tistory.shanepark.dutypark.admin.repository.AdminMemberSpecifications
import com.tistory.shanepark.dutypark.common.config.logger
import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException
import com.tistory.shanepark.dutypark.common.exceptions.ForbiddenException
import com.tistory.shanepark.dutypark.common.logging.auditChangeAfterCommit
import com.tistory.shanepark.dutypark.common.logging.auditEventAfterCommit
import com.tistory.shanepark.dutypark.common.logging.toAuditActor
import com.tistory.shanepark.dutypark.member.accountdeletion.repository.AccountDeletionJobRepository
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.domain.enums.MemberStatus
import com.tistory.shanepark.dutypark.member.domain.enums.SsoType
import com.tistory.shanepark.dutypark.member.exception.MemberSuspensionException
import com.tistory.shanepark.dutypark.member.repository.FriendRelationRepository
import com.tistory.shanepark.dutypark.member.repository.MemberManagerRepository
import com.tistory.shanepark.dutypark.member.repository.MemberRepository
import com.tistory.shanepark.dutypark.member.repository.RefreshTokenRepository
import com.tistory.shanepark.dutypark.member.service.MemberSocialAccountService
import com.tistory.shanepark.dutypark.member.service.RefreshTokenService
import com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus
import com.tistory.shanepark.dutypark.report.repository.ContentReportRepository
import com.tistory.shanepark.dutypark.schedule.repository.ScheduleRepository
import com.tistory.shanepark.dutypark.security.config.DutyparkProperties
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import com.tistory.shanepark.dutypark.security.domain.dto.RefreshTokenDto
import com.tistory.shanepark.dutypark.todo.repository.TodoRepository
import org.springframework.data.domain.Page
import org.springframework.data.domain.PageRequest
import org.springframework.data.domain.Pageable
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import java.time.Clock
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.temporal.TemporalAdjusters
import java.util.UUID

@Service
@Transactional(readOnly = true)
class AdminService(
    private val memberRepository: MemberRepository,
    private val refreshTokenRepository: RefreshTokenRepository,
    private val scheduleRepository: ScheduleRepository,
    private val todoRepository: TodoRepository,
    private val friendRelationRepository: FriendRelationRepository,
    private val memberManagerRepository: MemberManagerRepository,
    private val memberSocialAccountService: MemberSocialAccountService,
    private val refreshTokenService: RefreshTokenService,
    private val dutyparkProperties: DutyparkProperties,
    private val adminActionLogService: AdminActionLogService,
    private val contentReportRepository: ContentReportRepository,
    private val accountDeletionJobRepository: AccountDeletionJobRepository,
    private val signupTrackingBoundary: SignupTrackingBoundary,
    private val clock: Clock,
) {

    private val log = logger()

    fun findMembers(search: AdminMemberSearch, page: Int, size: Int): Page<AdminMemberDto> {
        if (page < 0 || size !in 1..MAX_PAGE_SIZE) throw BadRequestException()
        val activeWithinDays = search.activeWithinDays
        if (activeWithinDays != null && activeWithinDays !in 1..AdminMemberSearch.ACTIVE_WITHIN_DAYS_MAX) {
            throw BadRequestException()
        }
        val specifications = AdminMemberSpecifications(
            search = search,
            activeSince = activeWithinDays?.let { now().minusDays(it.toLong()) },
            joinedSince = search.joinedSince?.let(::startOfSeoulDay),
        )
        val members = memberRepository.findAll(specifications.list(), specifications.count(), PageRequest.of(page, size))

        val memberIds = members.content.mapNotNull { it.id }
        val providersByMemberId = memberSocialAccountService.findProviderMapByMemberIds(memberIds)
        val sessionCounts = if (memberIds.isEmpty()) {
            emptyMap()
        } else {
            refreshTokenRepository.countValidByMemberIds(memberIds, LocalDateTime.now())
                .associate { it.memberId to it.sessionCount }
        }

        return members.map { member ->
            val memberId = member.id!!
            val providers = providersByMemberId[memberId].orEmpty().keys
            AdminMemberDto(
                id = memberId,
                name = member.name,
                email = member.email,
                status = member.status,
                teamId = member.team?.id,
                teamName = member.team?.name,
                hasProfilePhoto = member.hasProfilePhoto(),
                profilePhotoVersion = member.profilePhotoVersion,
                loginMethods = AdminLoginMethod.of(hasEmailLogin(member), providers),
                auxiliaryAccount = isAuxiliary(member, providers),
                serviceAdmin = isServiceAdmin(member),
                createdDate = member.createdDate,
                joinedBeforeSignupTracking = signupTrackingBoundary.isBeforeTracking(member.createdDate),
                lastLoginAt = member.lastLoginAt,
                lastActiveAt = member.lastActiveAt,
                activeSessionCount = sessionCounts[memberId] ?: 0,
            )
        }
    }

    fun summary(): AdminMemberSummaryDto {
        val now = now()
        val weekStart = LocalDate.now(clock.withZone(SEOUL)).with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
        return AdminMemberSummaryDto(
            totalMembers = memberRepository.count(),
            newThisWeek = memberRepository.countByCreatedDateGreaterThanEqual(startOfSeoulDay(weekStart)),
            newThisWeekSince = weekStart,
            active7Days = memberRepository.countByLastActiveAtGreaterThanEqual(now.minusDays(7)),
            active30Days = memberRepository.countByLastActiveAtGreaterThanEqual(now.minusDays(30)),
            suspended = memberRepository.countByStatus(MemberStatus.SUSPENDED),
            deletionPending = memberRepository.countByStatus(MemberStatus.DELETION_PENDING),
        )
    }

    fun findMemberDetail(memberId: Long): AdminMemberDetailDto {
        val member = memberRepository.findMemberWithTeam(memberId).orElseThrow()
        val providers = memberSocialAccountService.findProviderMapByMemberIds(setOf(memberId))[memberId].orEmpty().keys
        val activeTokens = refreshTokenRepository.findAllByMemberIdOrderByLastUsedDesc(memberId).filter { it.isValid() }
        val team = member.team

        return AdminMemberDetailDto(
            id = memberId,
            name = member.name,
            email = member.email,
            teamId = team?.id,
            teamName = team?.name,
            status = member.status,
            calendarVisibility = member.calendarVisibility,
            hasProfilePhoto = member.hasProfilePhoto(),
            profilePhotoVersion = member.profilePhotoVersion,
            serviceAdmin = isServiceAdmin(member),
            teamAdmin = team?.isAdmin(memberId) == true,
            teamManager = team?.managers?.any { it.member.id == memberId } == true,
            auxiliaryAccount = isAuxiliary(member, providers),
            hasPassword = member.password != null,
            canChangePassword = hasEmailLogin(member),
            authProviders = providers.sortedBy(SsoType::name).map(SsoType::name),
            loginMethods = AdminLoginMethod.of(hasEmailLogin(member), providers),
            createdDate = member.createdDate,
            joinedBeforeSignupTracking = signupTrackingBoundary.isBeforeTracking(member.createdDate),
            lastLoginAt = member.lastLoginAt,
            lastActiveAt = member.lastActiveAt,
            activeSessionCount = activeTokens.size,
            pushEnabledSessionCount = activeTokens.count { it.hasPushSubscription() },
            deletionRequestedAt = member.deletionRequestedAt,
            deletionJob = accountDeletionJobRepository.findByRootMemberId(memberId)?.let(AdminDeletionJobDto::of),
            reportsAgainst = AdminReportsAgainstDto(
                totalCount = contentReportRepository.countByReportedMemberId(memberId),
                openCount = contentReportRepository.countByReportedMemberIdAndStatus(memberId, ReportStatus.OPEN),
            ),
            totalScheduleCount = scheduleRepository.countByMemberId(memberId),
            totalTodoCount = todoRepository.countByMemberId(memberId),
            friendCount = friendRelationRepository.countByMemberId(memberId),
            familyCount = friendRelationRepository.countByMemberIdAndIsFamilyTrue(memberId),
            managers = memberManagerRepository.findAllByManaged(member)
                .map { AdminMemberRefDto(it.manager.id!!, it.manager.name) }
                .sortedBy { it.name },
            managedMembers = memberManagerRepository.findAllByManager(member)
                .map { AdminMemberRefDto(it.managed.id!!, it.managed.name) }
                .sortedBy { it.name },
        )
    }

    fun findSessions(memberId: Long, actor: LoginMember, page: Int, size: Int): Page<RefreshTokenDto> {
        if (page < 0 || size !in 1..MAX_PAGE_SIZE) throw BadRequestException()
        if (!memberRepository.existsById(memberId)) throw NoSuchElementException()
        return refreshTokenRepository.findValidByMemberId(memberId, LocalDateTime.now(), PageRequest.of(page, size))
            .map { RefreshTokenDto.of(it, isCurrentLogin = it.id == actor.sessionId) }
    }

    @Transactional
    fun endSession(memberId: Long, sessionId: Long, actor: LoginMember) {
        val member = memberRepository.findById(memberId).orElseThrow()
        val session = refreshTokenRepository.findByIdAndMemberId(sessionId, memberId) ?: throw NoSuchElementException()
        if (session.id == actor.sessionId) throw AdminConflictException("admin.session.current")

        refreshTokenRepository.delete(session)
        adminActionLogService.record(
            actor = actor,
            action = AdminActionType.END_SESSION,
            targetMember = member,
            details = mapOf("sessionId" to sessionId, "clientType" to session.clientType.name),
        )
        log.auditEventAfterCommit(
            event = "auth.refresh_token.deleted",
            actor = actor.toAuditActor(),
            target = memberTarget(member),
            details = mapOf("refreshTokenId" to sessionId, "reason" to "admin_revoked_session"),
        )
    }

    @Transactional
    fun endAllSessions(memberId: Long, actor: LoginMember): Int {
        val member = memberRepository.findById(memberId).orElseThrow()
        val sessions = refreshTokenRepository.findAllByMember(member).filter { it.id != actor.sessionId }
        refreshTokenRepository.deleteAll(sessions)
        adminActionLogService.record(
            actor = actor,
            action = AdminActionType.END_ALL_SESSIONS,
            targetMember = member,
            details = mapOf("deletedCount" to sessions.size),
        )
        log.auditEventAfterCommit(
            event = "auth.refresh_tokens.revoked_all",
            actor = actor.toAuditActor(),
            target = memberTarget(member),
            details = mapOf("count" to sessions.size, "reason" to "admin_revoked_sessions"),
        )
        return sessions.size
    }

    /** Throws when [actor] may not suspend [member]. Callers run this before any other side effect. */
    fun checkSuspendable(member: Member, actor: LoginMember) {
        if (member.id == actor.id) throw ForbiddenException("admin.suspend.self")
        if (isServiceAdmin(member)) throw ForbiddenException("admin.suspend.admin")
        if (member.status == MemberStatus.DELETION_PENDING) {
            throw MemberSuspensionException("member.suspend.deletionPending")
        }
    }

    /** Returns true when this call suspended the member, false when it was already suspended. */
    @Transactional
    fun suspendMember(memberId: Long, reason: String, actor: LoginMember, reportId: UUID? = null): Boolean {
        val normalizedReason = reason.trim()
        if (normalizedReason.isEmpty()) throw BadRequestException("admin.suspend.reasonRequired")
        if (normalizedReason.length > SUSPEND_REASON_MAX_LENGTH) throw BadRequestException("admin.suspend.reasonTooLong")

        val member = memberRepository.findMemberWithTeamForUpdate(memberId).orElseThrow()
        checkSuspendable(member, actor)
        if (member.status == MemberStatus.SUSPENDED) return false

        val previousStatus = member.status
        member.suspend()
        refreshTokenService.revokeAllRefreshTokensByMember(
            member = member,
            actor = actor,
            reason = "account_suspension",
        )
        adminActionLogService.record(
            actor = actor,
            action = AdminActionType.SUSPEND_MEMBER,
            targetMember = member,
            reportId = reportId,
            reason = normalizedReason,
            details = mapOf("previousStatus" to previousStatus.name),
        )
        log.auditChangeAfterCommit(
            "member.suspended", actor.toAuditActor(),
            target = mapOf("memberId" to memberId, "memberName" to member.name),
            before = mapOf("status" to previousStatus),
            after = mapOf("status" to member.status),
        )
        return true
    }

    @Transactional
    fun reinstateMember(memberId: Long, actor: LoginMember) {
        val member = memberRepository.findMemberWithTeamForUpdate(memberId).orElseThrow()
        if (member.status != MemberStatus.SUSPENDED) {
            return
        }
        member.reinstate()
        adminActionLogService.record(
            actor = actor,
            action = AdminActionType.UNSUSPEND_MEMBER,
            targetMember = member,
            details = mapOf("previousStatus" to MemberStatus.SUSPENDED.name),
        )
        log.auditChangeAfterCommit(
            "member.reinstated", actor.toAuditActor(),
            target = mapOf("memberId" to memberId, "memberName" to member.name),
            before = mapOf("status" to MemberStatus.SUSPENDED),
            after = mapOf("status" to member.status),
        )
    }

    fun findActions(memberId: Long, page: Int, size: Int): Page<AdminActionLogDto> {
        if (page < 0 || size !in 1..MAX_PAGE_SIZE) throw BadRequestException()
        if (!memberRepository.existsById(memberId)) throw NoSuchElementException()
        return adminActionLogService.findByTargetMember(memberId, PageRequest.of(page, size))
    }

    fun isServiceAdmin(member: Member): Boolean = member.email?.let(dutyparkProperties.adminEmails::contains) == true

    private fun hasEmailLogin(member: Member): Boolean = member.email != null && member.password != null

    private fun isAuxiliary(member: Member, providers: Collection<SsoType>): Boolean =
        member.email == null && member.password == null && providers.isEmpty()

    private fun now(): LocalDateTime = LocalDateTime.now(clock.withZone(ZoneId.systemDefault()))

    /** Member timestamps are server-local, while admin day boundaries follow Korea time. */
    private fun startOfSeoulDay(date: LocalDate): LocalDateTime =
        date.atStartOfDay(SEOUL).withZoneSameInstant(ZoneId.systemDefault()).toLocalDateTime()

    private fun memberTarget(member: Member): Map<String, Any?> =
        mapOf("type" to "Member", "id" to member.id, "name" to member.name)

    companion object {
        const val MAX_PAGE_SIZE = 100
        const val SUSPEND_REASON_MAX_LENGTH = 500
        private val SEOUL: ZoneId = ZoneId.of("Asia/Seoul")
    }
}
