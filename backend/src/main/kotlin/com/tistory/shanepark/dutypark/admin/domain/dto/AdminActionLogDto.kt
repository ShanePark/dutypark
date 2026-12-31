package com.tistory.shanepark.dutypark.admin.domain.dto

import com.tistory.shanepark.dutypark.admin.domain.enums.AdminActionType
import java.time.LocalDateTime
import java.util.UUID

data class AdminActionLogDto(
    val id: Long,
    val action: AdminActionType,
    val actor: AdminActionPartyDto,
    val targetMember: AdminActionPartyDto?,
    val reportId: UUID?,
    val reason: String?,
    val details: Map<String, Any?>?,
    val createdAt: LocalDateTime,
)

/** [id] is null once the member deleted the account; [name] is the snapshot taken at action time. */
data class AdminActionPartyDto(
    val id: Long?,
    val name: String,
)
