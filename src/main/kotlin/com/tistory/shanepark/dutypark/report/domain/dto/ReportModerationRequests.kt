package com.tistory.shanepark.dutypark.report.domain.dto

import com.tistory.shanepark.dutypark.report.domain.enums.ReportAction
import com.tistory.shanepark.dutypark.report.domain.enums.ReportDismissReason
import com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus
import jakarta.validation.constraints.NotBlank
import jakarta.validation.constraints.NotNull
import jakarta.validation.constraints.PositiveOrZero
import jakarta.validation.constraints.Size

/** 조치 후 종결. */
data class ResolveReportRequest(
    val actions: List<ReportAction> = emptyList(),

    /** Replaces the internal memo of this report when present; blank keeps the current memo. */
    @field:Size(max = MEMO_MAX_LENGTH)
    val memo: String? = null,

    val includeSameTargetOpen: Boolean = true,

    @field:PositiveOrZero
    val expectedScheduleVersion: Long? = null,
)

/** 조치 없이 종결. */
data class DismissReportRequest(
    @field:NotNull
    val reason: ReportDismissReason? = null,

    @field:Size(max = MEMO_MAX_LENGTH)
    val memo: String? = null,

    val includeSameTargetOpen: Boolean = true,
)

/** 결정 변경. Only switches between [ReportStatus.RESOLVED] and [ReportStatus.DISMISSED]. */
data class ChangeReportDecisionRequest(
    @field:NotNull
    val status: ReportStatus? = null,

    val dismissReason: ReportDismissReason? = null,

    @field:NotBlank(message = "report.decision.reasonRequired")
    @field:Size(max = 500)
    val reason: String? = null,
)

data class UpdateReportMemoRequest(
    /** Blank or null clears the memo. */
    @field:Size(max = MEMO_MAX_LENGTH)
    val memo: String? = null,
)

const val MEMO_MAX_LENGTH = 1000
