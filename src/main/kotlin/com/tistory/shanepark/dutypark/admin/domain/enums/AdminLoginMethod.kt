package com.tistory.shanepark.dutypark.admin.domain.enums

import com.tistory.shanepark.dutypark.member.domain.enums.SsoType

enum class AdminLoginMethod(val ssoType: SsoType?) {
    EMAIL(null),
    KAKAO(SsoType.KAKAO),
    NAVER(SsoType.NAVER),
    APPLE(SsoType.APPLE),
    ;

    companion object {
        fun of(hasEmailLogin: Boolean, providers: Collection<SsoType>): List<AdminLoginMethod> {
            val sso = providers.sortedBy(SsoType::name).map { provider -> entries.first { it.ssoType == provider } }
            return if (hasEmailLogin) listOf(EMAIL) + sso else sso
        }
    }
}
