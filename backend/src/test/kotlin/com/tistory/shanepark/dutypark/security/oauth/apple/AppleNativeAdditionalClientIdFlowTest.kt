package com.tistory.shanepark.dutypark.security.oauth.apple

import com.tistory.shanepark.dutypark.TestUtils
import com.tistory.shanepark.dutypark.member.domain.entity.MemberSsoRegister
import com.tistory.shanepark.dutypark.member.domain.enums.SsoType
import com.tistory.shanepark.dutypark.member.repository.MemberRepository
import com.tistory.shanepark.dutypark.member.repository.MemberSsoRegisterRepository
import com.tistory.shanepark.dutypark.member.service.MemberSocialAccountService
import com.tistory.shanepark.dutypark.security.oauth.mobile.MobileOAuthPurpose
import com.tistory.shanepark.dutypark.security.reauth.ReauthService
import com.tistory.shanepark.dutypark.security.service.AuthService
import io.jsonwebtoken.Jwts
import jakarta.servlet.http.HttpServletRequest
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import org.mockito.kotlin.any
import org.mockito.kotlin.anyOrNull
import org.mockito.kotlin.argumentCaptor
import org.mockito.kotlin.eq
import org.mockito.kotlin.mock
import org.mockito.kotlin.never
import org.mockito.kotlin.verify
import org.mockito.kotlin.whenever
import java.nio.charset.StandardCharsets
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.interfaces.RSAPublicKey
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import java.util.Base64
import java.util.Date

/**
 * Wires the real client secret factory, identity token verifier and credential service so the
 * client id that reaches Apple is observable end to end for each native app.
 */
class AppleNativeAdditionalClientIdFlowTest {
    private val now = Instant.parse("2026-08-13T00:00:00Z")
    private val clock = Clock.fixed(now, ZoneOffset.UTC)
    private val appleKeys = KeyPairGenerator.getInstance("RSA").apply { initialize(2048) }.generateKeyPair()
    private val signingKeys = KeyPairGenerator.getInstance("EC").apply { initialize(256) }.generateKeyPair()
    private val provider: AppleProviderClient = mock()
    private val repository: AppleOAuthCredentialRepository = mock()
    private val cipher: AppleCredentialCipher = mock()
    private val social: MemberSocialAccountService = mock()
    private val signups: MemberSsoRegisterRepository = mock()
    private val servletRequest: HttpServletRequest = mock()
    private val secrets = AppleClientSecretFactory(
        clock,
        RELEASE_CLIENT_ID,
        "TEAM123",
        "KEY123",
        Base64.getEncoder().encodeToString(signingKeys.private.encoded),
    )
    private val verifier = AppleIdentityTokenVerifier(provider, secrets, TestUtils.jsr310JsonMapper(), clock)
    private val credentials = AppleCredentialService(repository, cipher, provider, secrets, clock)
    private val service = AppleNativeOAuthService(
        verifier,
        provider,
        secrets,
        mock<AppleIdentityTokenReplayService>(),
        credentials,
        social,
        mock<MemberRepository>(),
        signups,
        mock<AuthService>(),
        mock<ReauthService>(),
    )

    @BeforeEach
    fun setUp() {
        whenever(provider.jwks()).thenReturn(AppleJwks(listOf(jwk(appleKeys))))
        whenever(cipher.encrypt(any())).thenAnswer { "encrypted:${it.arguments[0]}" }
        whenever(cipher.decrypt(any())).thenAnswer { (it.arguments[0] as String).removePrefix("encrypted:") }
        whenever(repository.saveAndFlush(any<AppleOAuthCredential>()))
            .thenAnswer { it.arguments[0] as AppleOAuthCredential }
        whenever(social.findMemberByProviderAndSocialId(any(), eq(SUBJECT))).thenReturn(null)
        whenever(signups.save(any<MemberSsoRegister>())).thenAnswer { it.arguments[0] as MemberSsoRegister }
    }

    @Test
    fun `dev app sign in exchanges stores and revokes with the dev client id`() {
        stubProviderExchange(DEV_CLIENT_ID)

        service.exchange(request(identityToken(DEV_CLIENT_ID)), null, servletRequest)

        val exchangeSecret = argumentCaptor<String>()
        verify(provider).exchange(eq(AUTHORIZATION_CODE), eq(DEV_CLIENT_ID), exchangeSecret.capture(), eq(null))
        assertThat(clientSecretSubject(exchangeSecret.firstValue)).isEqualTo(DEV_CLIENT_ID)
        val saved = argumentCaptor<AppleOAuthCredential>()
        verify(repository).saveAndFlush(saved.capture())
        assertThat(saved.firstValue.clientId).isEqualTo(DEV_CLIENT_ID)
        verify(repository, never()).findByProviderAndSocialIdAndClientIdIsNull(any(), any())

        whenever(repository.findAllByProviderAndSocialId(SsoType.APPLE, SUBJECT)).thenReturn(saved.allValues)
        credentials.revokeAndDelete(SUBJECT)

        val revokeSecret = argumentCaptor<String>()
        verify(provider).revoke(eq("$DEV_CLIENT_ID-refresh"), eq(DEV_CLIENT_ID), revokeSecret.capture())
        assertThat(clientSecretSubject(revokeSecret.firstValue)).isEqualTo(DEV_CLIENT_ID)
    }

