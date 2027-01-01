package com.tistory.shanepark.dutypark.schedule.timeparsing.service

import com.openai.errors.OpenAIIoException
import com.openai.errors.OpenAIRetryableException
import com.openai.errors.OpenAIServiceException
import com.tistory.shanepark.dutypark.common.config.logger
import com.tistory.shanepark.dutypark.common.logging.auditContext
import com.tistory.shanepark.dutypark.common.slack.SlackEvent
import com.tistory.shanepark.dutypark.common.slack.SlackEventLevel
import com.tistory.shanepark.dutypark.common.slack.notifier.SlackEventNotifier
import com.tistory.shanepark.dutypark.consent.service.AiScheduleParsingConsentService
import com.tistory.shanepark.dutypark.schedule.domain.entity.Schedule
import com.tistory.shanepark.dutypark.schedule.domain.enums.ParsingTimeStatus
import com.tistory.shanepark.dutypark.schedule.domain.enums.ParsingTimeStatus.*
import com.tistory.shanepark.dutypark.schedule.repository.ScheduleRepository
import com.tistory.shanepark.dutypark.schedule.service.ScheduleParsingResultService
import com.tistory.shanepark.dutypark.schedule.timeparsing.domain.ScheduleTimeIndicator
import com.tistory.shanepark.dutypark.schedule.timeparsing.domain.ScheduleTimeParsingRequest
import com.tistory.shanepark.dutypark.schedule.timeparsing.domain.ScheduleTimeParsingResponse
import com.tistory.shanepark.dutypark.schedule.timeparsing.domain.ScheduleTimeParsingTask
import org.springframework.stereotype.Service
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.format.DateTimeParseException

