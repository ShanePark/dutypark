package com.tistory.shanepark.dutypark.common.slack.advice

import com.tistory.shanepark.dutypark.RestDocsTest
import org.junit.jupiter.api.Test
import org.springframework.http.MediaType
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.content
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.status

class UnknownRouteTest : RestDocsTest() {

    @Test
    fun `unknown api route returns not found error without authentication`() {
        expectApiNotFound(get("/api/this-route-does-not-exist"))
        expectApiNotFound(get("/api"))
    }

    @Test
    fun `unknown api route returns not found error with authentication`() {
        expectApiNotFound(get("/api/this-route-does-not-exist/123").withAuth(TestData.member))
    }

    @Test
    fun `unknown api route with unsupported method still returns not found`() {
        mockMvc.perform(post("/api/this-route-does-not-exist").withAuth(TestData.member))
            .andExpect(status().isNotFound)
    }

    @Test
    fun `unknown non api route keeps empty ok response`() {
        mockMvc.perform(get("/this-route-does-not-exist"))
            .andExpect(status().isOk)
            .andExpect(content().string(""))
        mockMvc.perform(get("/apix/this-route-does-not-exist"))
            .andExpect(status().isOk)
            .andExpect(content().string(""))
    }

    private fun expectApiNotFound(request: MockHttpServletRequestBuilder) {
        mockMvc.perform(request.accept(MediaType.APPLICATION_JSON))
            .andExpect(status().isNotFound)
            .andExpect(jsonPath("$.status").value(404))
            .andExpect(jsonPath("$.code").value("common.notFound"))
    }
}
