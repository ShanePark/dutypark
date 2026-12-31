package com.tistory.shanepark.dutypark.security.controller

import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.member.domain.entity.MemberSocialAccount
import com.tistory.shanepark.dutypark.member.domain.enums.SsoType
import com.tistory.shanepark.dutypark.member.repository.MemberSocialAccountRepository
import com.tistory.shanepark.dutypark.security.config.SharedWebSessionConfig
import jakarta.servlet.Filter
import jakarta.servlet.http.Cookie
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.runner.WebApplicationContextRunner
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc
import org.springframework.context.annotation.Import
import org.springframework.http.HttpHeaders
import org.springframework.http.MediaType
import org.springframework.mock.web.MockCookie
import org.springframework.test.context.TestPropertySource
import org.springframework.test.context.jdbc.Sql
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.cookie
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.header
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.status
import org.springframework.test.web.servlet.setup.DefaultMockMvcBuilder
import org.springframework.test.web.servlet.setup.MockMvcBuilders
import org.springframework.web.context.WebApplicationContext
import org.springframework.web.util.UriComponentsBuilder

@AutoConfigureMockMvc
@Import(WebOAuthSecurityTest.ProviderApiTestConfig::class)
@TestPropertySource(properties = [
    "spring.datasource.url=jdbc:h2:mem:sharedOAuth",
    "dutypark.shared.sessions=true",
    "cookie.secure=true",
])
@Sql("/db/migration/v2/V2.2.66__web_oauth_sessions.sql", executionPhase = Sql.ExecutionPhase.BEFORE_TEST_CLASS)
class SharedWebOAuthSessionTest : DutyparkIntegrationTest() {

    @Autowired
    lateinit var blue: MockMvc

    @Autowired
    lateinit var context: WebApplicationContext

    @Autowired
    lateinit var socialAccounts: MemberSocialAccountRepository

    @Test
    fun `callback after cutover accepts the initiating browser once and rejects another session`() {
        val member = memberRepository.findById(TestData.member.id!!).orElseThrow()
        socialAccounts.saveAndFlush(MemberSocialAccount(member, SsoType.NAVER, "naver-web-security-id"))
        val (browser, state) = authorize()
        val (otherBrowser, _) = authorize()
        val callback = "http://localhost:5173/auth/oauth-callback"

        fun complete(client: MockMvc, session: Cookie) = client.perform(
            get("/api/auth/Oauth2ClientCallback/naver")
                .cookie(session)
                .param("code", "test-code")
                .param("state", state)
        ).andExpect(status().isFound)

        // A second session filter and repository use the same database, with only the browser cookie carried over.
        WebApplicationContextRunner()
            .withParent(context)
            .withPropertyValues("dutypark.shared.sessions=true")
            .withUserConfiguration(SharedWebSessionConfig::class.java)
            .run { peer ->
                assertThat(peer.getBean("sessionRepository")).isNotSameAs(context.getBean("sessionRepository"))
                val green = MockMvcBuilders.webAppContextSetup(context)
                    .addFilters<DefaultMockMvcBuilder>(peer.getBean("springSessionRepositoryFilter", Filter::class.java))
                    .build()
                complete(green, otherBrowser)
                    .andExpect(header().string(HttpHeaders.LOCATION, "$callback#error=oauth_state_invalid"))
                complete(green, browser)
                    .andExpect(header().string(HttpHeaders.LOCATION, "$callback#login=success&redirect=%2F"))
                    .andExpect(cookie().exists("access_token"))
            }
        complete(blue, browser)
            .andExpect(header().string(HttpHeaders.LOCATION, "$callback#error=oauth_state_invalid"))
    }

    private fun authorize(): Pair<Cookie, String> {
        val response = blue.perform(
            post("/api/auth/oauth2/authorize")
                .contentType(MediaType.APPLICATION_JSON)
                .content("""{"provider":"NAVER","purpose":"LOGIN","referer":"/"}""")
        ).andExpect(status().isOk).andReturn().response
        val sessionHeader = response.getHeader(HttpHeaders.SET_COOKIE)
        assertThat(sessionHeader).startsWith("SESSION=").contains("HttpOnly", "Secure", "SameSite=Lax", "Path=/api/auth")
        val url = objectMapper.readTree(response.contentAsString)["authorizationUrl"].stringValue()
        val state = UriComponentsBuilder.fromUriString(url).build().queryParams.getFirst("state")!!
        return MockCookie.parse(sessionHeader!!) to state
    }
}
