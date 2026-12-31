package com.tistory.shanepark.dutypark.member.service

import com.tistory.shanepark.dutypark.common.config.logger
import com.tistory.shanepark.dutypark.common.logging.auditEventAfterCommit
import com.tistory.shanepark.dutypark.common.logging.auditChangeAfterCommit
import com.tistory.shanepark.dutypark.common.logging.toAuditActor
import com.tistory.shanepark.dutypark.common.exceptions.ForbiddenException
import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException
import com.tistory.shanepark.dutypark.member.block.service.BlockService
import com.tistory.shanepark.dutypark.member.domain.dto.FriendDto
import com.tistory.shanepark.dutypark.member.domain.dto.MemberPreviewDto
import com.tistory.shanepark.dutypark.member.domain.dto.VisibleFriendIds
import com.tistory.shanepark.dutypark.member.domain.dto.toFriendDto
import com.tistory.shanepark.dutypark.member.domain.dto.toMemberPreviewDto
import com.tistory.shanepark.dutypark.member.domain.entity.FriendRelation
import com.tistory.shanepark.dutypark.member.domain.entity.FriendRequest
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.domain.enums.FriendRequestStatus.PENDING
import com.tistory.shanepark.dutypark.member.domain.enums.FriendRequestStatus.REJECTED
import com.tistory.shanepark.dutypark.member.domain.enums.FriendRequestType
import com.tistory.shanepark.dutypark.member.domain.enums.Visibility
import com.tistory.shanepark.dutypark.member.repository.FriendRelationRepository
import com.tistory.shanepark.dutypark.member.repository.FriendRequestRepository
import com.tistory.shanepark.dutypark.member.repository.MemberRepository
import com.tistory.shanepark.dutypark.notification.event.FamilyRequestAcceptedEvent
import com.tistory.shanepark.dutypark.notification.event.FamilyRequestSentEvent
import com.tistory.shanepark.dutypark.notification.event.FriendRequestAcceptedEvent
import com.tistory.shanepark.dutypark.notification.event.FriendRequestSentEvent
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import org.springframework.context.ApplicationEventPublisher
import org.springframework.data.domain.Page
import org.springframework.data.domain.Pageable
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional

