package com.tistory.shanepark.dutypark.common.advice

import com.tistory.shanepark.dutypark.common.domain.dto.DutyParkErrorResponse
import jakarta.servlet.http.HttpServletRequest
import org.springframework.core.Ordered
import org.springframework.core.annotation.Order
import org.springframework.http.HttpStatus
import org.springframework.http.ResponseEntity
import org.springframework.web.bind.annotation.ExceptionHandler
import org.springframework.web.bind.annotation.RestControllerAdvice
import org.springframework.web.multipart.MaxUploadSizeExceededException

/**
 * Multipart parsing fails before a handler is resolved, so unlike [RestExceptionControllerAdvice]
 * this advice is not limited to `@RestController` beans. Otherwise ErrorDetectAdvisor reports the
 * rejection as an unhandled error and the client gets no error code.
 */
@RestControllerAdvice
@Order(Ordered.HIGHEST_PRECEDENCE)
class MultipartSizeLimitAdvice {

    @ExceptionHandler
    fun maxUploadSizeExceeded(
        e: MaxUploadSizeExceededException,
        request: HttpServletRequest,
    ): ResponseEntity<DutyParkErrorResponse> {
        val status = HttpStatus.CONTENT_TOO_LARGE.value()
        request.setAttribute("dutypark.logging.exceptionType", e.javaClass.name)
        request.setAttribute("dutypark.logging.errorCode", CODE)
        return ResponseEntity.status(status).body(DutyParkErrorResponse.of(status, CODE))
    }

    private companion object {
        /** Same code as an attachment over the stored-file limit, which every client already shows. */
        const val CODE = "attachment.size.exceeded"
    }
}
