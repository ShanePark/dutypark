package com.tistory.shanepark.dutypark.duty.service

import com.tistory.shanepark.dutypark.common.config.logger
import com.tistory.shanepark.dutypark.common.logging.auditEventAfterCommit
import com.tistory.shanepark.dutypark.common.logging.auditChangeAfterCommit
import com.tistory.shanepark.dutypark.common.logging.toAuditActor
import com.tistory.shanepark.dutypark.common.domain.dto.CalendarView
import com.tistory.shanepark.dutypark.duty.domain.dto.DutyDto
import com.tistory.shanepark.dutypark.duty.domain.dto.DutySource
import com.tistory.shanepark.dutypark.duty.domain.dto.DutyUpdateDto
import com.tistory.shanepark.dutypark.duty.domain.dto.OtherDutyResponse
import com.tistory.shanepark.dutypark.duty.domain.entity.Duty
import com.tistory.shanepark.dutypark.duty.domain.entity.DutyType
import com.tistory.shanepark.dutypark.duty.repository.DutyRepository
import com.tistory.shanepark.dutypark.duty.repository.DutyTypeRepository
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.repository.MemberRepository
import com.tistory.shanepark.dutypark.member.service.FriendService
import com.tistory.shanepark.dutypark.member.service.MemberService
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import com.tistory.shanepark.dutypark.team.domain.entity.Team
import com.tistory.shanepark.dutypark.team.repository.TeamRepository
import jakarta.persistence.EntityManager
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Isolation
import org.springframework.transaction.annotation.Transactional
import java.time.LocalDate
import java.time.LocalDate.of
import java.time.YearMonth

