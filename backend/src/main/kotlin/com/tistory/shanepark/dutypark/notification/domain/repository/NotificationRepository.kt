package com.tistory.shanepark.dutypark.notification.domain.repository

import com.tistory.shanepark.dutypark.notification.domain.entity.Notification
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationReferenceType
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationType
import org.springframework.data.domain.Page
import org.springframework.data.domain.Pageable
import jakarta.persistence.LockModeType
import jakarta.persistence.QueryHint
import org.springframework.data.jpa.repository.JpaRepository
import org.springframework.data.jpa.repository.Lock
import org.springframework.data.jpa.repository.Modifying
import org.springframework.data.jpa.repository.Query
import org.springframework.data.jpa.repository.QueryHints
import java.time.LocalDateTime
import java.util.*

interface NotificationRepository : JpaRepository<Notification, UUID> {

    fun existsByEventKey(eventKey: String): Boolean

    fun existsByMemberIdAndTypeAndActorIdAndReferenceTypeAndReferenceIdAndCreatedDateAfter(
        memberId: Long,
        type: NotificationType,
        actorId: Long,
        referenceType: NotificationReferenceType?,
        referenceId: String?,
        cutoff: LocalDateTime,
    ): Boolean

    fun existsByMemberIdAndTypeAndActorIdAndCreatedDateAfter(
        memberId: Long,
        type: NotificationType,
        actorId: Long,
        cutoff: LocalDateTime,
    ): Boolean

    fun findByMemberIdAndIsReadFalseOrderByCreatedDateDesc(memberId: Long): List<Notification>

    fun findByMemberIdOrderByCreatedDateDesc(memberId: Long, pageable: Pageable): Page<Notification>

    fun countByMemberIdAndIsReadFalse(memberId: Long): Long

    fun countByMemberId(memberId: Long): Long

    fun findByMemberIdAndId(memberId: Long, notificationId: UUID): Notification?

    fun existsByMemberIdAndTypeAndReferenceTypeAndReferenceId(
        memberId: Long,
        type: NotificationType,
        referenceType: NotificationReferenceType,
        referenceId: String,
    ): Boolean

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @QueryHints(QueryHint(name = "jakarta.persistence.lock.timeout", value = "5000"))
    @Query("select n from Notification n where n.member.id = :memberId and n.id = :notificationId")
    fun findByMemberIdAndIdForUpdate(memberId: Long, notificationId: UUID): Notification?

    @Modifying
    @Query("DELETE FROM Notification n WHERE n.createdDate < :date")
    fun deleteByCreatedDateBefore(date: LocalDateTime): Int

    // A team invitation exists only as its notification, so clearing read notifications must not withdraw it.
    @Modifying
    @Query(
        "DELETE FROM Notification n WHERE n.member.id = :memberId AND n.isRead = true " +
            "AND n.type <> com.tistory.shanepark.dutypark.notification.domain.enums.NotificationType.TEAM_INVITE_RECEIVED"
    )
    fun deleteReadExceptTeamInvitations(memberId: Long): Int
}
