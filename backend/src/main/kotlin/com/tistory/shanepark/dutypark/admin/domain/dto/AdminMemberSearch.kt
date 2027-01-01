package com.tistory.shanepark.dutypark.admin.domain.dto

import com.tistory.shanepark.dutypark.admin.domain.enums.AdminLoginMethod
import com.tistory.shanepark.dutypark.admin.domain.enums.AdminMemberSort
import com.tistory.shanepark.dutypark.member.domain.enums.MemberStatus
import org.springframework.data.domain.Sort
import java.time.LocalDate

data class AdminMemberSearch(
    val q: String? = null,
    val sort: AdminMemberSort = AdminMemberSort.LAST_ACTIVE,
    val direction: Sort.Direction? = null,
    val status: MemberStatus? = null,
    val loginMethod: AdminLoginMethod? = null,
    val hasTeam: Boolean? = null,
    val activeWithinDays: Int? = null,
    val joinedSince: LocalDate? = null,
) {
    val resolvedDirection: Sort.Direction get() = direction ?: sort.defaultDirection

    companion object {
        const val ACTIVE_WITHIN_DAYS_MAX = 365
    }
}
