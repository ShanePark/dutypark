package com.tistory.shanepark.dutypark.common.advice

import com.tistory.shanepark.dutypark.common.slack.notifier.SlackEventNotifier
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource
import org.mockito.kotlin.any
import org.mockito.kotlin.clearInvocations
import org.mockito.kotlin.never
import org.mockito.kotlin.verify
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.test.context.SpringBootTest.WebEnvironment.RANDOM_PORT
import org.springframework.boot.test.web.server.LocalServerPort
import org.springframework.test.context.bean.override.mockito.MockitoBean
import tools.jackson.databind.json.JsonMapper
import java.net.URI
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse

/**
 * Multipart parsing happens in Tomcat before a handler is chosen, which MockMvc bypasses.
 * Small limits keep the rejected body under Tomcat's swallow size so the response is read reliably.
 */
@SpringBootTest(
    webEnvironment = RANDOM_PORT,
    properties = [
        "spring.servlet.multipart.max-file-size=1KB",
        "spring.servlet.multipart.max-request-size=1KB",
    ],
)
class MultipartSizeLimitIntegrationTest {

    @LocalServerPort
    var port: Int = 0

    @MockitoBean
    lateinit var slackEventNotifier: SlackEventNotifier

    @ParameterizedTest
    @ValueSource(strings = ["/api/attachments", "/api/duty_batch", "/api/members/profile-photo"])
    fun `an upload over the multipart limit gets the app's too-large error`(path: String) {
        // Ignore the application-ready notification so only an unhandled-error alert would count.
        clearInvocations(slackEventNotifier)
        val boundary = "dutypark-test-boundary"
        val body = buildString {
            append("--$boundary\r\n")
            append("Content-Disposition: form-data; name=\"file\"; filename=\"large.bin\"\r\n")
            append("Content-Type: application/octet-stream\r\n\r\n")
            append("x".repeat(4 * 1024))
            append("\r\n--$boundary--\r\n")
        }
        val request = HttpRequest.newBuilder(URI("http://127.0.0.1:$port$path"))
            .header("Content-Type", "multipart/form-data; boundary=$boundary")
            .method(if (path.endsWith("profile-photo")) "PUT" else "POST", HttpRequest.BodyPublishers.ofString(body))
            .build()

        val response = HttpClient.newHttpClient().send(request, HttpResponse.BodyHandlers.ofString())

        assertThat(response.statusCode()).describedAs(response.body()).isEqualTo(413)
        val json = JsonMapper.builder().build().readTree(response.body())
        assertThat(json.path("status").asInt()).describedAs(response.body()).isEqualTo(413)
        assertThat(json.path("code").asString()).isEqualTo("attachment.size.exceeded")
        verify(slackEventNotifier, never()).send(any())
    }
}
