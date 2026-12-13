package com.tistory.shanepark.dutypark.team.controller

import com.tistory.shanepark.dutypark.RestDocsTest
import com.tistory.shanepark.dutypark.team.domain.dto.TeamScheduleSaveDto
import com.tistory.shanepark.dutypark.team.repository.TeamScheduleRepository
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.http.MediaType
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.status
import java.time.LocalDateTime
import java.util.UUID

class TeamScheduleDescriptionValidationTest : RestDocsTest() {

    @Autowired
    lateinit var teamScheduleRepository: TeamScheduleRepository

    @Test
    fun `team schedule description accepts exactly 5000 characters and rejects longer on create and update`() {
        val team = teamRepository.findById(TestData.team.id!!).orElseThrow()
        team.changeAdmin(memberRepository.findById(TestData.member.id!!).orElseThrow())
        teamRepository.save(team)
        em.flush()
        em.clear()

        val dateTime = LocalDateTime.of(2025, 1, 15, 12, 0)
        val request = TeamScheduleSaveDto(
            teamId = TestData.team.id!!,
            content = "description-limit",
            description = "a".repeat(5000),
            startDateTime = dateTime,
            endDateTime = dateTime.plusHours(1),
        )

        val created = mockMvc.perform(
            post("/api/teams/schedules")
                .contentType(MediaType.APPLICATION_JSON)
                .content(objectMapper.writeValueAsString(request))
                .withAuth(TestData.member)
        ).andExpect(status().isOk).andReturn()
        val savedId = UUID.fromString(objectMapper.readTree(created.response.contentAsString).get("id").stringValue())

        mockMvc.perform(
            post("/api/teams/schedules")
                .contentType(MediaType.APPLICATION_JSON)
                .content(objectMapper.writeValueAsString(request.copy(description = "a".repeat(100_000))))
                .withAuth(TestData.member)
        ).andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("schedule.description.length"))

        mockMvc.perform(
            post("/api/teams/schedules")
                .contentType(MediaType.APPLICATION_JSON)
                .content(objectMapper.writeValueAsString(request.copy(id = savedId, description = "a".repeat(5001))))
                .withAuth(TestData.member)
        ).andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("schedule.description.length"))

        assertThat(teamScheduleRepository.findAll().filter { it.team.id == TestData.team.id }.map { it.description.length })
            .containsExactly(5000)
    }
}
