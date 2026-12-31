package com.tistory.shanepark.dutypark.team.service

import com.tistory.shanepark.dutypark.common.logging.auditEventAfterCommit
import com.tistory.shanepark.dutypark.common.domain.dto.CalendarView
import com.tistory.shanepark.dutypark.duty.domain.DutyColorPalette
import com.tistory.shanepark.dutypark.common.config.logger
import com.tistory.shanepark.dutypark.common.exceptions.ForbiddenException
import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException
import com.tistory.shanepark.dutypark.common.logging.auditChangeAfterCommit
import com.tistory.shanepark.dutypark.common.logging.toAuditActor
import com.tistory.shanepark.dutypark.duty.batch.domain.DutyBatchTemplate
import com.tistory.shanepark.dutypark.duty.domain.dto.DutyByShift
import com.tistory.shanepark.dutypark.duty.repository.DutyRepository
import com.tistory.shanepark.dutypark.duty.repository.DutyTypeRepository
import com.tistory.shanepark.dutypark.duty.service.DutyPatternService
import com.tistory.shanepark.dutypark.duty.service.DutyResolver
import com.tistory.shanepark.dutypark.member.block.service.BlockService
import com.tistory.shanepark.dutypark.member.domain.dto.toMemberPreviewDto
import com.tistory.shanepark.dutypark.member.repository.MemberRepository
import com.tistory.shanepark.dutypark.notification.domain.entity.Notification
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationReferenceType
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationType
import com.tistory.shanepark.dutypark.notification.domain.payload.NotificationActorSnapshot
import com.tistory.shanepark.dutypark.notification.domain.payload.TeamInviteReceivedPayload
import com.tistory.shanepark.dutypark.notification.domain.repository.NotificationRepository
import com.tistory.shanepark.dutypark.notification.event.TeamInviteNotificationPersistedEvent
import com.tistory.shanepark.dutypark.notification.service.NotificationService
import com.tistory.shanepark.dutypark.publiccontent.service.PublicContentService
import com.tistory.shanepark.dutypark.security.config.DutyparkProperties
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import com.tistory.shanepark.dutypark.team.domain.dto.*
import com.tistory.shanepark.dutypark.duty.domain.DutyAbbreviation
import com.tistory.shanepark.dutypark.team.domain.entity.Team
import com.tistory.shanepark.dutypark.team.repository.TeamRepository
import org.springframework.context.ApplicationEventPublisher
import org.springframework.data.domain.Page
import org.springframework.data.domain.Pageable
import org.springframework.dao.DataIntegrityViolationException
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import java.time.LocalDate
import java.util.UUID

