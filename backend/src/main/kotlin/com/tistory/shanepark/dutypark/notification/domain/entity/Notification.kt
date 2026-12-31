package com.tistory.shanepark.dutypark.notification.domain.entity

import com.tistory.shanepark.dutypark.common.domain.entity.EntityBase
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationReferenceType
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationType
import jakarta.persistence.*
import java.time.LocalDateTime
import java.time.ZoneId

@Entity
@Table(
    name = "notifications",
    indexes = [
        Index(name = "idx_notifications_member_unread", columnList = "member_id, is_read, created_date DESC"),
        Index(name = "idx_notifications_member_created", columnList = "member_id, created_date DESC")
    ]
)
class Notification(
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "member_id", nullable = false)
    val member: Member,

    @Enumerated(EnumType.STRING)
    @Column(name = "type", nullable = false, length = 50)
    val type: NotificationType,

    @Enumerated(EnumType.STRING)
    @Column(name = "reference_type", length = 50)
    val referenceType: NotificationReferenceType? = null,

    @Column(name = "reference_id", length = 50)
    val referenceId: String? = null,

    @Column(name = "actor_id")
    val actorId: Long? = null,

    @Column(name = "event_key", length = 120, unique = true)
    var eventKey: String? = null,

    @Column(name = "payload_json", columnDefinition = "JSON")
    var payloadJson: String? = null,

    @Column(name = "payload_version", nullable = false)
    var payloadVersion: Int = 1,

    @Column(name = "is_read", nullable = false)
    var isRead: Boolean = false
) : EntityBase() {

    /**
     * created_date has no offset and clients read createdAt as Seoul time, so stamp it in Seoul
     * regardless of the JVM zone. Entity callbacks run after AuditingEntityListener, so this wins.
     */
    @PrePersist
    protected fun stampCreatedDateInSeoul() {
        createdDate = LocalDateTime.now(CREATED_DATE_ZONE)
    }

    companion object {
        val CREATED_DATE_ZONE: ZoneId = ZoneId.of("Asia/Seoul")
    }
}