@Service
class ScheduleTimeParsingWorker(
    private val scheduleTimeParsingService: ScheduleTimeParsingService,
    private val scheduleRepository: ScheduleRepository,
    private val slackEventNotifier: SlackEventNotifier,
    private val aiScheduleParsingConsentService: AiScheduleParsingConsentService,
    private val parsingResultService: ScheduleParsingResultService,
) {
    private val log = logger()
    fun run(task: ScheduleTimeParsingTask): Boolean {
        val schedule = findCurrentSchedule(task) ?: return false

        if (!hasCurrentOwnerConsent(task, schedule)) return false
        if (alreadyHaveTimeInfo(task, schedule)) return false
        if (noTimeRelatedText(task, schedule)) return false

        val request = ScheduleTimeParsingRequest(
            date = LocalDate.of(
                schedule.startDateTime.year,
                schedule.startDateTime.monthValue,
                schedule.startDateTime.dayOfMonth,
            ),
            content = schedule.content
        )

        val response: ScheduleTimeParsingResponse
        try {
            response = scheduleTimeParsingService.parseScheduleTime(request)
            val responseMessage = response.toLogMessage(request, parsingLogContext(task, schedule))
            if (response.result) {
                log.info("AI schedule time parsing result: {}", responseMessage)
            } else {
                log.warn("AI schedule time parsing failed: {}", responseMessage)
            }
        } catch (e: Exception) {
            if (e.isInterruption()) {
                Thread.currentThread().interrupt()
                log.info("AI parsing interrupted during shutdown: {}", auditContext(parsingLogContext(task, schedule)))
                return false
            }
            val statusCode = e.httpStatusCode()
            val failureContext = parsingLogContext(task, schedule) + mapOf(
                "exceptionType" to e.javaClass.simpleName,
                "causeType" to e.cause?.javaClass?.simpleName,
                "statusCode" to statusCode,
                "attempt" to task.attempt,
            )
            if (e.isTransientAiFailure()) {
                val retryDelay = task.reserveTransientRetry()
                if (retryDelay != null) {
                    log.warn(
                        "AI parsing failed transiently, retry scheduled: {}",
                        auditContext(failureContext + mapOf("retryDelay" to retryDelay.toString())),
                    )
                    return true
                }
            }
            log.error("AI parsing failed: {}", auditContext(failureContext))
            if (updateStatusIfCurrent(task, schedule, FAILED)) {
                notifyLlmError(
                    failureKind = "REQUEST_EXCEPTION",
                    chips = listOfNotNull(statusCode?.let { "HTTP $it" }, "attempt ${task.attempt}"),
                )
            }
            return true
        }

        if (responseFail(task, response, schedule)) return true
        if (haveNoTimeInfo(task, response, schedule)) return true

        try {
            val parsedStart = LocalDateTime.parse(response.startDateTime.toString())
            val parsedEnd = LocalDateTime.parse(response.endDateTime.toString())
            if (parsedStart.toLocalDate() != request.date ||
                parsedEnd.toLocalDate() != request.date ||
                parsedEnd.isBefore(parsedStart)
            ) {
                log.warn(
                    "Rejected out-of-range AI dateTime: {}",
                    auditContext(
                        parsingLogContext(task, schedule) + mapOf(
                            "expectedDate" to request.date,
                            "parsedStart" to parsedStart,
                            "parsedEnd" to parsedEnd,
                        )
                    ),
                )
                updateStatusIfCurrent(task, schedule, FAILED)
                return true
            }
            applyParsingResultIfCurrent(
                task = task,
                schedule = schedule,
                parsedStart = parsedStart,
                parsedEnd = parsedEnd,
                contentWithoutTime = response.content ?: "",
            )
        } catch (e: DateTimeParseException) {
            log.warn(
                "Failed to parse AI dateTime fields: {}",
                auditContext(
                    parsingLogContext(task, schedule) + mapOf("exceptionType" to e.javaClass.simpleName)
                ),
            )
            updateStatusIfCurrent(task, schedule, FAILED)
        }
        return true
    }

    private fun Throwable.isInterruption(): Boolean {
        var current: Throwable? = this
        while (current != null) {
            if (current is InterruptedException) return true
            current = current.cause
        }
        return false
    }

    private fun Throwable.httpStatusCode(): Int? =
        causeChain().filterIsInstance<OpenAIServiceException>().firstOrNull()?.statusCode()

    // 429, 5xx and network failures (including timeouts) usually clear up on their own, unlike other 4xx.
    private fun Throwable.isTransientAiFailure(): Boolean = causeChain().any {
        it is OpenAIIoException ||
            it is OpenAIRetryableException ||
            (it is OpenAIServiceException && (it.statusCode() == 429 || it.statusCode() >= 500))
    }

    private fun Throwable.causeChain(): Sequence<Throwable> = generateSequence(this) { it.cause }.take(10)

    private fun parsingLogContext(task: ScheduleTimeParsingTask, schedule: Schedule): Map<String, Any?> = mapOf(
        "scheduleId" to task.scheduleId,
        "parsingGeneration" to task.parsingGeneration,
        "memberId" to schedule.member.id,
    )

    private fun findCurrentSchedule(task: ScheduleTimeParsingTask): Schedule? {
        val schedule = scheduleRepository.findById(task.scheduleId).orElse(null) ?: return null
        if (task.isExpired(schedule) || schedule.parsingTimeStatus != WAIT) return null
        return schedule
    }

    private fun haveNoTimeInfo(
        task: ScheduleTimeParsingTask,
        response: ScheduleTimeParsingResponse,
        schedule: Schedule
    ): Boolean {
        if (response.hasTime) {
            return false
        }
        updateStatusIfCurrent(task, schedule, NO_TIME_INFO)
        return true
    }

    private fun responseFail(
        task: ScheduleTimeParsingTask,
        response: ScheduleTimeParsingResponse,
        schedule: Schedule
    ): Boolean {
        if (response.result) {
            return false
        }
        val updated = updateStatusIfCurrent(task, schedule, FAILED)

        if (updated && (response.errorMessage != null || response.rawResponse != null)) {
            notifyLlmError(failureKind = "INVALID_RESPONSE")
        }
        return true
    }

    private fun alreadyHaveTimeInfo(task: ScheduleTimeParsingTask, schedule: Schedule): Boolean {
        if (schedule.hasTimeInfo() || schedule.startDateTime != schedule.endDateTime) {
            updateStatusIfCurrent(task, schedule, ALREADY_HAVE_TIME_INFO)
            return true
        }
        return false
    }

    private fun noTimeRelatedText(task: ScheduleTimeParsingTask, schedule: Schedule): Boolean {
        if (ScheduleTimeIndicator.existsIn(schedule.content)) {
            return false
        }

        updateStatusIfCurrent(task, schedule, NO_TIME_INFO)
        return true
    }

    private fun hasCurrentOwnerConsent(task: ScheduleTimeParsingTask, schedule: Schedule): Boolean {
        if (aiScheduleParsingConsentService.hasCurrentConsent(schedule.member.id!!)) {
            return true
        }
        updateStatusIfCurrent(task, schedule, SKIP)
        return false
    }

    private fun updateStatusIfCurrent(
        task: ScheduleTimeParsingTask,
        schedule: Schedule,
        newStatus: ParsingTimeStatus,
    ): Boolean {
        val updated = scheduleRepository.updateParsingStatusIfCurrent(
            id = task.scheduleId,
            parsingGeneration = task.parsingGeneration,
            expectedStatus = WAIT,
            newStatus = newStatus,
        ) == 1
        if (updated) {
            schedule.parsingTimeStatus = newStatus
        }
        return updated
    }

    private fun applyParsingResultIfCurrent(
        task: ScheduleTimeParsingTask,
        schedule: Schedule,
        parsedStart: LocalDateTime,
        parsedEnd: LocalDateTime,
        contentWithoutTime: String,
    ): Boolean {
        val updated = parsingResultService.applyParsingResultIfCurrent(
            id = task.scheduleId,
            parsingGeneration = task.parsingGeneration,
            expectedStatus = WAIT,
            newStatus = PARSED,
            startDateTime = parsedStart,
            endDateTime = parsedEnd,
            contentWithoutTime = contentWithoutTime,
        ) == 1
        if (updated) {
            schedule.parsingTimeStatus = PARSED
            schedule.startDateTime = parsedStart
            schedule.endDateTime = parsedEnd
            schedule.contentWithoutTime = contentWithoutTime
        }
        return updated
    }

    private fun notifyLlmError(failureKind: String, chips: List<String> = emptyList()) {
        slackEventNotifier.send(
            SlackEvent(
                emoji = "⚠️",
                title = "LLM time parsing failed",
                headline = failureKind,
                chips = chips,
                level = SlackEventLevel.ALERT,
            )
        )
    }

}