@Service
@Transactional
class TeamService(
    private val teamRepository: TeamRepository,
    private val dutyTypeRepository: DutyTypeRepository,
    private val dutyRepository: DutyRepository,
    private val memberRepository: MemberRepository,
    private val dutyPatternService: DutyPatternService,
    private val dutyResolver: DutyResolver,
    private val publicContentService: PublicContentService,
    private val blockService: BlockService,
    private val notificationService: NotificationService,
    private val notificationRepository: NotificationRepository,
    private val dutyparkProperties: DutyparkProperties,
    private val eventPublisher: ApplicationEventPublisher,
) {
    private val log = logger()

    @Transactional(readOnly = true)
    fun findAllWithMemberCount(pageable: Pageable, keyword: String = ""): Page<SimpleTeamDto> {
        return teamRepository.findAllWithMemberCount(pageable = pageable, keyword = keyword)
    }

    @Transactional(readOnly = true)
    fun findByIdWithMembersAndDutyTypes(id: Long): TeamDto {
        val withMembers = teamRepository.findByIdWithMembers(id).orElseThrow()
        val withDutyTypes = teamRepository.findByIdWithDutyTypes(id).orElseThrow()

        return TeamDto.of(
            team = withMembers,
            members = withMembers.members,
            dutyTypes = withDutyTypes.dutyTypes,
            includeHiddenDutyTypes = true,
        )
    }

    @Transactional(readOnly = true)
    fun findByIdWithDutyTypes(id: Long): TeamDto {
        val withDutyTypes = teamRepository.findByIdWithDutyTypes(id).orElseThrow()
        return TeamDto.of(
            team = withDutyTypes,
            members = emptyList(),
            dutyTypes = withDutyTypes.dutyTypes
        )
    }

    fun create(teamCreateDto: TeamCreateDto, actor: LoginMember? = null): TeamDto {
        Team(teamCreateDto.name).let {
            it.description = teamCreateDto.description
            teamRepository.save(it)
            log.auditEventAfterCommit("team.created", actor?.toAuditActor(), teamAuditTarget(it))
            return TeamDto.ofSimple(it)
        }
    }

    fun create(loginMember: LoginMember, teamCreateDto: TeamCreateDto): TeamDto {
        val member = memberRepository.findMemberWithTeamForUpdate(loginMember.id).orElseThrow()
        if (member.team != null) {
            throw BadRequestException("team.member.alreadyAssigned")
        }
        val normalizedName = teamCreateDto.name.trim()
        if (normalizedName.length < 2 || normalizedName.length > 20) {
            throw BadRequestException("team.name.length")
        }
        publicContentService.validateContent(normalizedName)
        teamCreateDto.description.takeIf(String::isNotBlank)?.let(publicContentService::validateContent)
        if (isDuplicated(normalizedName)) {
            throw BadRequestException("team.name.duplicated")
        }

        val team = Team(normalizedName).also {
            it.description = teamCreateDto.description
        }

        return try {
            val savedTeam = teamRepository.saveAndFlush(team)
            savedTeam.addMember(member)
            savedTeam.changeAdmin(member)
            val initialWorkDutyType = savedTeam.addDutyType(
                dutyName = INITIAL_WORK_DUTY_NAME,
                dutyColor = INITIAL_WORK_DUTY_COLOR,
            )
            dutyTypeRepository.saveAndFlush(initialWorkDutyType)
            log.auditEventAfterCommit("team.created", loginMember.toAuditActor(), teamAuditTarget(savedTeam),
                mapOf("creatorId" to member.id, "initialDutyTypeId" to initialWorkDutyType.id))
            TeamDto.of(
                team = savedTeam,
                members = emptyList(),
                dutyTypes = listOf(initialWorkDutyType),
            )
        } catch (_: DataIntegrityViolationException) {
            throw BadRequestException("team.name.duplicated")
        }
    }

    fun delete(id: Long, actor: LoginMember? = null) {
        val team = teamRepository.findById(id).orElseThrow()
        if (team.members.isNotEmpty()) {
            throw BadRequestException("team.delete.membersExist")
        }

        dutyPatternService.deleteHistoryForTeam(team)
        dutyRepository.deleteAllByTeamId(requireNotNull(team.id))
        dutyRepository.deleteAllByDutyTypeIn(team.dutyTypes)
        teamRepository.deleteById(id)
        log.auditEventAfterCommit("team.deleted", actor?.toAuditActor(), teamAuditTarget(team))
    }

    fun isDuplicated(name: String): Boolean {
        return teamRepository.findByName(name) != null
    }

    private companion object {
        const val INITIAL_WORK_DUTY_NAME = "WORK"
        const val INITIAL_WORK_DUTY_COLOR = DutyColorPalette.DEFAULT_COLOR
        const val INVITATION_EXPIRED = "team.invite.expired"
    }

    fun inviteMember(teamId: Long, memberId: Long, actor: LoginMember) {
        // The team row lock serializes invitations so concurrent requests cannot duplicate a pending one.
        val team = teamRepository.findByIdForUpdate(teamId).orElseThrow()
        if (!actor.isAdmin && !team.isManager(actor)) {
            throw ForbiddenException("team.manage.forbidden")
        }
        val member = memberRepository.findById(memberId).orElseThrow()

        if (member.team != null) {
            throw BadRequestException("team.member.alreadyAssigned")
        }
        if (blockService.isBlockedEitherWay(actor.id, memberId)) {
            throw BadRequestException("team.member.blocked")
        }
        val teamReference = requireNotNull(team.id).toString()
        if (notificationRepository.existsByMemberIdAndTypeAndReferenceTypeAndReferenceId(
                memberId, NotificationType.TEAM_INVITE_RECEIVED, NotificationReferenceType.TEAM, teamReference,
            )
        ) {
            return
        }
        val inviter = memberRepository.findById(actor.id).orElseThrow()
        val payload = TeamInviteReceivedPayload(
            actor = NotificationActorSnapshot(
                name = inviter.name,
                hasProfilePhoto = inviter.hasProfilePhoto(),
                profilePhotoVersion = inviter.profilePhotoVersion,
            ),
            teamName = team.name,
        )
        val invitation = notificationService.createNotification(
            memberId = memberId,
            type = NotificationType.TEAM_INVITE_RECEIVED,
            actorId = actor.id,
            referenceType = NotificationReferenceType.TEAM,
            referenceId = teamReference,
            payload = payload,
        )
        invitation?.let { eventPublisher.publishEvent(TeamInviteNotificationPersistedEvent(it.id, payload)) }
        log.auditEventAfterCommit("team.member_invited", actor.toAuditActor(), teamAuditTarget(team),
            mapOf("memberId" to member.id, "memberName" to member.name, "notificationId" to invitation?.id))
    }

    fun acceptInvitation(notificationId: UUID, login: LoginMember) {
        // Lock the recipient first, then the invitation: concurrent accepts of any invitations serialize here,
        // and a replayed or raced accept finds the invitation already deleted.
        val member = memberRepository.findMemberWithTeamForUpdate(login.id).orElseThrow()
        val invitation = lockInvitation(login.id, notificationId)

        if (member.team != null) {
            throw BadRequestException("team.member.alreadyAssigned")
        }
        val team = invitation.referenceId?.toLongOrNull()?.let { teamRepository.findById(it).orElse(null) }
            ?: throw BadRequestException(INVITATION_EXPIRED)
        val inviterId = invitation.actorId ?: throw BadRequestException(INVITATION_EXPIRED)
        if (!canStillInvite(team, inviterId)) {
            throw BadRequestException(INVITATION_EXPIRED)
        }
        if (blockService.isBlockedEitherWay(inviterId, login.id)) {
            throw BadRequestException("team.member.blocked")
        }
        // A manager row must never outlive membership; clear any stale one before joining.
        team.managers.removeIf { it.member.id == member.id }
        team.addMember(member)
        notificationRepository.delete(invitation)
        log.auditEventAfterCommit("team.invite_accepted", login.toAuditActor(), teamAuditTarget(team),
            mapOf("memberId" to member.id, "inviterId" to inviterId, "notificationId" to notificationId))
    }

    fun rejectInvitation(notificationId: UUID, login: LoginMember) {
        val invitation = lockInvitation(login.id, notificationId)
        notificationRepository.delete(invitation)
        log.auditEventAfterCommit("team.invite_rejected", login.toAuditActor(),
            mapOf("type" to "Team", "teamId" to invitation.referenceId),
            mapOf("memberId" to login.id, "inviterId" to invitation.actorId, "notificationId" to notificationId))
    }

    private fun lockInvitation(memberId: Long, notificationId: UUID): Notification {
        val invitation = notificationRepository.findByMemberIdAndIdForUpdate(memberId, notificationId)
        if (invitation == null ||
            invitation.type != NotificationType.TEAM_INVITE_RECEIVED ||
            invitation.referenceType != NotificationReferenceType.TEAM
        ) {
            throw NoSuchElementException()
        }
        return invitation
    }

    private fun canStillInvite(team: Team, inviterId: Long): Boolean {
        if (team.isManager(inviterId)) {
            return true
        }
        val inviter = memberRepository.findById(inviterId).orElse(null) ?: return false
        return inviter.email?.let { it in dutyparkProperties.adminEmails } == true
    }

    @Transactional(timeout = 20)
    fun removeMemberFromTeam(teamId: Long, memberId: Long, actor: LoginMember? = null) {
        val team = teamRepository.findById(teamId).orElseThrow()
        val member = memberRepository.findById(memberId).orElseThrow()

        if (member.team != team) {
            throw BadRequestException("team.member.notInTeam")
        }
        if (team.isAdmin(memberId)) {
            throw BadRequestException("team.member.adminTransferRequired")
        }
        dutyPatternService.terminateActivePattern(member, actor = actor)
        team.removeMember(member)
        log.auditEventAfterCommit("team.member_removed", actor?.toAuditActor(), teamAuditTarget(team),
            mapOf("memberId" to member.id, "memberName" to member.name))
    }

    @Transactional(timeout = 20)
    fun leaveTeam(loginMember: LoginMember) {
        val member = memberRepository.findById(loginMember.id).orElseThrow()
        val team = member.team ?: throw BadRequestException("team.member.notAssigned")
        removeMemberFromTeam(team.id!!, member.id!!, actor = loginMember)
    }

    fun changeTeamAdmin(teamId: Long, memberId: Long?, actor: LoginMember? = null) {
        val team = teamRepository.findById(teamId).orElseThrow()
        val previousAdmin = team.admin
        val before = mapOf(
            "adminId" to previousAdmin?.id,
        )
        val member = memberId?.let { memberRepository.findById(memberId).orElseThrow() }

        if (member != null && member.team != team) {
            throw BadRequestException("team.member.notInTeam")
        }

        team.changeAdmin(member)
        teamRepository.save(team)
        log.auditChangeAfterCommit(
            event = "team.admin_changed",
            actor = actor?.toAuditActor(),
            target = teamAuditTarget(team),
            before = before,
            after = mapOf("adminId" to team.admin?.id),
        )
    }

    fun addTeamManager(teamId: Long, memberId: Long, actor: LoginMember? = null) {
        val team = teamRepository.findById(teamId).orElseThrow()
        val member = memberRepository.findById(memberId).orElseThrow()

        if (member.team != team) {
            throw BadRequestException("team.member.notInTeam")
        }
        if (team.isManager(memberId)) {
            return
        }
        val before = mapOf("manager" to false)
        team.addManager(member)
        log.auditChangeAfterCommit(
            event = "team.manager_added",
            actor = actor?.toAuditActor(),
            target = teamAuditTarget(team) + mapOf("managerId" to member.id, "managerName" to member.name),
            before = before,
            after = mapOf("manager" to true),
        )
    }

    fun removeTeamManager(teamId: Long, memberId: Long, actor: LoginMember? = null) {
        val team = teamRepository.findById(teamId).orElseThrow()
        val member = memberRepository.findById(memberId).orElseThrow()

        if (member.team != team) {
            throw BadRequestException("team.member.notInTeam")
        }
        if (!team.isManager(memberId)) {
            return
        }
        val removed = team.removeManager(member)
        if (removed) {
            log.auditChangeAfterCommit(
                event = "team.manager_removed",
                actor = actor?.toAuditActor(),
                target = teamAuditTarget(team) + mapOf("managerId" to member.id, "managerName" to member.name),
                before = mapOf("manager" to true),
                after = mapOf("manager" to false),
            )
        }
    }

    private fun teamAuditTarget(team: Team) = mapOf(
        "type" to "Team",
        "teamId" to team.id,
        "teamName" to team.name,
    )

    fun updateDefaultDuty(
        teamId: Long,
        newDutyName: String?,
        newDutyColor: String?,
        newDutyAbbreviation: String? = null,
        actor: LoginMember? = null,
    ) {
        val team = teamRepository.findById(teamId).orElseThrow()
        val before = defaultDutyAuditState(team)
        newDutyName?.let(publicContentService::validateContent)
        val abbreviation = DutyAbbreviation.normalizeAndValidate(newDutyAbbreviation)
        abbreviation?.let(publicContentService::validateContent)
        newDutyColor?.let { DutyColorPalette.validate(it, team.defaultDutyColor) }
        // This endpoint uses query parameters: omission preserves, an empty value resets.
        if (newDutyAbbreviation != null) {
            team.defaultDutyAbbreviation = abbreviation
        }
        if (newDutyColor != null) {
            team.defaultDutyColor = newDutyColor
        }
        if (newDutyName != null) {
            team.defaultDutyName = newDutyName
        }
        log.auditChangeAfterCommit("team.default_duty_updated", actor?.toAuditActor(), teamAuditTarget(team),
            before, defaultDutyAuditState(team))
    }

    private fun defaultDutyAuditState(team: Team) = mapOf(
        "defaultDutyName" to team.defaultDutyName,
        "defaultDutyColor" to team.defaultDutyColor,
        "defaultDutyAbbreviation" to team.defaultDutyAbbreviation,
    )

    fun updateBatchTemplate(teamId: Long, dutyBatchTemplate: DutyBatchTemplate?, actor: LoginMember? = null) {
        val team = teamRepository.findById(teamId).orElseThrow()
        val before = mapOf("template" to team.dutyBatchTemplate?.name)
        team.dutyBatchTemplate = dutyBatchTemplate
        log.auditChangeAfterCommit("team.batch_template_updated", actor?.toAuditActor(), teamAuditTarget(team),
            before, mapOf("template" to dutyBatchTemplate?.name))
    }

    fun loadShift(loginMember: LoginMember, localDate: LocalDate): List<DutyByShift> {
        val member = memberRepository.findById(loginMember.id).orElseThrow()
        val team = member.team ?: return emptyList()
        // Managers keep every teammate for team duty work; others never see members blocked either way.
        val isManager = team.isManager(loginMember)
        val hiddenMemberIds =
            if (isManager) emptySet()
            else blockService.findBlockedEitherWayMemberIds(loginMember.id)
        return loadShift(
            team = team,
            localDate = localDate,
            hiddenMemberIds = hiddenMemberIds,
            includeFormerMembers = isManager,
        )
    }

    private fun loadShift(
        team: Team,
        localDate: LocalDate,
        hiddenMemberIds: Set<Long>,
        includeFormerMembers: Boolean,
    ): List<DutyByShift> {
        val currentMembers = memberRepository.findMembersByTeam(team)
            .filter { it.id !in hiddenMemberIds }
        // A current member's duty from a previous team is not this team's data, so it reads as OFF here.
        val currentResolved = dutyResolver.resolve(currentMembers, localDate).mapValues { (_, resolved) ->
            if (resolved.dutyType != null && resolved.dutyType.team.id != team.id) resolved.copy(dutyType = null)
            else resolved
        }
        // Only current managers see members who have left, and only for dates tied to this team.
        val formerResolved =
            if (includeFormerMembers) dutyResolver.resolveFormerTeamMembers(team, localDate)
            else emptyList()
        val teamMembers = currentMembers + formerResolved.map { it.first }
        val resolvedByMemberId = currentResolved +
            formerResolved.associate { (member, resolved) -> requireNotNull(member.id) to resolved }
        val offMembers = teamMembers.filter { resolvedByMemberId[it.id]?.dutyType == null }
        val usedDutyTypeIds = resolvedByMemberId.values.mapNotNull { it.dutyType?.id }.toSet()
        val dutyTypes = dutyTypeRepository.findAllByTeam(team)
            .filter { !it.hidden || it.id in usedDutyTypeIds }
        val dutyTypeMembers = TeamDto.of(
            team = team,
            members = teamMembers,
            dutyTypes = dutyTypes,
            includeHiddenDutyTypes = true,
        )
            .dutyTypes
            .map { dutyTypeDto ->
                val sourceMembers = dutyTypeDto.id?.let { id ->
                    teamMembers.filter { resolvedByMemberId[it.id]?.dutyType?.id == id }
                } ?: offMembers
                val members = sourceMembers
                    .map { it.toMemberPreviewDto() }
                    .sortedBy { it.name }
                DutyByShift(dutyTypeDto, members)
            }
        return dutyTypeMembers
    }

    fun myTeamSummary(loginMember: LoginMember, year: Int, month: Int): MyTeamSummary {
        val member = memberRepository.findById(loginMember.id).orElseThrow()
        val team = member.team ?: return MyTeamSummary(year = year, month = month)
        val teamDto = TeamDto.ofSimple(team)
        val calendarView = CalendarView(year = year, month = month)

        val days = mutableListOf<TeamDay>()
        for (cur in calendarView.dates) {
            val teamDay = TeamDay(
                year = cur.year,
                month = cur.monthValue,
                day = cur.dayOfMonth
            )
            days.add(teamDay)
        }

        return MyTeamSummary(
            year = year,
            month = month,
            team = teamDto,
            teamDays = days,
            isTeamManager = team.isManager(login = loginMember)
        )
    }

    fun checkCanManage(login: LoginMember, teamId: Long) {
        val team = teamRepository.findById(teamId).orElseThrow()
        if (login.isAdmin)
            return
        if (!team.isManager(login)) {
            throw ForbiddenException("team.manage.forbidden")
        }
    }

    fun checkCanAdmin(login: LoginMember, teamId: Long) {
        val team = teamRepository.findById(teamId).orElseThrow()
        if (login.isAdmin)
            return
        if (!team.isAdmin(login.id)) {
            throw ForbiddenException("team.admin.required")
        }

    }

    fun checkCanRead(login: LoginMember, teamId: Long) {
        val team = teamRepository.findById(teamId).orElseThrow()
        if (login.isAdmin)
            return
        val member = memberRepository.findById(login.id).orElseThrow()
        if (member.team != team) {
            throw ForbiddenException("team.member.required")
        }
    }

}
