package com.tistory.shanepark.dutypark.team.service

import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException
import com.tistory.shanepark.dutypark.common.exceptions.ForbiddenException
import com.tistory.shanepark.dutypark.member.block.domain.entity.MemberBlock
import com.tistory.shanepark.dutypark.member.block.repository.MemberBlockRepository
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.notification.domain.entity.Notification
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationReferenceType
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationType
import com.tistory.shanepark.dutypark.notification.domain.payload.TeamInviteReceivedPayload
import com.tistory.shanepark.dutypark.notification.domain.repository.NotificationRepository
import com.tistory.shanepark.dutypark.notification.event.TeamInviteNotificationPersistedEvent
import com.tistory.shanepark.dutypark.notification.service.NotificationPayloadCodec
import com.tistory.shanepark.dutypark.notification.service.NotificationPayloadDecodeResult
import com.tistory.shanepark.dutypark.notification.service.NotificationService
import com.tistory.shanepark.dutypark.team.domain.entity.Team
import com.tistory.shanepark.dutypark.team.domain.entity.TeamManager
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.test.context.event.ApplicationEvents
import org.springframework.test.context.event.RecordApplicationEvents
import java.util.UUID

@RecordApplicationEvents
class TeamInvitationIntegrationTest : DutyparkIntegrationTest() {

    @Autowired
    private lateinit var events: ApplicationEvents

    @Autowired
    private lateinit var service: TeamService

    @Autowired
    private lateinit var notificationRepository: NotificationRepository

    @Autowired
    private lateinit var memberBlockRepository: MemberBlockRepository

    @Autowired
    private lateinit var payloadCodec: NotificationPayloadCodec

    @Autowired
    private lateinit var notificationService: NotificationService

    private fun manager(): Member {
        val team = teamRepository.findById(TestData.team.id!!).orElseThrow()
        val manager = memberRepository.findById(TestData.member.id!!).orElseThrow()
        team.changeAdmin(manager)
        em.flush()
        return manager
    }

    private fun newcomer(name: String = "newcomer") =
        memberRepository.save(Member(name, "$name-${UUID.randomUUID()}@duty.park", "pass"))

    private fun invitationsFor(member: Member): List<Notification> {
        em.flush()
        em.clear()
        return notificationRepository.findAll().filter {
            it.member.id == member.id && it.type == NotificationType.TEAM_INVITE_RECEIVED
        }
    }

