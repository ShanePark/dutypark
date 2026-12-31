package com.tistory.shanepark.dutypark.common.advice

import com.tistory.shanepark.dutypark.common.domain.dto.DutyParkErrorResponse
import com.tistory.shanepark.dutypark.common.domain.dto.DutyParkFieldError
import com.tistory.shanepark.dutypark.common.exceptions.DutyparkException
import jakarta.persistence.LockTimeoutException
import jakarta.persistence.PessimisticLockException
import org.springframework.core.Ordered
import org.springframework.core.annotation.Order
import org.springframework.dao.PessimisticLockingFailureException
import org.springframework.data.core.PropertyReferenceException
import org.springframework.http.ResponseEntity
import org.springframework.http.converter.HttpMessageNotReadableException
import org.springframework.transaction.TransactionTimedOutException
import org.springframework.web.bind.MethodArgumentNotValidException
import org.springframework.web.bind.MissingServletRequestParameterException
import org.springframework.web.bind.annotation.ExceptionHandler
import org.springframework.web.bind.annotation.ResponseBody
import org.springframework.web.bind.annotation.RestController
import org.springframework.web.bind.annotation.RestControllerAdvice
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException
import org.springframework.web.context.request.RequestContextHolder
import org.springframework.web.context.request.ServletRequestAttributes
import org.springframework.web.multipart.MultipartException
import org.springframework.web.multipart.support.MissingServletRequestPartException

@RestControllerAdvice(annotations = [RestController::class])
@Order(Ordered.HIGHEST_PRECEDENCE)
class RestExceptionControllerAdvice {

    private val codePattern = Regex("^[a-z][a-zA-Z0-9]*(\\.[a-zA-Z0-9]+)+$")

    @ResponseBody
    @ExceptionHandler
    fun dutyparkExceptionHandler(e: DutyparkException): ResponseEntity<DutyParkErrorResponse> {
        request()?.setAttribute("dutypark.logging.exceptionType", e.javaClass.name)
        val defaultCode = when (e.errorCode) {
            401 -> "auth.unauthorized"
            404 -> "common.notFound"
            429 -> "common.rateLimit.exceeded"
            else -> "common.badRequest"
        }
        return errorResponse(
            status = e.errorCode,
            code = normalizeCode(e.message, defaultCode),
        )
    }

    @ResponseBody
    @ExceptionHandler
    fun noSuchElementHandler(e: NoSuchElementException): ResponseEntity<DutyParkErrorResponse> {
        request()?.setAttribute("dutypark.logging.exceptionType", e.javaClass.name)
        return errorResponse(
            status = 404,
            code = normalizeCode(e.message, "common.notFound"),
        )
    }

    @ResponseBody
    @ExceptionHandler
    fun illegalArgumentHandler(e: IllegalArgumentException): ResponseEntity<DutyParkErrorResponse> {
        request()?.setAttribute("dutypark.logging.exceptionType", e.javaClass.name)
        return errorResponse(
            status = 400,
            code = normalizeCode(e.message, "common.badRequest"),
        )
    }

    @ResponseBody
    @ExceptionHandler
    fun methodArgumentTypeMismatchHandler(e: MethodArgumentTypeMismatchException): ResponseEntity<DutyParkErrorResponse> {
        request()?.setAttribute("dutypark.logging.exceptionType", e.javaClass.name)
        return errorResponse(status = 400, code = "common.badRequest")
    }

    @ResponseBody
    @ExceptionHandler
    fun missingRequestParameterHandler(e: MissingServletRequestParameterException): ResponseEntity<DutyParkErrorResponse> {
        request()?.setAttribute("dutypark.logging.exceptionType", e.javaClass.name)
        return errorResponse(status = 400, code = "common.badRequest")
    }

    /** An unknown property in a `sort` parameter. */
    @ResponseBody
    @ExceptionHandler
    fun unknownSortPropertyHandler(e: PropertyReferenceException): ResponseEntity<DutyParkErrorResponse> {
        request()?.setAttribute("dutypark.logging.exceptionType", e.javaClass.name)
        return errorResponse(status = 400, code = "common.badRequest")
    }

    /**
     * An upload without its file. A body that cannot be parsed fails before a handler is resolved, so it
     * does not reach this advice and stays an unhandled error.
     */
    @ResponseBody
    @ExceptionHandler(MissingServletRequestPartException::class, MultipartException::class)
    fun missingFileHandler(e: Exception): ResponseEntity<DutyParkErrorResponse> {
        request()?.setAttribute("dutypark.logging.exceptionType", e.javaClass.name)
        return errorResponse(status = 400, code = "common.badRequest")
    }

    @ResponseBody
    @ExceptionHandler
    fun methodArgumentNotValidHandler(e: MethodArgumentNotValidException): ResponseEntity<DutyParkErrorResponse> {
        request()?.setAttribute("dutypark.logging.exceptionType", e.javaClass.name)
        val fieldErrors = e.bindingResult.fieldErrors.map {
            DutyParkFieldError(
                field = it.field,
                code = normalizeCode(it.defaultMessage, "common.validation.failed"),
            )
        }
        val globalCode = normalizeCode(
            e.bindingResult.globalErrors.firstOrNull()?.defaultMessage,
            "common.validation.failed",
        )
        val code = fieldErrors.firstOrNull()?.code ?: globalCode
        return errorResponse(
            status = 400,
            code = code,
            fieldErrors = fieldErrors,
        )
    }

    @ResponseBody
    @ExceptionHandler
    fun httpMessageNotReadableHandler(e: HttpMessageNotReadableException): ResponseEntity<DutyParkErrorResponse> {
        request()?.setAttribute("dutypark.logging.exceptionType", e.javaClass.name)
        return errorResponse(status = 400, code = "common.badRequest")
    }

    @ResponseBody
    @ExceptionHandler(
        PessimisticLockingFailureException::class,
        PessimisticLockException::class,
        LockTimeoutException::class,
        TransactionTimedOutException::class,
    )
    fun concurrentUpdateHandler(e: Exception): ResponseEntity<DutyParkErrorResponse> {
        request()?.setAttribute("dutypark.logging.exceptionType", e.javaClass.name)
        return errorResponse(status = 409, code = "common.concurrentUpdate")
    }

    private fun errorResponse(
        status: Int,
        code: String,
        details: Map<String, Any?> = emptyMap(),
        fieldErrors: List<DutyParkFieldError> = emptyList(),
    ): ResponseEntity<DutyParkErrorResponse> {
        request()?.setAttribute("dutypark.logging.errorCode", code)
        return ResponseEntity.status(status)
            .body(DutyParkErrorResponse.of(status, code, details, fieldErrors))
    }

    private fun request() = (RequestContextHolder.getRequestAttributes() as? ServletRequestAttributes)?.request

    private fun normalizeCode(candidate: String?, defaultCode: String): String {
        val value = candidate?.trim().orEmpty()
        if (value.isBlank()) {
            return defaultCode
        }
        return if (codePattern.matches(value)) value else defaultCode
    }
}
