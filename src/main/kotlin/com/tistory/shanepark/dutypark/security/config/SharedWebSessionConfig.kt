package com.tistory.shanepark.dutypark.security.config

import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty
import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Configuration
import org.springframework.session.jdbc.config.annotation.web.http.EnableJdbcHttpSession
import org.springframework.session.web.http.CookieSerializer
import org.springframework.session.web.http.DefaultCookieSerializer

@Configuration(proxyBeanMethods = false)
@ConditionalOnProperty(name = ["dutypark.shared.sessions"], havingValue = "true")
@EnableJdbcHttpSession
class SharedWebSessionConfig {

    @Bean
    fun cookieSerializer(cookie: CookieConfig): CookieSerializer = DefaultCookieSerializer().apply {
        setCookieName("SESSION")
        setCookiePath("/api/auth")
        setUseSecureCookie(cookie.secure)
        // Kakao and Naver return to the callback via a cross-site GET.
        setSameSite("Lax")
    }
}
