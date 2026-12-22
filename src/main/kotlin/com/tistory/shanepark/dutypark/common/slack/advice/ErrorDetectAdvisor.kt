package com.tistory.shanepark.dutypark.common.slack.advice

import com.tistory.shanepark.dutypark.common.config.logger
import com.tistory.shanepark.dutypark.common.domain.dto.DutyParkErrorResponse
import com.tistory.shanepark.dutypark.common.logging.auditContext
import com.tistory.shanepark.dutypark.common.slack.SlackEvent
import com.tistory.shanepark.dutypark.common.slack.SlackEventLevel
import com.tistory.shanepark.dutypark.common.slack.notifier.SlackEventNotifier
import jakarta.servlet.http.HttpServletRequest
import org.apache.catalina.connector.ClientAbortException
import org.apache.coyote.CloseNowException
import org.springframework.http.HttpStatus
import org.springframework.http.ResponseEntity
import org.springframework.web.HttpMediaTypeNotSupportedException
import org.springframework.web.HttpRequestMethodNotSupportedException
import org.springframework.web.bind.annotation.ControllerAdvice
import org.springframework.web.bind.annotation.ExceptionHandler
import org.springframework.web.bind.annotation.ResponseBody
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException
import org.springframework.web.context.request.async.AsyncRequestNotUsableException
import org.springframework.web.servlet.HandlerMapping
import org.springframework.web.servlet.resource.NoResourceFoundException
import java.util.Collections
import java.util.IdentityHashMap