@Service
@Transactional
class DutyService(
    private val dutyRepository: DutyRepository,
    private val dutyTypeRepository: DutyTypeRepository,
    private val memberRepository: MemberRepository,
    private val friendService: FriendService,
    private val memberService: MemberService,
    private val dutyResolver: DutyResolver,
    private val teamRepository: TeamRepository,
    private val entityManager: EntityManager,
) {
    private val log = logger()

    @Transactional(timeout = 20)
    fun update(dutyUpdateDto: DutyUpdateDto, actor: LoginMember? = null) {
        val member = memberRepository.findMemberWithTeamForUpdate(dutyUpdateDto.memberId).orElseThrow()
        val dutyType: DutyType? = dutyUpdateDto.dutyTypeId?.let {
            dutyTypeRepository.findById(it).orElseThrow()
        }
        validateDutyType(member, dutyType)

        val existing = dutyRepository.findByMemberAndDutyDate(
            member = member,
            dutyDate = of(dutyUpdateDto.year, dutyUpdateDto.month, dutyUpdateDto.day)
        )
        val before = mapOf("dutyTypeId" to existing?.dutyType?.id, "manualOverride" to existing?.manualOverride,
            "teamId" to existing?.teamId)
        val duty = existing ?: dutyRepository.save(
            Duty(
                member = member,
                dutyDate = YearMonth.of(dutyUpdateDto.year, dutyUpdateDto.month).atDay(dutyUpdateDto.day),
                dutyType = dutyType
            )
        )
        duty.dutyType = dutyType
        duty.teamId = member.team?.id
        duty.manualOverride = true
        log.auditChangeAfterCommit("duty.updated", actor?.toAuditActor(),
            mapOf("memberId" to member.id, "dutyId" to duty.id, "date" to duty.dutyDate), before,
            mapOf("dutyTypeId" to duty.dutyType?.id, "manualOverride" to duty.manualOverride, "teamId" to duty.teamId))
    }

    fun canEdit(loginMember: LoginMember, memberId: Long): Boolean {
        val member = memberRepository.findMemberWithTeam(memberId).orElseThrow()

        return member.isEquals(loginMember)
                || memberService.canManageTeam(loginMember = loginMember, team = member.team)
                || memberService.isManager(isManager = loginMember, target = member)
    }

    // READ_COMMITTED: under MySQL's default REPEATABLE READ the post-lock re-resolve would still read the
    // pre-lock snapshot, miss rows a concurrent lookup just committed and materialize the month twice.
    @Transactional(timeout = 20, isolation = Isolation.READ_COMMITTED)
    fun getDuties(memberId: Long, year: Int, month: Int, loginMember: LoginMember?): List<DutyDto> {
        val preview = memberRepository.findMemberWithTeam(memberId).orElseThrow()
        friendService.checkVisibility(loginMember, preview)

        val isSelf = loginMember?.id == memberId
        val calendarView = CalendarView(year = year, month = month)
        val previewTeam = preview.team
            ?: return if (isSelf) teamlessHistory(preview, calendarView.dates) else emptyList()
        val previewDuties = dutyResolver.resolve(preview, calendarView.dates)
        if (previewDuties.none { !it.persisted && it.source == DutySource.PATTERN }) {
            return present(previewDuties, previewTeam, isSelf)
        }

        teamRepository.findByIdForShare(requireNotNull(previewTeam.id)).orElseThrow()
        val member = memberRepository.findMemberWithTeamForUpdate(memberId).orElseThrow()
        // The lock query hands back the instance cached by the preview; reload it so a team change
        // committed in between is not hidden behind stale state.
        entityManager.refresh(member)
        // Visibility was checked against the preview; a team change may have changed who can see this member.
        if (!isSelf && member.team?.id != previewTeam.id) {
            friendService.checkVisibility(loginMember, member)
        }
        val team = member.team
            ?: return if (isSelf) teamlessHistory(member, calendarView.dates) else emptyList()
        val resolvedDuties = dutyResolver.resolve(member, calendarView.dates)
        if (team.id != previewTeam.id) {
            // The share lock guards the previous team only; leave materialization to the next lookup.
            return present(resolvedDuties, team, isSelf)
        }
        val automaticDuties = resolvedDuties
            .filter { !it.persisted && it.source == DutySource.PATTERN }
            .map { resolved ->
                Duty(
                    member = member,
                    dutyDate = resolved.date,
                    dutyType = resolved.dutyType,
                    teamId = resolved.sourceTeamId ?: team.id,
                    manualOverride = false,
                )
            }
        dutyRepository.saveAll(automaticDuties)

        return present(resolvedDuties, team, isSelf)
    }

    /** Only the member sees records kept from earlier teams or teamless periods; others see the current team's. */
    private fun present(resolvedDuties: List<ResolvedDuty>, team: Team, isSelf: Boolean): List<DutyDto> {
        if (!isSelf) {
            return resolvedDuties.map { resolved ->
                if (resolved.source == DutySource.DEFAULT_OFF || resolved.sourceTeamId == team.id) {
                    resolved.toDto(team)
                } else {
                    DutyDto.offDuty(resolved.date, team)
                }
            }
        }
        val sourceTeams = sourceTeams(resolvedDuties, team)
        return resolvedDuties.map { resolved ->
            resolved.toDto(resolved.sourceTeamId?.let(sourceTeams::get) ?: team)
        }
    }

    /** A teamless member keeps their recorded past; days without a record are omitted rather than invented. */
    private fun teamlessHistory(member: Member, dates: List<LocalDate>): List<DutyDto> {
        val recorded = dutyResolver.resolve(member, dates)
            .filter { it.persisted || it.source == DutySource.PATTERN }
        val sourceTeams = sourceTeams(recorded, currentTeam = null)
        return recorded.map { resolved -> resolved.toDto(resolved.sourceTeamId?.let(sourceTeams::get)) }
    }

    private fun sourceTeams(resolvedDuties: List<ResolvedDuty>, currentTeam: Team?): Map<Long, Team> {
        val ids = resolvedDuties.mapNotNull { it.sourceTeamId }.toSet() - setOfNotNull(currentTeam?.id)
        val teams = if (ids.isEmpty()) emptyList() else teamRepository.findAllById(ids)
        return (teams + listOfNotNull(currentTeam)).associateBy { requireNotNull(it.id) }
    }

    @Transactional(timeout = 20)
    fun resetOverride(memberId: Long, date: LocalDate, actor: LoginMember? = null) {
        val member = memberRepository.findMemberWithTeamForUpdate(memberId).orElseThrow()
        val deletedCount = dutyRepository.deleteByMemberAndDutyDate(member, date)
        if (deletedCount > 0) {
            log.auditEventAfterCommit("duty.override_reset", actor?.toAuditActor(),
                mapOf("memberId" to memberId, "date" to date), mapOf("deletedCount" to deletedCount))
        }
    }

    private fun validateDutyType(member: Member, dutyType: DutyType?) {
        if (dutyType == null) return
        if (dutyType.team.id != member.team?.id || dutyType.hidden) {
            throw IllegalArgumentException("duty.type.invalid")
        }
    }

    /** [team] supplies the OFF labels; null only for teamless-era records with no team to name them. */
    private fun ResolvedDuty.toDto(team: Team?): DutyDto {
        val resolvedDutyType = dutyType
        if (resolvedDutyType == null) {
            return team?.let { DutyDto.offDuty(date, it, source) }
                ?: DutyDto(date.year, date.monthValue, date.dayOfMonth, null, null, isOff = true, source = source)
        }
        return DutyDto(
            year = date.year,
            month = date.monthValue,
            day = date.dayOfMonth,
            dutyType = resolvedDutyType.name,
            dutyColor = resolvedDutyType.color,
            isOff = false,
            dutyTypeId = resolvedDutyType.id,
            source = source,
            dutyAbbreviation = resolvedDutyType.shortName,
        )
    }

    // Same isolation as getDuties, which joins this transaction for every requested member.
    @Transactional(timeout = 25, isolation = Isolation.READ_COMMITTED)
    fun getOtherDuties(
        loginMember: LoginMember,
        memberIds: List<Long>,
        year: Int, month: Int
    ): List<OtherDutyResponse> {
        val responsesByMemberId = memberIds.distinct().sorted().mapNotNull { id ->
            val member = memberRepository.findById(id).orElseThrow()
            val rawDuties = getDuties(memberId = id, year = year, month = month, loginMember = loginMember)
            val team = member.team ?: return@mapNotNull null
            val duties = rawDuties.map {
                if (it.dutyType.isNullOrBlank()) {
                    it.copy(dutyType = team.defaultDutyName, dutyColor = team.defaultDutyColor, dutyAbbreviation = team.defaultDutyShortName)
                } else it
            }
            OtherDutyResponse(
                memberId = member.id!!,
                name = member.name,
                hasProfilePhoto = member.hasProfilePhoto(),
                profilePhotoVersion = member.profilePhotoVersion,
                duties = duties
            )
        }.associateBy { it.memberId }
        return memberIds.mapNotNull { responsesByMemberId[it] }
    }

}