@Service
@Transactional
class FriendService(
    private val friendRelationRepository: FriendRelationRepository,
    private val friendRequestRepository: FriendRequestRepository,
    private val memberService: MemberService,
    private val memberRepository: MemberRepository,
    private val blockService: BlockService,
    private val eventPublisher: ApplicationEventPublisher,
) {
    private val log = logger()

    @Transactional(readOnly = true)
    fun findAllFriends(loginMember: LoginMember): List<FriendDto> {
        val member = loginMemberToMember(loginMember)
        val relations = friendRelationRepository.findAllByMember(member)
        return relations
            .sortedWith(compareBy({ it.displayOrder ?: Long.MAX_VALUE }, { it.friend.name }))
            .map { it.toFriendDto() }
    }

    @Transactional(readOnly = true)
    fun getPendingRequestsTo(member: Member): List<FriendRequest> {
        return friendRequestRepository.findAllByToMemberAndStatus(member, PENDING)
    }

    @Transactional(readOnly = true)
    fun getPendingRequestsFrom(member: Member): List<FriendRequest> {
        return friendRequestRepository.findAllByFromMemberAndStatus(member, PENDING)
    }

    fun sendFriendRequest(loginMember: LoginMember, toMemberId: Long) {
        val fromMember = loginMemberToMember(loginMember)
        val toMember = memberRepository.findById(toMemberId).orElseThrow()

        checkNotBlocked(fromMember, toMember)

        if (fromMember == toMember)
            throw BadRequestException("friend.request.self")

        if (isFriend(fromMember, toMember))
            throw BadRequestException("friend.request.alreadyFriend")

        val pending =
            friendRequestRepository.findAllByFromMemberAndToMemberAndStatus(fromMember, toMember, PENDING)

        if (pending.isNotEmpty())
            throw BadRequestException("friend.request.alreadyRequested")

        val savedRequest = friendRequestRepository.save(FriendRequest(fromMember, toMember))
        log.auditEventAfterCommit("friend_request.sent", loginMember.toAuditActor(),
            target = mapOf("type" to "FriendRequest", "id" to savedRequest.id,
                "fromMemberId" to fromMember.id, "toMemberId" to toMember.id),
            details = mapOf("requestType" to savedRequest.requestType))
        eventPublisher.publishEvent(
            FriendRequestSentEvent(
                requestId = savedRequest.id!!,
                fromMemberId = fromMember.id!!,
                toMemberId = toMember.id!!
            )
        )
    }


    fun sendFamilyRequest(loginMember: LoginMember, toMemberId: Long) {
        val fromMember = loginMemberToMember(loginMember)
        val toMember = memberRepository.findById(toMemberId).orElseThrow()

        checkNotBlocked(fromMember, toMember)

        if (!isFriend(fromMember, toMember)) {
            throw BadRequestException("friend.family.notFriend")
        }

        if (isFamily(fromMember, toMember)) {
            throw BadRequestException("friend.family.alreadyFamily")
        }

        val pending = friendRequestRepository.findAllByFromMemberAndToMemberAndStatus(fromMember, toMember, PENDING)
        if (pending.isNotEmpty())
            throw BadRequestException("friend.request.alreadyRequested")

        val savedRequest = friendRequestRepository.save(
            FriendRequest(
                fromMember = fromMember,
                toMember = toMember,
                requestType = FriendRequestType.FAMILY_REQUEST
            )
        )
        log.auditEventAfterCommit("family_request.sent", loginMember.toAuditActor(),
            target = mapOf("type" to "FriendRequest", "id" to savedRequest.id,
                "fromMemberId" to fromMember.id, "toMemberId" to toMember.id),
            details = mapOf("requestType" to savedRequest.requestType))
        eventPublisher.publishEvent(
            FamilyRequestSentEvent(
                requestId = savedRequest.id!!,
                fromMemberId = fromMember.id!!,
                toMemberId = toMember.id!!
            )
        )
    }

    fun cancelFriendRequest(loginMember: LoginMember, targetId: Long) {
        val fromMember = loginMemberToMember(loginMember)
        val targetMember = memberRepository.findById(targetId).orElseThrow()

        val friendRequest = findPendingFriendRequestOrThrow(fromMember, targetMember)
        friendRequestRepository.delete(friendRequest)
        logRequest("friend_request.cancelled", loginMember, friendRequest, fromMember.id, targetMember.id)
    }

    fun rejectFriendRequest(loginMember: LoginMember, toMemberId: Long) {
        val fromMember = memberRepository.findById(toMemberId).orElseThrow()
        val member = loginMemberToMember(loginMember)

        val friendRequest = findPendingFriendRequestOrThrow(fromMember, member)
        friendRequest.status = REJECTED
        logRequest("friend_request.rejected", loginMember, friendRequest, fromMember.id, member.id)
    }

    fun acceptFriendRequest(loginMember: LoginMember, friendId: Long) {
        val member = loginMemberToMember(loginMember)
        val friend = memberRepository.findById(friendId).orElseThrow()

        val friendRequest = findPendingFriendRequestOrThrow(friend, member)
        deleteViceVersaRequestIfPresent(member, friend)
        friendRequest.accepted()
        logRequest("friend_request.accepted", loginMember, friendRequest, friend.id, member.id)

        when (friendRequest.requestType) {
            FriendRequestType.FRIEND_REQUEST -> {
                setFriend(member, friend)
                eventPublisher.publishEvent(
                    FriendRequestAcceptedEvent(
                        fromMemberId = friend.id!!,
                        toMemberId = member.id!!
                    )
                )
            }
            FriendRequestType.FAMILY_REQUEST -> {
                setFamily(member, friend)
                eventPublisher.publishEvent(
                    FamilyRequestAcceptedEvent(
                        fromMemberId = friend.id!!,
                        toMemberId = member.id!!
                    )
                )
            }
        }
    }

    private fun setFriend(loginMember: Member, friend: Member) {
        friendRelationRepository.save(FriendRelation(loginMember, friend))
        friendRelationRepository.save(FriendRelation(friend, loginMember))
    }

    private fun setFamily(member1: Member, member2: Member) {
        updateFamilyStatus(member1, member2)
        updateFamilyStatus(member2, member1)
    }

    private fun updateFamilyStatus(member: Member, friend: Member) {
        friendRelationRepository.findByMemberAndFriend(member, friend)?.let {
            it.isFamily = true
        } ?: throw BadRequestException("friend.family.notFriend")
    }

    fun demoteFromFamily(loginMember: LoginMember, toMemberId: Long) {
        val member = loginMemberToMember(loginMember)
        val friend = memberRepository.findById(toMemberId).orElseThrow()

        if (!isFamily(member, friend)) {
            throw BadRequestException("friend.family.notFamily")
        }

        removeFamilyStatus(member, friend)
        removeFamilyStatus(friend, member)
        log.auditChangeAfterCommit("friend.family_changed", loginMember.toAuditActor(),
            mapOf("memberId" to member.id, "friendId" to friend.id),
            mapOf("isFamily" to true), mapOf("isFamily" to false))
    }

    private fun removeFamilyStatus(member: Member, friend: Member) {
        friendRelationRepository.findByMemberAndFriend(member, friend)?.let {
            it.isFamily = false
        } ?: throw BadRequestException("friend.family.notFriend")
    }

    private fun deleteViceVersaRequestIfPresent(loginMember: Member, friend: Member) {
        friendRequestRepository.findAllByFromMemberAndToMemberAndStatus(
            fromMember = loginMember, toMember = friend, PENDING
        ).firstOrNull()?.let {
            friendRequestRepository.delete(it)
        }
    }

    fun unfriend(login: LoginMember, target: Long) {
        val loginMember = loginMemberToMember(login)
        val targetMember = memberRepository.findById(target).orElseThrow()

        val isFriend = isFriend(loginMember, targetMember)
        if (!isFriend)
            throw BadRequestException("friend.notFriend")

        friendRelationRepository.deleteByMemberAndFriend(loginMember, targetMember)
        friendRelationRepository.deleteByMemberAndFriend(targetMember, loginMember)
        log.auditEventAfterCommit("friend.removed", login.toAuditActor(),
            target = mapOf("memberId" to login.id, "friendId" to target))
    }

    @Transactional(readOnly = true)
    fun isFriend(member1: Member, member2: Member): Boolean {
        return friendRelationRepository.findByMemberAndFriend(member1, member2) != null
    }

    @Transactional(readOnly = true)
    fun isFamily(member1: Member, member2: Member): Boolean {
        friendRelationRepository.findByMemberAndFriend(member2, member1)?.let {
            return it.isFamily
        }
        return false
    }

    private fun checkNotBlocked(fromMember: Member, toMember: Member) {
        if (blockService.isBlockedEitherWay(fromMember.id!!, toMember.id!!))
            throw BadRequestException("friend.request.blocked")
    }

    private fun findPendingFriendRequestOrThrow(from: Member, to: Member): FriendRequest {
        return friendRequestRepository.findAllByFromMemberAndToMemberAndStatus(
            from, to, PENDING
        ).firstOrNull() ?: throw BadRequestException("friend.request.notFound")
    }

    @Transactional(readOnly = true)
    fun searchPossibleFriends(login: LoginMember, keyword: String, page: Pageable): Page<MemberPreviewDto> {
        val result = memberRepository.searchPossibleFriends(keyword, login.id, page)
        return result.map { it.toMemberPreviewDto() }
    }

    private fun loginMemberToMember(login: LoginMember): Member {
        return memberRepository.findById(login.id).orElseThrow()
    }

    @Transactional(readOnly = true)
    fun checkVisibility(login: LoginMember?, target: Member, scheduleVisibilityCheck: Boolean = false) {
        if (isVisible(login, target.id, scheduleVisibilityCheck = scheduleVisibilityCheck))
            return
        // Only a friends-only calendar may reveal that friendship would grant access; a block must stay indistinguishable.
        if (login != null &&
            target.calendarVisibility == Visibility.FRIENDS &&
            !blockService.isBlockedEitherWay(login.id, target.id!!)
        )
            throw ForbiddenException("member.visibility.friendsOnly")
        throw ForbiddenException("member.visibility.forbidden")
    }

    @Transactional(readOnly = true)
    fun checkVisibility(login: LoginMember?, targetId: Long, scheduleVisibilityCheck: Boolean = false) {
        val target = memberRepository.findById(targetId).orElseThrow()
        checkVisibility(login, target, scheduleVisibilityCheck)
    }

    @Transactional(readOnly = true)
    fun isVisible(login: LoginMember?, targetId: Long?, scheduleVisibilityCheck: Boolean = false): Boolean {
        val targetMember = memberRepository.findById(targetId!!).orElseThrow()
        login ?: return targetMember.calendarVisibility == Visibility.PUBLIC

        if (login.id == targetMember.id)
            return true
        // A block outranks team membership and personal manager grants.
        if (blockService.isBlockedEitherWay(login.id, targetMember.id!!))
            return false
        val loginMember = memberRepository.findById(login.id).orElseThrow()
        if (!scheduleVisibilityCheck && isSameTeam(loginMember, targetMember))
            return true
        if (memberService.isManager(login, targetMember))
            return true
        return when (targetMember.calendarVisibility) {
            Visibility.PUBLIC -> true
            Visibility.FRIENDS -> isFriend(loginMember, targetMember)
            Visibility.FAMILY -> isFamily(member1 = loginMember, member2 = targetMember)
            Visibility.PRIVATE -> false
        }
    }

    private fun isSameTeam(
        loginMember: Member,
        targetMember: Member
    ): Boolean {
        // Compare ids: team is a lazy association, and two members without a team are not teammates.
        val loginTeamId = loginMember.team?.id ?: return false
        return loginTeamId == targetMember.team?.id
    }

    @Transactional(readOnly = true)
    fun availableScheduleVisibilities(loginMember: LoginMember?, member: Member): Set<Visibility> {
        if (loginMember == null)
            return Visibility.publicOnly()
        if (loginMember.id == member.id) {
            return Visibility.all()
        }
        if (memberService.isManager(loginMember, member) &&
            !blockService.isBlockedEitherWay(loginMember.id, member.id!!)
        ) {
            return Visibility.all()
        }
        val login = loginMemberToMember(loginMember)
        if (isFamily(member1 = login, member2 = member)) {
            return Visibility.family()
        }
        if (isFriend(login, member)) {
            return Visibility.friends()
        }
        return Visibility.publicOnly()
    }

    @Transactional(readOnly = true)
    fun buildScheduleVisibilityMap(
        loginMember: LoginMember,
        friendRelations: List<FriendRelation>
    ): Map<Long, Set<Visibility>> {
        if (friendRelations.isEmpty()) {
            return emptyMap()
        }

        val managedMemberIds = memberService.findManagedMemberIds(loginMember)

        return friendRelations.associate { relation ->
            val friendId = relation.friend.id ?: throw IllegalStateException("Friend id is null")
            val visibilities = when {
                friendId == loginMember.id -> Visibility.all()
                managedMemberIds.contains(friendId) -> Visibility.all()
                relation.isFamily -> Visibility.family()
                else -> Visibility.friends()
            }
            friendId to visibilities
        }
    }

    /**
     * Batch form of [isVisible] for the viewer's own friend relations, applied to each relation's friend.
     * [VisibleFriendIds.duty] matches the duty check and [VisibleFriendIds.schedule] the schedule check.
     * A relation existing satisfies FRIENDS, and blocking removes friendships, so no block lookup is needed.
     */
    @Transactional(readOnly = true)
    fun findVisibleFriendIds(
        loginMember: LoginMember,
        friendRelations: List<FriendRelation>,
    ): VisibleFriendIds {
        if (friendRelations.isEmpty()) {
            return VisibleFriendIds(duty = emptySet(), schedule = emptySet())
        }
        val viewer = loginMemberToMember(loginMember)
        val managedMemberIds = memberService.findManagedMemberIds(loginMember)

        fun visibleIds(scheduleVisibilityCheck: Boolean) = friendRelations.filter { relation ->
            val friend = relation.friend
            when {
                friend.id == loginMember.id -> true
                !scheduleVisibilityCheck && isSameTeam(viewer, friend) -> true
                managedMemberIds.contains(friend.id) -> true
                else -> when (friend.calendarVisibility) {
                    Visibility.PUBLIC, Visibility.FRIENDS -> true
                    // The family flag is always set and cleared on both directions together.
                    Visibility.FAMILY -> relation.isFamily
                    Visibility.PRIVATE -> false
                }
            }
        }.mapNotNull { it.friend.id }.toSet()

        return VisibleFriendIds(
            duty = visibleIds(scheduleVisibilityCheck = false),
            schedule = visibleIds(scheduleVisibilityCheck = true),
        )
    }

    fun updateFriendsOrder(loginMember: LoginMember, friendIds: List<Long>) {
        val login = loginMemberToMember(loginMember)
        val friends = memberRepository.findAllById(friendIds)
        val friendMap = friendRelationRepository.findAllByMemberAndFriendIn(login, friends)
            .associateBy { it.friend.id }
        friendIds.forEachIndexed { index, friendId ->
            friendMap[friendId]?.let {
                val before = it.displayOrder
                it.displayOrder = index.toLong() + 1
                log.auditChangeAfterCommit("friend.reordered", loginMember.toAuditActor(),
                    mapOf("memberId" to loginMember.id, "friendId" to friendId),
                    mapOf("displayOrder" to before), mapOf("displayOrder" to it.displayOrder))
            }
        }
    }

    @Transactional(readOnly = true)
    fun findAllFamilyMembers(id: Long): List<MemberPreviewDto> {
        val member = memberRepository.findById(id).orElseThrow()
        val familyRelations = friendRelationRepository.findAllByMember(member).filter { it.isFamily }
        return familyRelations
            .map { it.friend.toMemberPreviewDto() }
            .sortedBy { it.name }
    }

    private fun logRequest(event: String, actor: LoginMember, request: FriendRequest, fromId: Long?, toId: Long?) {
        log.auditEventAfterCommit(event, actor.toAuditActor(),
            target = mapOf("type" to "FriendRequest", "id" to request.id, "fromMemberId" to fromId, "toMemberId" to toId),
            details = mapOf("requestType" to request.requestType, "status" to request.status))
    }

}