@ControllerAdvice
class ErrorDetectAdvisor(
    private val slackEventNotifier: SlackEventNotifier,
) {
    private val log = logger()

    private companion object {
        private const val MAX_EXCEPTION_CAUSE_DEPTH = 8
        private const val MAX_STACK_TRACE_FRAMES = 32
        private const val NOT_FOUND_CODE = "common.notFound"
        private const val BAD_REQUEST_CODE = "common.badRequest"

        private val CONNECTION_TERMINATION_EXCEPTIONS: Set<Class<out Exception>> = setOf(
            ClientAbortException::class.java,
            CloseNowException::class.java,
            AsyncRequestNotUsableException::class.java
        )
        private val NOT_NOTIFY_EXCEPTIONS: Set<Class<out Exception>> =
            CONNECTION_TERMINATION_EXCEPTIONS + NoResourceFoundException::class.java
    }

    @ExceptionHandler(HttpRequestMethodNotSupportedException::class)
    @ResponseBody
    fun handleMethodNotSupported(
        req: HttpServletRequest,
        e: HttpRequestMethodNotSupportedException
    ): ResponseEntity<Void> {
        return ResponseEntity.status(404).build()
    }

    /** Handled here because it can also be thrown before a controller is chosen, like the method check above. */
    @ExceptionHandler(HttpMediaTypeNotSupportedException::class)
    @ResponseBody
    fun handleMediaTypeNotSupported(
        req: HttpServletRequest,
        e: HttpMediaTypeNotSupportedException
    ): ResponseEntity<DutyParkErrorResponse> {
        val status = HttpStatus.UNSUPPORTED_MEDIA_TYPE.value()
        req.setAttribute("dutypark.logging.exceptionType", e.javaClass.name)
        req.setAttribute("dutypark.logging.errorCode", BAD_REQUEST_CODE)
        return ResponseEntity.status(status).body(DutyParkErrorResponse.of(status, BAD_REQUEST_CODE))
    }

    /**
     * API clients need a 404 with the standard error body for routes that do not exist. Other paths
     * get an empty response (a null body here, like the void catch-all handler).
     */
    @ExceptionHandler(NoResourceFoundException::class)
    @ResponseBody
    fun handleNoResourceFound(
        req: HttpServletRequest,
        e: NoResourceFoundException
    ): ResponseEntity<DutyParkErrorResponse>? {
        if (!isApiRequest(req)) {
            return null
        }
        val status = HttpStatus.NOT_FOUND.value()
        req.setAttribute("dutypark.logging.exceptionType", e.javaClass.name)
        req.setAttribute("dutypark.logging.errorCode", NOT_FOUND_CODE)
        return ResponseEntity.status(status).body(DutyParkErrorResponse.of(status, NOT_FOUND_CODE))
    }

    @ExceptionHandler(IllegalArgumentException::class)
    @ResponseBody
    fun handleIllegalArgumentException(
        req: HttpServletRequest,
        e: IllegalArgumentException
    ): ResponseEntity<Map<String, String>> {
        return ResponseEntity.badRequest().body(mapOf("error" to (e.message ?: "Bad Request")))
    }

    @ExceptionHandler(MethodArgumentTypeMismatchException::class)
    @ResponseBody
    fun handleMethodArgumentTypeMismatch(
        e: MethodArgumentTypeMismatchException
    ): ResponseEntity<Map<String, String>> {
        return ResponseEntity.badRequest().body(mapOf("error" to e.message))
    }

    @ExceptionHandler(Exception::class)
    fun handleException(_req: HttpServletRequest, e: Exception) {
        if (isNotNotify(e))
            return

        try {
            slackEventNotifier.send(
                SlackEvent(
                    emoji = "🔥",
                    title = "Unhandled error",
                    headline = exceptionType(e),
                    chips = listOf(_req.method, pathPattern(_req)),
                    level = SlackEventLevel.ALERT,
                )
            )
        } catch (notificationFailure: Throwable) {
            log.error(
                "Failed to send Slack notification (exception={})",
                notificationFailure.javaClass.name,
            )
        }
        log.error(
            "Unhandled request exception (method={}, pathPattern={}, context={})\n{}",
            _req.method,
            pathPattern(_req),
            auditContext(emptyMap()),
            exceptionTrace(e),
        )
        throw e
    }

    /** 예외 클래스명은 운영 분류에 필요하지만 예외 메시지·stack trace는 사용자 입력을 포함할 수 있다. */
    private fun exceptionType(e: Exception): String = e.javaClass.simpleName.ifEmpty { e.javaClass.name }

    private fun isNotNotify(e: Exception): Boolean {
        if (NOT_NOTIFY_EXCEPTIONS.any { exceptionType -> exceptionType.isInstance(e) }) {
            return true
        }
        return causeChain(e).drop(1).any { cause ->
            CONNECTION_TERMINATION_EXCEPTIONS.any { exceptionType -> exceptionType.isInstance(cause) }
        }
    }

    private fun isApiRequest(req: HttpServletRequest): Boolean {
        val path = req.requestURI.removePrefix(req.contextPath)
        return path == "/api" || path.startsWith("/api/")
    }

    private fun pathPattern(req: HttpServletRequest): String =
        req.getAttribute(HandlerMapping.BEST_MATCHING_PATTERN_ATTRIBUTE) as? String ?: "<unmatched>"

    /** Stack frames and exception types aid diagnosis without logging potentially sensitive exception messages. */
    private fun exceptionTrace(exception: Throwable): String = buildString {
        causeChain(exception).take(MAX_EXCEPTION_CAUSE_DEPTH).forEachIndexed { depth, current ->
            if (depth > 0) append("\nCaused by: ")
            append(current.javaClass.name)

            val frames = current.stackTrace
            frames.take(MAX_STACK_TRACE_FRAMES).forEach { frame ->
                append("\n\tat ").append(frame)
            }
            if (frames.size > MAX_STACK_TRACE_FRAMES) {
                append("\n\t... ").append(frames.size - MAX_STACK_TRACE_FRAMES).append(" more")
            }
        }
    }

    private fun causeChain(exception: Throwable): Sequence<Throwable> = sequence {
        val seen = Collections.newSetFromMap(IdentityHashMap<Throwable, Boolean>())
        var current: Throwable? = exception
        while (current != null && seen.add(current)) {
            yield(current)
            current = current.cause
        }
    }

}
