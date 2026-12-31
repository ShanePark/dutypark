package com.tistory.shanepark.dutypark.schedule.timeparsing.domain

import com.tistory.shanepark.dutypark.schedule.domain.entity.Schedule
import java.time.Duration
import java.util.*

class ScheduleTimeParsingTask(schedule: Schedule) {
    val scheduleId: UUID = schedule.id
    val parsingGeneration: UUID = schedule.parsingGeneration
    private var unexpectedFailureCount: Int = 0

    var attempt: Int = 1
        private set
    private var pendingRetryDelay: Duration? = null

    fun isExpired(schedule: Schedule): Boolean {
        if (schedule.id != scheduleId) {
            throw IllegalArgumentException("Schedule ID does not match: ${schedule.id} != $scheduleId")
        }

        return schedule.parsingGeneration != parsingGeneration
    }

    fun canRetryAfterUnexpectedFailure(maxAttempts: Int = 3): Boolean {
        unexpectedFailureCount++
        return unexpectedFailureCount < maxAttempts
    }

    /** Reserves the next delayed attempt after a transient AI failure, or returns null when none remain. */
    fun reserveTransientRetry(): Duration? {
        val delay = TRANSIENT_RETRY_DELAYS.getOrNull(attempt - 1) ?: return null
        attempt++
        pendingRetryDelay = delay
        return delay
    }

    fun takePendingRetryDelay(): Duration? = pendingRetryDelay.also { pendingRetryDelay = null }

    companion object {
        private val TRANSIENT_RETRY_DELAYS = listOf(
            Duration.ofMinutes(1),
            Duration.ofMinutes(10),
            Duration.ofMinutes(60),
        )
    }

}
