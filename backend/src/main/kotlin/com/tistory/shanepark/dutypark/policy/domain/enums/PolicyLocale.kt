package com.tistory.shanepark.dutypark.policy.domain.enums

import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException

enum class PolicyLocale {
    KO,
    EN;

    companion object {
        /** Clients that predate English policies send no locale, so a missing value means Korean. */
        fun fromParam(value: String?): PolicyLocale = when (value) {
            null, "ko" -> KO
            "en" -> EN
            else -> throw BadRequestException()
        }
    }
}
