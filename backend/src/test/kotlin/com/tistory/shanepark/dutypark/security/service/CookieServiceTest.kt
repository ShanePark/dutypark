package com.tistory.shanepark.dutypark.security.service

import com.tistory.shanepark.dutypark.security.config.CookieConfig
import com.tistory.shanepark.dutypark.security.config.JwtConfig
import jakarta.servlet.http.Cookie
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import org.springframework.http.HttpHeaders
import org.springframework.mock.web.MockHttpServletRequest
import org.springframework.mock.web.MockHttpServletResponse
import java.time.Instant

class CookieServiceTest {

    private val cookieService = CookieService(
        cookieConfig = CookieConfig(secure = false, sameSite = "Lax", domain = "example.com"),
        jwtConfig = JwtConfig(secret = "secret", tokenValidityInSeconds = 600, refreshTokenValidityInDays = 7)
    )

    @Test
    fun `setTokenCookies adds access and refresh cookies`() {
        val response = MockHttpServletResponse()

        cookieService.setTokenCookies(response, "access-token", "refresh-token")

        val cookies = response.getHeaders(HttpHeaders.SET_COOKIE)
        assertThat(cookies.map { it.substringBefore("=") })
            .containsExactlyInAnyOrder("access_token", "access_token_expires_at", "refresh_token")
        assertThat(cookies.any { it.contains("access_token=access-token") }).isTrue
        assertThat(cookies.any { it.contains("refresh_token=refresh-token") }).isTrue
        assertThat(cookies).allSatisfy {
            assertThat(it).contains("SameSite=Lax", "Domain=example.com")
        }
        assertThat(cookies.filterNot { it.startsWith("access_token_expires_at=") }).hasSize(2).allSatisfy {
            assertThat(it).contains("HttpOnly")
        }
    }

    @Test
    fun `secure cookie configuration emits Secure on every cookie and HttpOnly on every token cookie`() {
        val secureCookieService = CookieService(
            cookieConfig = CookieConfig(secure = true, sameSite = "Lax", domain = "example.com"),
            jwtConfig = JwtConfig(secret = "secret", tokenValidityInSeconds = 600, refreshTokenValidityInDays = 7),
        )
        val response = MockHttpServletResponse()

        secureCookieService.setTokenCookies(response, "access-token", "refresh-token")
        secureCookieService.clearTokenCookies(response)

        val cookies = response.getHeaders(HttpHeaders.SET_COOKIE)
        assertThat(cookies).hasSize(6).allSatisfy {
            assertThat(it).contains("Secure", "SameSite=Lax")
        }
        assertThat(cookies.filterNot { it.startsWith("access_token_expires_at=") }).hasSize(4).allSatisfy {
            assertThat(it).contains("HttpOnly")
        }
    }

    @Test
    fun `expiry cookie is readable by scripts and holds only the access token expiry`() {
        val response = MockHttpServletResponse()

        val before = Instant.now().epochSecond
        cookieService.setAccessTokenCookie(response, "access-token")
        val after = Instant.now().epochSecond

        val cookie = response.getHeaders(HttpHeaders.SET_COOKIE).single { it.startsWith("access_token_expires_at=") }
        assertThat(cookie.substringAfter("=").substringBefore(";").toLong()).isBetween(before + 600, after + 600)
        assertThat(cookie).contains("Path=/;", "Max-Age=${7 * 24 * 60 * 60}").doesNotContain("HttpOnly", "access-token")
    }

    @Test
    fun `session without an expiry cookie gets one that already expired`() {
        val request = MockHttpServletRequest().apply { setCookies(Cookie("refresh_token", "refresh-token")) }
        val response = MockHttpServletResponse()

        cookieService.addMissingExpiryCookie(request, response)

        val cookie = response.getHeaders(HttpHeaders.SET_COOKIE).single()
        assertThat(cookie).startsWith("access_token_expires_at=0;")
    }

    @Test
    fun `expiry cookie is not added for guests or when already present`() {
        val response = MockHttpServletResponse()

        cookieService.addMissingExpiryCookie(MockHttpServletRequest(), response)
        cookieService.addMissingExpiryCookie(
            MockHttpServletRequest().apply {
                setCookies(Cookie("refresh_token", "refresh-token"), Cookie("access_token_expires_at", "1766300000"))
            },
            response,
        )

        assertThat(response.getHeaders(HttpHeaders.SET_COOKIE)).isEmpty()
    }

    @Test
    fun `setAccessTokenCookie sets path and domain`() {
        val response = MockHttpServletResponse()

        cookieService.setAccessTokenCookie(response, "access-token")

        val cookieHeader = response.getHeader(HttpHeaders.SET_COOKIE) ?: ""
        assertThat(cookieHeader).contains("access_token=access-token")
        assertThat(cookieHeader).contains("Path=/")
        assertThat(cookieHeader).contains("Domain=example.com")
        assertThat(cookieHeader).contains("HttpOnly", "SameSite=Lax")
    }

    @Test
    fun `setRefreshTokenCookie sets auth path`() {
        val response = MockHttpServletResponse()

        cookieService.setRefreshTokenCookie(response, "refresh-token")

        val cookieHeader = response.getHeader(HttpHeaders.SET_COOKIE) ?: ""
        assertThat(cookieHeader).contains("refresh_token=refresh-token")
        assertThat(cookieHeader).contains("Path=/api/auth")
        assertThat(cookieHeader).contains("HttpOnly", "SameSite=Lax")
    }

    @Test
    fun `clearTokenCookies sets max age zero`() {
        val response = MockHttpServletResponse()

        cookieService.clearTokenCookies(response)

        val cookies = response.getHeaders(HttpHeaders.SET_COOKIE)
        assertThat(cookies.map { it.substringBefore("=") })
            .containsExactlyInAnyOrder("access_token", "access_token_expires_at", "refresh_token")
        assertThat(cookies.all { it.contains("Max-Age=0") }).isTrue
        assertThat(cookies).allSatisfy {
            assertThat(it).contains("SameSite=Lax", "Domain=example.com")
        }
        assertThat(cookies.filterNot { it.startsWith("access_token_expires_at=") }).hasSize(2).allSatisfy {
            assertThat(it).contains("HttpOnly")
        }
    }

    @Test
    fun `extract tokens from cookies`() {
        val cookies = arrayOf(
            Cookie(CookieService.ACCESS_TOKEN_COOKIE, "access"),
            Cookie(CookieService.REFRESH_TOKEN_COOKIE, "refresh")
        )

        assertThat(cookieService.extractAccessToken(cookies)).isEqualTo("access")
        assertThat(cookieService.extractRefreshToken(cookies)).isEqualTo("refresh")
    }

    @Test
    fun `extract tokens returns null when absent`() {
        val cookies = arrayOf(Cookie("other", "value"))

        assertThat(cookieService.extractAccessToken(cookies)).isNull()
        assertThat(cookieService.extractRefreshToken(cookies)).isNull()
        assertThat(cookieService.extractAccessToken(null)).isNull()
    }

    @Test
    fun `cookie configuration rejects SameSite None without Secure`() {
        assertThrows<IllegalArgumentException> {
            CookieConfig(secure = false, sameSite = "None", domain = "example.com")
        }
    }

    @Test
    fun `cookie configuration rejects invalid domain`() {
        assertThrows<IllegalArgumentException> {
            CookieConfig(secure = true, sameSite = "Lax", domain = "https://example.com/path")
        }
    }
}
