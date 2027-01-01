package com.tistory.shanepark.dutypark.policy.controller

import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.policy.domain.entity.PolicyVersion
import com.tistory.shanepark.dutypark.policy.domain.enums.PolicyType
import com.tistory.shanepark.dutypark.policy.repository.PolicyVersionRepository
import org.hamcrest.Matchers.nullValue
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.status
import java.time.Clock
import java.time.LocalDate
import java.time.ZoneId

@AutoConfigureMockMvc
class PolicyControllerTest : DutyparkIntegrationTest() {

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var policyVersionRepository: PolicyVersionRepository

    @Autowired
    lateinit var clock: Clock

    @Test
    fun `get current policies returns nulls when no policies exist`() {
        mockMvc.perform(
            MockMvcRequestBuilders.get("/api/policies/current")
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.terms").value(nullValue()))
            .andExpect(jsonPath("$.privacy").value(nullValue()))
    }

    @Test
    fun `get current policies returns latest versions`() {
        policyVersionRepository.save(
            PolicyVersion(
                policyType = PolicyType.TERMS,
                version = "1.0",
                content = "terms-v1",
                effectiveDate = LocalDate.of(2024, 1, 1)
            )
        )
        policyVersionRepository.save(
            PolicyVersion(
                policyType = PolicyType.TERMS,
                version = "2.0",
                content = "terms-v2",
                effectiveDate = LocalDate.of(2025, 1, 1)
            )
        )
        policyVersionRepository.save(
            PolicyVersion(
                policyType = PolicyType.TERMS,
                version = "3.0",
                content = "future-terms",
                effectiveDate = today().plusDays(1)
            )
        )
        policyVersionRepository.save(
            PolicyVersion(
                policyType = PolicyType.PRIVACY,
                version = "1.0",
                content = "privacy-v1",
                effectiveDate = LocalDate.of(2024, 6, 1)
            )
        )
        policyVersionRepository.save(
            PolicyVersion(
                policyType = PolicyType.PRIVACY,
                version = "1.1",
                content = "privacy-v1.1",
                effectiveDate = LocalDate.of(2024, 12, 1)
            )
        )

        mockMvc.perform(
            MockMvcRequestBuilders.get("/api/policies/current")
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.terms.version").value("2.0"))
            .andExpect(jsonPath("$.privacy.version").value("1.1"))
    }

    @Test
    fun `get current policy returns bad request for invalid type`() {
        mockMvc.perform(
            MockMvcRequestBuilders.get("/api/policies/invalid")
        )
            .andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.status").value(400))
            .andExpect(jsonPath("$.code").value("common.badRequest"))
    }

    @Test
    fun `get current policy returns not found when missing`() {
        mockMvc.perform(
            MockMvcRequestBuilders.get("/api/policies/terms")
        )
            .andExpect(status().isNotFound)
    }

    @Test
    fun `get current policy returns policy by type`() {
        policyVersionRepository.save(
            PolicyVersion(
                policyType = PolicyType.TERMS,
                version = "3.0",
                content = "terms-v3",
                effectiveDate = LocalDate.of(2026, 1, 1)
            )
        )

        mockMvc.perform(
            MockMvcRequestBuilders.get("/api/policies/terms")
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.version").value("3.0"))
            .andExpect(jsonPath("$.policyType").value("TERMS"))
    }

    @Test
    fun `get current AI schedule parsing policy by iOS path`() {
        policyVersionRepository.save(
            PolicyVersion(
                policyType = PolicyType.AI_SCHEDULE_PARSING,
                version = "2026-08-13",
                content = "ai-schedule-parsing-policy",
                effectiveDate = LocalDate.of(2026, 8, 13)
            )
        )

        mockMvc.perform(
            MockMvcRequestBuilders.get("/api/policies/ai-schedule-parsing")
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.version").value("2026-08-13"))
            .andExpect(jsonPath("$.policyType").value("AI_SCHEDULE_PARSING"))
    }

    @Test
    fun `current policies default to Korean and return English for locale en`() {
        saveTranslatedPolicies()

        listOf(
            MockMvcRequestBuilders.get("/api/policies/current"),
            MockMvcRequestBuilders.get("/api/policies/current").param("locale", "ko"),
        ).forEach { request ->
            mockMvc.perform(request)
                .andExpect(status().isOk)
                .andExpect(jsonPath("$.terms.content").value("약관"))
                .andExpect(jsonPath("$.privacy.content").value("개인정보"))
        }

        mockMvc.perform(MockMvcRequestBuilders.get("/api/policies/current").param("locale", "en"))
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.terms.content").value("Terms"))
            .andExpect(jsonPath("$.terms.version").value("2026-08-20"))
            .andExpect(jsonPath("$.terms.effectiveDate").value("2026-08-20"))
            .andExpect(jsonPath("$.privacy.content").value("Privacy"))
            .andExpect(jsonPath("$.privacy.version").value("2026-08-19"))
    }

    @Test
    fun `policy by type returns English for locale en and Korean otherwise`() {
        saveTranslatedPolicies()

        mockMvc.perform(MockMvcRequestBuilders.get("/api/policies/terms").param("locale", "en"))
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.content").value("Terms"))
            .andExpect(jsonPath("$.version").value("2026-08-20"))
        mockMvc.perform(MockMvcRequestBuilders.get("/api/policies/terms"))
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.content").value("약관"))
            .andExpect(jsonPath("$.version").value("2026-08-20"))
    }

    @Test
    fun `locale en falls back to Korean when the policy has no English body`() {
        policyVersionRepository.save(
            PolicyVersion(
                policyType = PolicyType.TERMS,
                version = "2026-01-01",
                content = "한국어 약관",
                effectiveDate = LocalDate.of(2026, 1, 1),
            )
        )

        mockMvc.perform(MockMvcRequestBuilders.get("/api/policies/terms").param("locale", "en"))
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.content").value("한국어 약관"))
        mockMvc.perform(MockMvcRequestBuilders.get("/api/policies/current").param("locale", "en"))
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.terms.content").value("한국어 약관"))
    }

    @Test
    fun `unsupported locale is a bad request`() {
        saveTranslatedPolicies()

        listOf("/api/policies/current", "/api/policies/terms").forEach { path ->
            listOf("ja", "EN", "").forEach { locale ->
                mockMvc.perform(MockMvcRequestBuilders.get(path).param("locale", locale))
                    .andExpect(status().isBadRequest)
                    .andExpect(jsonPath("$.code").value("common.badRequest"))
            }
        }
    }

    private fun saveTranslatedPolicies() {
        policyVersionRepository.save(
            PolicyVersion(
                policyType = PolicyType.TERMS,
                version = "2026-08-20",
                content = "약관",
                contentEn = "Terms",
                effectiveDate = LocalDate.of(2026, 8, 20),
            )
        )
        policyVersionRepository.save(
            PolicyVersion(
                policyType = PolicyType.PRIVACY,
                version = "2026-08-19",
                content = "개인정보",
                contentEn = "Privacy",
                effectiveDate = LocalDate.of(2026, 8, 19),
            )
        )
    }

    private fun today(): LocalDate = LocalDate.now(clock.withZone(ZoneId.of("Asia/Seoul")))
}