    @Test
    fun `invite only creates an invitation notification without changing membership`() {
        val manager = manager()
        val target = newcomer()

        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))

        val invitation = invitationsFor(target).single()
        assertThat(invitation.referenceType).isEqualTo(NotificationReferenceType.TEAM)
        assertThat(invitation.referenceId).isEqualTo(TestData.team.id!!.toString())
        assertThat(invitation.actorId).isEqualTo(manager.id)
        assertThat(invitation.payloadVersion).isEqualTo(1)
        val decoded = payloadCodec.safeDeserialize(invitation.type, invitation.payloadVersion, invitation.payloadJson)
        val payload = (decoded as NotificationPayloadDecodeResult.Success).payload as TeamInviteReceivedPayload
        assertThat(payload.teamName).isEqualTo(TestData.team.name)
        assertThat(payload.actor.name).isEqualTo(manager.name)
        assertThat(memberRepository.findById(target.id!!).orElseThrow().team).isNull()
    }

    @Test
    fun `inviting a member who already has a pending invitation to the team does not duplicate it`() {
        val manager = manager()
        val target = newcomer()

        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))
        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))

        assertThat(invitationsFor(target)).hasSize(1)
    }

    @Test
    fun `a new invitation publishes the persisted event for push delivery`() {
        val manager = manager()
        val target = newcomer()

        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))

        val invitation = invitationsFor(target).single()
        val event = events.stream(TeamInviteNotificationPersistedEvent::class.java).toList().single()
        assertThat(event.notificationId).isEqualTo(invitation.id)
        assertThat(event.payload.teamName).isEqualTo(TestData.team.name)
        assertThat(event.payload.actor.name).isEqualTo(manager.name)
    }

    @Test
    fun `a duplicate invitation does not publish another push event`() {
        val manager = manager()
        val target = newcomer()

        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))
        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))

        assertThat(events.stream(TeamInviteNotificationPersistedEvent::class.java).toList()).hasSize(1)
    }

    @Test
    fun `a team member without manager rights cannot invite`() {
        manager()
        val target = newcomer()

        assertThrows<ForbiddenException> {
            service.inviteMember(TestData.team.id!!, target.id!!, loginMember(TestData.member2))
        }

        assertThat(invitationsFor(target)).isEmpty()
        assertThat(events.stream(TeamInviteNotificationPersistedEvent::class.java).toList()).isEmpty()
    }

    @Test
    fun `cannot invite a member who already belongs to a team`() {
        val manager = manager()

        val exception = assertThrows<BadRequestException> {
            service.inviteMember(TestData.team.id!!, TestData.member2.id!!, loginMember(manager))
        }

        assertThat(exception.message).isEqualTo("team.member.alreadyAssigned")
        assertThat(invitationsFor(TestData.member2)).isEmpty()
    }

    @Test
    fun `cannot invite a member blocked either way`() {
        val manager = manager()
        val blocker = newcomer("blocker")
        val blocked = newcomer("blocked")
        memberBlockRepository.save(MemberBlock(blocker = blocker, blocked = manager))
        memberBlockRepository.save(MemberBlock(blocker = manager, blocked = blocked))

        for (target in listOf(blocker, blocked)) {
            val exception = assertThrows<BadRequestException> {
                service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))
            }
            assertThat(exception.message).isEqualTo("team.member.blocked")
            assertThat(invitationsFor(target)).isEmpty()
        }
    }

    @Test
    fun `accepting an invitation joins the team, clears stale manager rows and removes the invitation`() {
        val manager = manager()
        val target = newcomer()
        val team = teamRepository.findById(TestData.team.id!!).orElseThrow()
        // Simulates a manager row left behind before member removal cleaned it up.
        team.managers.add(TeamManager(team = team, member = target))
        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))
        val invitation = invitationsFor(target).single()

        service.acceptInvitation(invitation.id, loginMember(target))

        em.flush()
        em.clear()
        assertThat(memberRepository.findById(target.id!!).orElseThrow().team?.id).isEqualTo(TestData.team.id)
        val updated = teamRepository.findById(TestData.team.id!!).orElseThrow()
        assertThat(updated.isManager(target.id)).isFalse
        assertThat(updated.managers.map { it.member.id }).doesNotContain(target.id)
        assertThat(notificationRepository.findById(invitation.id)).isEmpty
    }

    @Test
    fun `an invitation can be accepted after it was read`() {
        val manager = manager()
        val target = newcomer()
        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))
        val invitation = invitationsFor(target).single()
        invitation.isRead = true
        notificationRepository.saveAndFlush(invitation)

        service.acceptInvitation(invitation.id, loginMember(target))

        em.flush()
        em.clear()
        assertThat(memberRepository.findById(target.id!!).orElseThrow().team?.id).isEqualTo(TestData.team.id)
    }

    @Test
    fun `deleting read notifications keeps a read invitation that is still pending`() {
        val manager = manager()
        val target = newcomer()
        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))
        val invitation = invitationsFor(target).single()
        invitation.isRead = true
        notificationRepository.saveAndFlush(invitation)
        val readNotification = notificationRepository.saveAndFlush(
            Notification(member = target, type = NotificationType.FRIEND_REQUEST_ACCEPTED, isRead = true)
        )

        val deletedCount = notificationService.deleteAllRead(target.id!!)

        em.flush()
        em.clear()
        assertThat(deletedCount).isEqualTo(1)
        assertThat(notificationRepository.findById(readNotification.id)).isEmpty
        assertThat(notificationRepository.findById(invitation.id)).isPresent
    }

    @Test
    fun `an accepted invitation cannot be replayed`() {
        val manager = manager()
        val target = newcomer()
        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))
        val invitation = invitationsFor(target).single()
        service.acceptInvitation(invitation.id, loginMember(target))
        em.flush()
        em.clear()

        assertThrows<NoSuchElementException> { service.acceptInvitation(invitation.id, loginMember(target)) }
        assertThrows<NoSuchElementException> { service.rejectInvitation(invitation.id, loginMember(target)) }
    }

    @Test
    fun `only the recipient can accept or reject an invitation`() {
        val manager = manager()
        val target = newcomer()
        val other = newcomer("other")
        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))
        val invitation = invitationsFor(target).single()

        assertThrows<NoSuchElementException> { service.acceptInvitation(invitation.id, loginMember(other)) }
        assertThrows<NoSuchElementException> { service.rejectInvitation(invitation.id, loginMember(other)) }

        em.flush()
        em.clear()
        assertThat(memberRepository.findById(other.id!!).orElseThrow().team).isNull()
        assertThat(notificationRepository.findById(invitation.id)).isPresent
    }

    @Test
    fun `other notification types cannot be used as an invitation token`() {
        val target = newcomer()
        val friendNotification = notificationRepository.saveAndFlush(
            Notification(
                member = target,
                type = NotificationType.FRIEND_REQUEST_RECEIVED,
                referenceType = NotificationReferenceType.TEAM,
                referenceId = TestData.team.id!!.toString(),
                actorId = TestData.member.id,
            )
        )

        assertThrows<NoSuchElementException> { service.acceptInvitation(friendNotification.id, loginMember(target)) }
        assertThrows<NoSuchElementException> { service.rejectInvitation(friendNotification.id, loginMember(target)) }

        em.flush()
        em.clear()
        assertThat(memberRepository.findById(target.id!!).orElseThrow().team).isNull()
        assertThat(notificationRepository.findById(friendNotification.id)).isPresent
    }

    @Test
    fun `rejecting an invitation removes it without joining`() {
        val manager = manager()
        val target = newcomer()
        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))
        val invitation = invitationsFor(target).single()

        service.rejectInvitation(invitation.id, loginMember(target))

        em.flush()
        em.clear()
        assertThat(memberRepository.findById(target.id!!).orElseThrow().team).isNull()
        assertThat(notificationRepository.findById(invitation.id)).isEmpty
    }

    @Test
    fun `cannot accept while already belonging to a team`() {
        val manager = manager()
        val target = newcomer()
        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))
        val invitation = invitationsFor(target).single()
        val otherTeam = teamRepository.findById(TestData.team2.id!!).orElseThrow()
        otherTeam.addMember(memberRepository.findById(target.id!!).orElseThrow())
        em.flush()

        val exception = assertThrows<BadRequestException> {
            service.acceptInvitation(invitation.id, loginMember(target))
        }

        assertThat(exception.message).isEqualTo("team.member.alreadyAssigned")
    }

    @Test
    fun `only one of two invitations can be accepted`() {
        val target = newcomer()
        val firstManager = manager()
        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(firstManager))
        val secondTeam = teamRepository.findById(TestData.team2.id!!).orElseThrow()
        val secondManager = newcomer("second-manager")
        secondTeam.addMember(secondManager)
        secondTeam.changeAdmin(secondManager)
        em.flush()
        service.inviteMember(TestData.team2.id!!, target.id!!, loginMember(secondManager))
        val invitations = invitationsFor(target).sortedBy { it.referenceId!!.toLong() }

        service.acceptInvitation(invitations[0].id, loginMember(target))
        em.flush()
        em.clear()

        val exception = assertThrows<BadRequestException> {
            service.acceptInvitation(invitations[1].id, loginMember(target))
        }
        assertThat(exception.message).isEqualTo("team.member.alreadyAssigned")
        em.clear()
        assertThat(memberRepository.findById(target.id!!).orElseThrow().team?.id).isEqualTo(TestData.team.id)
    }

    @Test
    fun `cannot accept an invitation from a manager whose rights were revoked`() {
        val manager = manager()
        val target = newcomer()
        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))
        val invitation = invitationsFor(target).single()
        val team = teamRepository.findById(TestData.team.id!!).orElseThrow()
        team.changeAdmin(null)
        em.flush()

        val exception = assertThrows<BadRequestException> {
            service.acceptInvitation(invitation.id, loginMember(target))
        }

        assertThat(exception.message).isEqualTo("team.invite.expired")
        em.flush()
        em.clear()
        assertThat(memberRepository.findById(target.id!!).orElseThrow().team).isNull()
    }

    @Test
    fun `an invitation from a service admin outside the team stays valid`() {
        val admin = memberRepository.findById(TestData.admin.id!!).orElseThrow()
        val target = newcomer()
        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(admin).copy(isAdmin = true))
        val invitation = invitationsFor(target).single()

        service.acceptInvitation(invitation.id, loginMember(target))

        em.flush()
        em.clear()
        assertThat(memberRepository.findById(target.id!!).orElseThrow().team?.id).isEqualTo(TestData.team.id)
    }

    @Test
    fun `cannot accept an invitation after a block between inviter and recipient`() {
        val manager = manager()
        val target = newcomer()
        service.inviteMember(TestData.team.id!!, target.id!!, loginMember(manager))
        val invitation = invitationsFor(target).single()
        memberBlockRepository.save(
            MemberBlock(blocker = memberRepository.findById(target.id!!).orElseThrow(), blocked = manager)
        )

        val exception = assertThrows<BadRequestException> {
            service.acceptInvitation(invitation.id, loginMember(target))
        }

        assertThat(exception.message).isEqualTo("team.member.blocked")
    }

    @Test
    fun `cannot accept an invitation to a deleted team but can still reject it`() {
        val target = newcomer()
        val team = teamRepository.save(Team("ephemeral"))
        val inviter = newcomer("inviter")
        team.addMember(inviter)
        team.changeAdmin(inviter)
        em.flush()
        service.inviteMember(team.id!!, target.id!!, loginMember(inviter))
        val invitation = invitationsFor(target).single()
        val reloadedTeam = teamRepository.findById(team.id!!).orElseThrow()
        reloadedTeam.changeAdmin(null)
        reloadedTeam.removeMember(memberRepository.findById(inviter.id!!).orElseThrow())
        em.flush()
        service.delete(team.id!!)
        em.flush()
        em.clear()

        val exception = assertThrows<BadRequestException> {
            service.acceptInvitation(invitation.id, loginMember(target))
        }
        assertThat(exception.message).isEqualTo("team.invite.expired")

        em.clear()
        service.rejectInvitation(invitation.id, loginMember(target))
        em.flush()
        em.clear()
        assertThat(notificationRepository.findById(invitation.id)).isEmpty
    }
}