    @Test
    fun `release app sign in still exchanges and stores with the release client id`() {
        stubProviderExchange(RELEASE_CLIENT_ID)

        service.exchange(request(identityToken(RELEASE_CLIENT_ID)), null, servletRequest)

        val exchangeSecret = argumentCaptor<String>()
        verify(provider).exchange(eq(AUTHORIZATION_CODE), eq(RELEASE_CLIENT_ID), exchangeSecret.capture(), eq(null))
        assertThat(clientSecretSubject(exchangeSecret.firstValue)).isEqualTo(RELEASE_CLIENT_ID)
        val saved = argumentCaptor<AppleOAuthCredential>()
        verify(repository).saveAndFlush(saved.capture())
        assertThat(saved.firstValue.clientId).isEqualTo(RELEASE_CLIENT_ID)
    }

    @Test
    fun `identity token for an audience outside the native client ids is rejected`() {
        val exception = assertThrows<AppleOAuthException> {
            service.exchange(request(identityToken("com.example.other")), null, servletRequest)
        }

        assertThat(exception.message).isEqualTo("auth.apple.credential.invalid")
        verify(provider, never()).exchange(any(), any(), any(), anyOrNull())
        verify(repository, never()).saveAndFlush(any<AppleOAuthCredential>())
    }

    @Test
    fun `native exchange does not accept the web services id audience`() {
        val exception = assertThrows<AppleOAuthException> {
            service.exchange(request(identityToken(WEB_CLIENT_ID)), null, servletRequest)
        }

        assertThat(exception.message).isEqualTo("auth.apple.credential.invalid")
        verify(provider, never()).exchange(any(), any(), any(), anyOrNull())
    }

    private fun stubProviderExchange(clientId: String) {
        whenever(provider.exchange(eq(AUTHORIZATION_CODE), eq(clientId), any(), eq(null))).thenReturn(
            AppleTokenResponse(refresh_token = "$clientId-refresh", id_token = identityToken(clientId, nonce = null))
        )
    }

    private fun request(identityToken: String) = AppleNativeExchangeRequest(
        identityToken = identityToken,
        authorizationCode = AUTHORIZATION_CODE,
        nonce = RAW_NONCE,
        purpose = MobileOAuthPurpose.LOGIN,
    )

    private fun identityToken(audience: String, nonce: String? = sha256Hex(RAW_NONCE)): String = Jwts.builder()
        .header().keyId("apple-kid").and()
        .issuer("https://appleid.apple.com")
        .audience().add(audience).and()
        .subject(SUBJECT)
        .issuedAt(Date.from(now))
        .expiration(Date.from(now.plusSeconds(300)))
        .apply { if (nonce != null) claim("nonce", nonce) }
        .signWith(appleKeys.private, Jwts.SIG.RS256)
        .compact()

    private fun clientSecretSubject(secret: String): String = Jwts.parser()
        .verifyWith(signingKeys.public)
        .clock { Date.from(now) }
        .build()
        .parseSignedClaims(secret)
        .payload
        .subject

    private fun jwk(keyPair: KeyPair): AppleJwk {
        val public = keyPair.public as RSAPublicKey
        return AppleJwk(
            kty = "RSA",
            kid = "apple-kid",
            use = "sig",
            alg = "RS256",
            n = base64Unsigned(public.modulus.toByteArray()),
            e = base64Unsigned(public.publicExponent.toByteArray()),
        )
    }

    private fun base64Unsigned(value: ByteArray): String = Base64.getUrlEncoder().withoutPadding()
        .encodeToString(value.dropWhile { it == 0.toByte() }.toByteArray())

    private fun sha256Hex(value: String): String = MessageDigest.getInstance("SHA-256")
        .digest(value.toByteArray(StandardCharsets.UTF_8))
        .joinToString("") { "%02x".format(it) }

    companion object {
        private const val RELEASE_CLIENT_ID = "io.github.shanepark.dutypark"
        private const val DEV_CLIENT_ID = "io.github.shanepark.dutypark.dev"
        private const val WEB_CLIENT_ID = "io.github.shanepark.dutypark.web"
        private const val AUTHORIZATION_CODE = "authorization-code"
        private const val RAW_NONCE = "raw-nonce-value-that-is-long-enough"
        private const val SUBJECT = "apple-subject"
    }
}
