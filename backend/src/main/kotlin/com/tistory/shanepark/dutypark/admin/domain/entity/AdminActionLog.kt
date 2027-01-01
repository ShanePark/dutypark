package com.tistory.shanepark.dutypark.admin.domain.entity

import com.tistory.shanepark.dutypark.admin.domain.enums.AdminActionType
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import jakarta.persistence.Column
import jakarta.persistence.Entity
import jakarta.persistence.EnumType
import jakarta.persistence.Enumerated
import jakarta.persistence.FetchType
import jakarta.persistence.GeneratedValue
import jakarta.persistence.GenerationType
import jakarta.persistence.Id
import jakarta.persistence.Index
import jakarta.persistence.JoinColumn
import jakarta.persistence.Lob
import jakarta.persistence.ManyToOne
import jakarta.persistence.Table
import org.hibernate.annotations.JdbcTypeCode
import org.hibernate.annotations.OnDelete
import org.hibernate.annotations.OnDeleteAction
import org.hibernate.type.SqlTypes
import java.time.LocalDateTime
import java.util.UUID

/**
 * Append-only record of an admin action. Deleting an account removes the rows about that member that
 * no report refers to. In the remaining rows the member references become NULL, so the name snapshots
 * stay authoritative.
 */
@Entity
@Table(
    name = "admin_action_log",
    indexes = [
        Index(name = "idx_admin_action_log_target_created", columnList = "target_member_id, created_at"),
        Index(name = "idx_admin_action_log_report_created", columnList = "report_id, created_at"),
    ],
)
class AdminActionLog(
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "actor_id")
    @OnDelete(action = OnDeleteAction.SET_NULL)
    val actor: Member?,

    @Column(name = "actor_name", nullable = false, length = 50)
    val actorName: String,

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "target_member_id")
    @OnDelete(action = OnDeleteAction.SET_NULL)
    val targetMember: Member?,

    @Column(name = "target_member_name", length = 50)
    val targetMemberName: String?,

    @Column(name = "report_id", columnDefinition = "char(36)")
    @JdbcTypeCode(SqlTypes.VARCHAR)
    val reportId: UUID?,

    @Enumerated(EnumType.STRING)
    @Column(name = "action", nullable = false, length = 40)
    val action: AdminActionType,

    @Column(name = "reason", length = REASON_MAX_LENGTH)
    val reason: String?,

    /** A JSON object. */
    @Lob
    @Column(name = "details", columnDefinition = "LONGTEXT")
    val details: String?,

    @Column(name = "created_at", nullable = false)
    val createdAt: LocalDateTime = LocalDateTime.now(),
) {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    var id: Long? = null
        protected set

    companion object {
        const val REASON_MAX_LENGTH = 500
    }
}
