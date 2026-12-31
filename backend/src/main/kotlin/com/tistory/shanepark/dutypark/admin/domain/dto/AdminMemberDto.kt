package com.tistory.shanepark.dutypark.admin.domain.dto

import com.tistory.shanepark.dutypark.admin.domain.enums.AdminLoginMethod
import com.tistory.shanepark.dutypark.member.domain.enums.MemberStatus
import java.time.LocalDateTime

data class AdminMemberDto(
    val id: Long,
    val name: String,
    val email: String?,
    val status: MemberStatus,
    val teamId: Long?,
    val teamName: String?,
    val hasProfilePhoto: Boolean,
    val profilePhotoVersion: Long,
    val loginMethods: List<AdminLoginMethod>,
    val auxiliaryAccount: Boolean,
    val serviceAdmin: Boolean,
    val createdDate: LocalDateTime,
    val joinedBeforeSignupTracking: Boolean,
    val lastLoginAt: LocalDateTime?,
    val lastActiveAt: LocalDateTime?,
    val activeSessionCount: Long,
)
