package com.tistory.shanepark.dutypark.schedule.timeparsing.domain

import com.fasterxml.jackson.annotation.JsonIgnore
import com.tistory.shanepark.dutypark.common.logging.auditContext

data class ScheduleTimeParsingResponse(
    val result: Boolean = false,
    val hasTime: Boolean = false,
    val startDateTime: String? = null,
    val endDateTime: String? = null,
    val content: String? = null,
    val errorMessage: String? = null,
    val rawResponse: String? = null,
    @get:JsonIgnore
    val errorType: String? = null,
) {
    /** The schedule text and the model's answer are logged only for a failure, to find its cause. */
    fun toLogMessage(
        request: ScheduleTimeParsingRequest,
        context: Map<String, Any?> = emptyMap(),
    ): String {
        val outcome = linkedMapOf(
            "date" to request.date,
            "time" to parsedTimeForLog(),
            "hasTime" to hasTime,
            "result" to result,
        )
        val diagnostics = if (result) emptyMap() else linkedMapOf(
            "contentBefore" to request.content,
            "contentAfter" to contentForLog(),
            "errorType" to errorType,
            "rawResponse" to rawResponse,
        )
        return auditContext(context + outcome + diagnostics)
    }

    private fun contentForLog(): String {
        return content ?: "<null>"
    }

    private fun parsedTimeForLog(): String {
        return when {
            startDateTime == null && endDateTime == null -> "-"
            startDateTime == null -> endDateTime!!
            endDateTime == null || startDateTime == endDateTime -> startDateTime
            else -> "$startDateTime ~ $endDateTime"
        }
    }
}
