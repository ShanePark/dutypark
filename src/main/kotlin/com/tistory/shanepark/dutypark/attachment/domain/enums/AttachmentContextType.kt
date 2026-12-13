package com.tistory.shanepark.dutypark.attachment.domain.enums

enum class AttachmentContextType {
    SCHEDULE,
    PROFILE,
    // Kept for existing data and account-deletion cleanup; new uploads are not supported.
    TEAM,
    TODO;

    val acceptsUploads: Boolean
        get() = this != TEAM
}
