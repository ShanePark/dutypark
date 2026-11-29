package com.tistory.shanepark.dutypark.report.domain.enums

/** Actions an admin can take when closing a report as [ReportStatus.RESOLVED]. */
enum class ReportAction {
    DELETE_CONTENT,
    REMOVE_PROFILE_PHOTO,
    RESET_NAME,
    SUSPEND_MEMBER,

    /** 경고/기록: records the decision without changing anything. It cannot be combined with other actions. */
    RECORD_ONLY;

    fun appliesTo(targetType: ReportTargetType): Boolean = when (this) {
        DELETE_CONTENT -> targetType == ReportTargetType.SCHEDULE || targetType == ReportTargetType.TODO
        REMOVE_PROFILE_PHOTO, RESET_NAME -> targetType == ReportTargetType.MEMBER
        SUSPEND_MEMBER, RECORD_ONLY -> true
    }

    val needsReportedMember: Boolean
        get() = this == REMOVE_PROFILE_PHOTO || this == RESET_NAME || this == SUSPEND_MEMBER
}
