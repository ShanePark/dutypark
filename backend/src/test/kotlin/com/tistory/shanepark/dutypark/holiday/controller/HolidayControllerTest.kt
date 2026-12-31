package com.tistory.shanepark.dutypark.holiday.controller

import com.tistory.shanepark.dutypark.RestDocsTest
import com.tistory.shanepark.dutypark.common.datagokr.DataGoKrApi
import com.tistory.shanepark.dutypark.holiday.service.HolidayService
import com.tistory.shanepark.dutypark.holiday.service.holidayAPI.HolidayAPIDataGoKr
import com.tistory.shanepark.dutypark.holiday.service.holidayAPI.HolidayAPIDataGoKrTest
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.extension.ExtendWith
import org.mockito.Mock
import org.mockito.Mockito
import org.mockito.junit.jupiter.MockitoExtension
import org.mockito.junit.jupiter.MockitoSettings
import org.mockito.kotlin.any
import org.mockito.kotlin.never
import org.mockito.kotlin.verify
import org.mockito.quality.Strictness
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.restdocs.mockmvc.MockMvcRestDocumentation.document
import org.springframework.restdocs.mockmvc.RestDocumentationRequestBuilders.delete
import org.springframework.restdocs.mockmvc.RestDocumentationRequestBuilders.get
import org.springframework.restdocs.payload.PayloadDocumentation.fieldWithPath
import org.springframework.restdocs.payload.PayloadDocumentation.responseFields
import org.springframework.restdocs.request.RequestDocumentation
import org.springframework.restdocs.request.RequestDocumentation.parameterWithName
import org.springframework.test.util.ReflectionTestUtils
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.status

@ExtendWith(MockitoExtension::class)
@MockitoSettings(strictness = Strictness.LENIENT)
class HolidayControllerTest : RestDocsTest() {

    @Autowired
    private lateinit var holidayService: HolidayService

    @Mock
    private lateinit var dataGoKrApi: DataGoKrApi

    @BeforeEach
    fun setup() {
        Mockito.`when`(dataGoKrApi.getHolidays(any(), any())).thenReturn(HolidayAPIDataGoKrTest.`API_RESPONSE_2023`)
        val holidayAPIDataGoKr = HolidayAPIDataGoKr(dataGoKrApi, "DUMMY_SERVICE_KEY")
        ReflectionTestUtils.setField(holidayService, "holidayAPI", holidayAPIDataGoKr)
    }

    @Test
    fun getHolidays() {
        mockMvc.perform(
            get("/api/holidays")
                .accept("application/json")
                .param("year", "2023")
                .param("month", "5")
        ).andExpect(status().isOk)
            .andDo(
                document(
                    "holiday/get",
                    RequestDocumentation.queryParameters(
                        parameterWithName("year").description("Year"),
                        parameterWithName("month").description("Month")
                    ),
                    responseFields(
                        fieldWithPath("[]").description("Days of the 42-day calendar view for the requested month, including days of the neighbouring months"),
                        fieldWithPath("[].[]").description("Holiday List"),
                        fieldWithPath("[].[].dateName").description("Holiday Name"),
                        fieldWithPath("[].[].isHoliday").description("Is it a Holiday"),
                        fieldWithPath("[].[].localDate").description("Holiday Date")
                    )
                )
            )
    }

    @Test
    fun `out of range year returns an empty calendar without calling the holiday API`() {
        mockMvc.perform(
            get("/api/holidays")
                .accept("application/json")
                .param("year", "2")
                .param("month", "1")
        ).andExpect(status().isOk)
            .andExpect(jsonPath("$.length()").value(42))
            .andExpect(jsonPath("$[*][*]").isEmpty)

        verify(dataGoKrApi, never()).getHolidays(any(), any())
    }

    @Test
    fun resetHolidays() {

        mockMvc.perform(
            delete("/api/holidays")
                .accept("application/json")
                .withAuth(TestData.admin)
        ).andExpect(status().isOk)
            .andDo(document("holiday/reset"))
    }

}
