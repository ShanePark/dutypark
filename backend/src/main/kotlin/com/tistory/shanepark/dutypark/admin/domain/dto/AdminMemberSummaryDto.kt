package com.tistory.shanepark.dutypark.admin.domain.dto

import java.time.LocalDate

data class AdminMemberSummaryDto(
    val totalMembers: Long,
    val newThisWeek: Long,
    val newThisWeekSince: LocalDate,
    val active7Days: Long,
    val active30Days: Long,
    val suspended: Long,
    val deletionPending: Long,
)
