package com.tistory.shanepark.dutypark.admin.domain.dto

import com.tistory.shanepark.dutypark.admin.domain.enums.AdminLoginMethod
import com.tistory.shanepark.dutypark.member.accountdeletion.domain.AccountDeletionJob
import com.tistory.shanepark.dutypark.member.accountdeletion.domain.AccountDeletionJobStatus
import com.tistory.shanepark.dutypark.member.domain.enums.MemberStatus
import com.tistory.shanepark.dutypark.member.domain.enums.Visibility
import java.time.Instant
import java.time.LocalDateTime

data class AdminMemberDetailDto(
    val id: Long,
    val name: String,
    val email: String?,
    val teamId: Long?,
    val teamName: String?,
    val status: MemberStatus,
    val calendarVisibility: Visibility,
    val hasProfilePhoto: Boolean,
    val profilePhotoVersion: Long,
    val serviceAdmin: Boolean,
    val teamAdmin: Boolean,
    val teamManager: Boolean,
    val auxiliaryAccount: Boolean,
    val hasPassword: Boolean,
    val canChangePassword: Boolean,
    val authProviders: List<String>,
    val loginMethods: List<AdminLoginMethod>,
    val createdDate: LocalDateTime,
    val joinedBeforeSignupTracking: Boolean,
    val lastLoginAt: LocalDateTime?,
    val lastActiveAt: LocalDateTime?,
    val activeSessionCount: Int,
    val pushEnabledSessionCount: Int,
    val deletionRequestedAt: Instant?,
    val deletionJob: AdminDeletionJobDto?,
    val reportsAgainst: AdminReportsAgainstDto,
    val totalScheduleCount: Long,
    val totalTodoCount: Long,
    val friendCount: Long,
    val familyCount: Long,
    val managers: List<AdminMemberRefDto>,
    val managedMembers: List<AdminMemberRefDto>,
)

data class AdminDeletionJobDto(
    val id: Long,
    val status: AccountDeletionJobStatus,
    val attemptCount: Int,
    val createdAt: Instant,
    val completedAt: Instant?,
) {
    companion object {
        fun of(job: AccountDeletionJob) = AdminDeletionJobDto(
            id = job.id!!,
            status = job.status,
            attemptCount = job.attemptCount,
            createdAt = job.createdAt,
            completedAt = job.completedAt,
        )
    }
}

data class AdminReportsAgainstDto(
    val totalCount: Long,
    val openCount: Long,
)

data class AdminMemberRefDto(
    val id: Long,
    val name: String,
)
