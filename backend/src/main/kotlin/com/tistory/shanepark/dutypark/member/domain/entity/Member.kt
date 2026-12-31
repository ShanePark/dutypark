package com.tistory.shanepark.dutypark.member.domain.entity

import com.tistory.shanepark.dutypark.common.domain.entity.BaseTimeEntity
import com.tistory.shanepark.dutypark.member.domain.enums.MemberStatus
import com.tistory.shanepark.dutypark.member.domain.enums.Visibility
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import com.tistory.shanepark.dutypark.team.domain.entity.Team
import jakarta.persistence.*
import java.time.Instant
import java.time.LocalDateTime

@Entity
@Table(
    indexes = [
        Index(name = "idx_member_last_active_at", columnList = "last_active_at"),
        Index(name = "idx_member_last_login_at", columnList = "last_login_at"),
    ],
)
class Member(
    @Column(nullable = false, length = NAME_MAX_LENGTH)
    var name: String,

    @Column
    val email: String? = null,

    @Column
    var password: String? = null,

    ) : BaseTimeEntity() {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    var id: Long? = null
        protected set

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "team_id")
    var team: Team? = null

    @Column(nullable = false, name = "calendar_visibility")
    @Enumerated(EnumType.STRING)
    var calendarVisibility: Visibility = Visibility.FRIENDS

    @Column(name = "profile_photo_path")
    var profilePhotoPath: String? = null

    @Column(name = "profile_photo_version")
    var profilePhotoVersion: Long = 0

    @Column(nullable = false, length = 30)
    @Enumerated(EnumType.STRING)
    var status: MemberStatus = MemberStatus.ACTIVE
        protected set

    @Column(name = "deletion_requested_at")
    var deletionRequestedAt: Instant? = null
        protected set

    /** Written only through [com.tistory.shanepark.dutypark.member.repository.MemberRepository] column updates. */
    @Column(name = "last_login_at")
    var lastLoginAt: LocalDateTime? = null
        protected set

    @Column(name = "last_active_at")
    var lastActiveAt: LocalDateTime? = null
        protected set

    fun hasProfilePhoto(): Boolean = profilePhotoPath != null

    fun incrementProfilePhotoVersion() {
        profilePhotoVersion++
    }

    fun markDeletionPending(requestedAt: Instant) {
        check(status == MemberStatus.ACTIVE)
        status = MemberStatus.DELETION_PENDING
        deletionRequestedAt = requestedAt
    }

    fun suspend() {
        check(status == MemberStatus.ACTIVE)
        status = MemberStatus.SUSPENDED
    }

    fun reinstate() {
        check(status == MemberStatus.SUSPENDED)
        status = MemberStatus.ACTIVE
    }

    override fun toString(): String {
        return "Member(name='$name', id=$id)"
    }

    companion object {
        const val NAME_MAX_LENGTH = 20
    }

    fun isEquals(loginMember: LoginMember): Boolean {
        return this.id == loginMember.id
    }

}
