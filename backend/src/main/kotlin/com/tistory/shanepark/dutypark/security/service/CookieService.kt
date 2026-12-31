package com.tistory.shanepark.dutypark.security.service

import com.tistory.shanepark.dutypark.security.config.CookieConfig
import com.tistory.shanepark.dutypark.security.config.JwtConfig
import jakarta.servlet.http.Cookie
import jakarta.servlet.http.HttpServletRequest
import jakarta.servlet.http.HttpServletResponse
import org.springframework.http.HttpHeaders
import org.springframework.http.ResponseCookie
import org.springframework.stereotype.Service
import java.time.Instant

@Service
class CookieService(
    private val cookieConfig: CookieConfig,
    private val jwtConfig: JwtConfig,
) {
    private val refreshTokenMaxAge = jwtConfig.refreshTokenValidityInDays * 24 * 60 * 60

    companion object {
        const val ACCESS_TOKEN_COOKIE = "access_token"
        const val REFRESH_TOKEN_COOKIE = "refresh_token"
        const val ACCESS_TOKEN_EXPIRY_COOKIE = "access_token_expires_at"
    }

    fun setAccessTokenCookie(response: HttpServletResponse, accessToken: String) {
        val cookie = ResponseCookie.from(ACCESS_TOKEN_COOKIE, accessToken)
            .httpOnly(true)
            .secure(cookieConfig.secure)
            .sameSite(cookieConfig.sameSite)
            .path("/")
            .maxAge(jwtConfig.tokenValidityInSeconds)
            .apply { cookieConfig.domain?.takeIf { it.isNotBlank() }?.let { domain(it) } }
            .build()

        response.addHeader(HttpHeaders.SET_COOKIE, cookie.toString())
        addExpiryCookie(
            response,
            value = (Instant.now().epochSecond + jwtConfig.tokenValidityInSeconds).toString(),
            maxAge = refreshTokenMaxAge,
        )
    }

    /**
     * Lets the web client refresh right before a request instead of after a 401. It outlives the
     * access token because its presence also tells the client that a session can be refreshed.
     */
    private fun addExpiryCookie(response: HttpServletResponse, value: String, maxAge: Long) {
        val cookie = ResponseCookie.from(ACCESS_TOKEN_EXPIRY_COOKIE, value)
            .httpOnly(false)
            .secure(cookieConfig.secure)
            .sameSite(cookieConfig.sameSite)
            .path("/")
            .maxAge(maxAge)
            .apply { cookieConfig.domain?.takeIf { it.isNotBlank() }?.let { domain(it) } }
            .build()

        response.addHeader(HttpHeaders.SET_COOKIE, cookie.toString())
    }

    fun setRefreshTokenCookie(response: HttpServletResponse, refreshToken: String) {
        val cookie = ResponseCookie.from(REFRESH_TOKEN_COOKIE, refreshToken)
            .httpOnly(true)
            .secure(cookieConfig.secure)
            .sameSite(cookieConfig.sameSite)
            .path("/api/auth")
            .maxAge(refreshTokenMaxAge)
            .apply { cookieConfig.domain?.takeIf { it.isNotBlank() }?.let { domain(it) } }
            .build()

        response.addHeader(HttpHeaders.SET_COOKIE, cookie.toString())
    }

    fun setTokenCookies(response: HttpServletResponse, accessToken: String, refreshToken: String) {
        setAccessTokenCookie(response, accessToken)
        setRefreshTokenCookie(response, refreshToken)
    }

    fun clearTokenCookies(response: HttpServletResponse) {
        val accessCookie = ResponseCookie.from(ACCESS_TOKEN_COOKIE, "")
            .httpOnly(true)
            .secure(cookieConfig.secure)
            .sameSite(cookieConfig.sameSite)
            .path("/")
            .maxAge(0)
            .apply { cookieConfig.domain?.takeIf { it.isNotBlank() }?.let { domain(it) } }
            .build()

        val refreshCookie = ResponseCookie.from(REFRESH_TOKEN_COOKIE, "")
            .httpOnly(true)
            .secure(cookieConfig.secure)
            .sameSite(cookieConfig.sameSite)
            .path("/api/auth")
            .maxAge(0)
            .apply { cookieConfig.domain?.takeIf { it.isNotBlank() }?.let { domain(it) } }
            .build()

        response.addHeader(HttpHeaders.SET_COOKIE, accessCookie.toString())
        response.addHeader(HttpHeaders.SET_COOKIE, refreshCookie.toString())
        addExpiryCookie(response, value = "", maxAge = 0)
    }

    /** Sessions issued before the expiry cookie existed get an expired one, so the client refreshes them. */
    fun addMissingExpiryCookie(request: HttpServletRequest, response: HttpServletResponse) {
        val cookies = request.cookies ?: return
        if (extractRefreshToken(cookies) != null && cookies.none { it.name == ACCESS_TOKEN_EXPIRY_COOKIE }) {
            addExpiryCookie(response, value = "0", maxAge = refreshTokenMaxAge)
        }
    }

    fun extractAccessToken(cookies: Array<Cookie>?): String? {
        return cookies?.find { it.name == ACCESS_TOKEN_COOKIE }?.value
    }

    fun extractRefreshToken(cookies: Array<Cookie>?): String? {
        return cookies?.find { it.name == REFRESH_TOKEN_COOKIE }?.value
    }
}
