package com.tistory.shanepark.dutypark.push.apns.service

import ch.qos.logback.classic.Logger
import ch.qos.logback.classic.spi.ILoggingEvent
import ch.qos.logback.core.read.ListAppender
import com.tistory.shanepark.dutypark.TestUtils
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationType
import com.tistory.shanepark.dutypark.notification.domain.payload.FriendRequestReceivedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.InquiryAnsweredPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.NotificationPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.ProfileNameResetPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TeamInviteReceivedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.ReportReviewedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.NotificationActorSnapshot
import com.tistory.shanepark.dutypark.notification.domain.payload.ScheduleUpdatedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoAssignedPayload
import com.tistory.shanepark.dutypark.notification.dto.NotificationDto
import com.tistory.shanepark.dutypark.push.apns.domain.entity.ApnsInstallation
import com.tistory.shanepark.dutypark.push.apns.domain.repository.ApnsInstallationRepository
import com.tistory.shanepark.dutypark.push.dto.PushNotificationPayload
import com.tistory.shanepark.dutypark.security.domain.entity.RefreshToken
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertDoesNotThrow
import org.mockito.kotlin.any
import org.mockito.kotlin.argumentCaptor
import org.mockito.kotlin.mock
import org.mockito.kotlin.never
import org.mockito.kotlin.times
import org.mockito.kotlin.verify
import org.mockito.kotlin.whenever
import org.slf4j.LoggerFactory
import org.springframework.test.util.ReflectionTestUtils
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec
import java.time.Clock
import java.time.Instant
import java.time.LocalDateTime
import java.util.Base64
import java.util.UUID
import java.util.concurrent.CompletableFuture

class ApnsPushServiceTest {
    private val repository: ApnsInstallationRepository = mock()
    private val objectMapper = TestUtils.jsr310JsonMapper()

    @Test
    fun `schedule update push names only changed fields in canonical order`() {
        val notification = NotificationDto(
            id = UUID.randomUUID(), type = NotificationType.SCHEDULE_UPDATED,
            referenceType = null, referenceId = null, actorId = 2L,
            payload = ScheduleUpdatedPayload(
                actor = NotificationActorSnapshot("Editor", false, 0), scheduleVersion = 3,
                changedFields = listOf("TIME", "TITLE"),
            ),
            isRead = false, createdAt = LocalDateTime.now(),
        )
        val result = disabledService().buildPayload(
            PushNotificationPayload(type = NotificationType.SCHEDULE_UPDATED, notification = notification),
        )
        @Suppress("UNCHECKED_CAST")
        val alert = (result["aps"] as Map<String, Any>)["alert"] as Map<String, Any>
        assertThat(alert["loc-key"]).isEqualTo("notifications.items.scheduleUpdatedTitleTime")
        assertThat(alert["loc-args"]).isEqualTo(listOf("Editor"))
        assertThat(objectMapper.writeValueAsString(result)).doesNotContain("scheduleVersion", "before", "after")
    }

    @Test
    fun `sender is a no-op until Apple credentials are configured`() {
        val service = disabledService()

        assertDoesNotThrow {
            service.sendToMember(
                memberId = 1L,
                payload = PushNotificationPayload(type = NotificationType.FRIEND_REQUEST_RECEIVED),
            )
        }

        verify(repository, never()).findAllDeliverableByMemberId(any(), any())
    }

    @Test
    fun `sender uses sandbox host and minimal localized payload`() {
        val httpClient: HttpClient = mock()
        val response: HttpResponse<String> = mock()
        whenever(response.statusCode()).thenReturn(200)
        whenever(httpClient.sendAsync(any(), any<HttpResponse.BodyHandler<String>>()))
            .thenReturn(CompletableFuture.completedFuture(response))
        whenever(repository.findAllDeliverableByMemberId(any(), any())).thenReturn(
            listOf(ApnsInstallation(refreshToken(), "abc123", sandbox = true))
        )
        val service = enabledService(httpClient)

        service.sendToMember(
            1L,
            PushNotificationPayload(
                type = NotificationType.FRIEND_REQUEST_RECEIVED,
                notificationId = "notification-id",
                unreadCount = 3,
                url = "/friends",
            ),
        )

        val requestCaptor = argumentCaptor<HttpRequest>()
        verify(httpClient).sendAsync(requestCaptor.capture(), any<HttpResponse.BodyHandler<String>>())
        val request = requestCaptor.firstValue
        assertThat(request.uri().host).isEqualTo("api.sandbox.push.apple.com")
        assertThat(request.headers().firstValue("apns-topic")).hasValue("io.github.shanepark.dutypark")
        assertThat(request.headers().firstValue("authorization").orElse("")).startsWith("bearer ")
        assertThat(jwtKeyId(request)).isEqualTo("KEYID123")

        val body = request.bodyPublisher().orElseThrow().let { publisher ->
            val subscriber = BodySubscriber()
            publisher.subscribe(subscriber)
            subscriber.body.join().decodeToString()
        }
        assertThat(body).contains("notifications.items.friendRequestReceivedFallback")
        assertThat(body).contains("\"badge\":3")
        assertThat(body).contains("\"notificationId\":\"notification-id\"")
        assertThat(body).contains("\"url\":\"/friends\"")
    }

    @Test
    fun `sender uses the installation bundle id as the topic`() {
        val httpClient: HttpClient = successfulHttpClient()
        whenever(repository.findAllDeliverableByMemberId(any(), any())).thenReturn(
            listOf(
                ApnsInstallation(refreshToken(), "dev-token", sandbox = true, bundleId = "io.github.shanepark.dutypark.dev"),
                ApnsInstallation(refreshToken(), "release-token", sandbox = false),
            )
        )

        enabledService(httpClient).sendToMember(
            1L,
            PushNotificationPayload(type = NotificationType.FRIEND_REQUEST_RECEIVED),
        )

        val captor = argumentCaptor<HttpRequest>()
        verify(httpClient, times(2)).sendAsync(captor.capture(), any<HttpResponse.BodyHandler<String>>())
        val topicsByToken = captor.allValues.associate {
            it.uri().path.substringAfterLast('/') to it.headers().firstValue("apns-topic").orElseThrow()
        }
        assertThat(topicsByToken).containsExactlyInAnyOrderEntriesOf(
            mapOf(
                "dev-token" to "io.github.shanepark.dutypark.dev",
                "release-token" to "io.github.shanepark.dutypark",
            )
        )
    }

    @Test
    fun `sender removes only installation rejected as unregistered`() {
        val httpClient: HttpClient = mock()
        val response: HttpResponse<String> = mock()
        whenever(response.statusCode()).thenReturn(410)
        whenever(httpClient.sendAsync(any(), any<HttpResponse.BodyHandler<String>>()))
            .thenReturn(CompletableFuture.completedFuture(response))
        val installation = ApnsInstallation(
            refreshToken(),
            "expired-token",
            sandbox = false,
        )
        whenever(repository.findAllDeliverableByMemberId(any(), any())).thenReturn(listOf(installation))

        enabledService(httpClient).sendToMember(
            1L,
            PushNotificationPayload(type = NotificationType.FRIEND_REQUEST_ACCEPTED),
        )

        val requestCaptor = argumentCaptor<HttpRequest>()
        verify(httpClient).sendAsync(requestCaptor.capture(), any<HttpResponse.BodyHandler<String>>())
        assertThat(requestCaptor.firstValue.uri().host).isEqualTo("api.push.apple.com")
        assertThat(jwtKeyId(requestCaptor.firstValue)).isEqualTo("KEYID123")
        verify(repository).delete(installation)
    }

    @Test
    fun `provider token is reused for repeated sends with the same credential`() {
        val httpClient: HttpClient = successfulHttpClient()
        whenever(repository.findAllDeliverableByMemberId(any(), any())).thenReturn(
            listOf(ApnsInstallation(refreshToken(), "abc123", sandbox = true))
        )
        val service = enabledService(httpClient)

        repeat(2) {
            service.sendToMember(1L, PushNotificationPayload(type = NotificationType.FRIEND_REQUEST_RECEIVED))
        }

        val captor = argumentCaptor<HttpRequest>()
        verify(httpClient, times(2))
            .sendAsync(captor.capture(), any<HttpResponse.BodyHandler<String>>())
        assertThat(captor.allValues.map { it.headers().firstValue("authorization").orElseThrow() })
            .containsExactlyElementsOf(List(2) { captor.firstValue.headers().firstValue("authorization").orElseThrow() })
    }

    @Test
    fun `provider token is refreshed before Apple expiration`() {
        val httpClient: HttpClient = successfulHttpClient()
        val clock: Clock = mock()
        val initial = Instant.parse("2026-08-16T00:00:00Z")
        whenever(clock.instant()).thenReturn(
            initial,
            initial.plusSeconds(49 * 60),
            initial.plusSeconds(50 * 60),
        )
        whenever(repository.findAllDeliverableByMemberId(any(), any())).thenReturn(
            listOf(ApnsInstallation(refreshToken(), "abc123", sandbox = true))
        )
        val service = ApnsPushService(
            repository,
            objectMapper,
            "TEAMID123",
            "KEYID123",
            privateKeyPem(),
            httpClient,
            clock,
        )

        repeat(3) {
            service.sendToMember(1L, PushNotificationPayload(type = NotificationType.FRIEND_REQUEST_RECEIVED))
        }

        val captor = argumentCaptor<HttpRequest>()
        verify(httpClient, times(3)).sendAsync(captor.capture(), any<HttpResponse.BodyHandler<String>>())
        val authorizations = captor.allValues.map { it.headers().firstValue("authorization").orElseThrow() }
        assertThat(authorizations[1]).isEqualTo(authorizations[0])
        assertThat(authorizations[2]).isNotEqualTo(authorizations[0])
    }

    @Test
    fun `failed response logs only validated Apple reason and apns id`() {
        val httpClient: HttpClient = mock()
        val response: HttpResponse<String> = mock()
        whenever(response.statusCode()).thenReturn(403)
        whenever(response.body()).thenReturn("""{"reason":"UnrelatedKeyIdInToken","secret":"do-not-log"}""")
        whenever(response.headers()).thenReturn(
            java.net.http.HttpHeaders.of(mapOf("apns-id" to listOf("550e8400-e29b-41d4-a716-446655440000"))) { _, _ -> true }
        )
        whenever(httpClient.sendAsync(any(), any<HttpResponse.BodyHandler<String>>()))
            .thenReturn(CompletableFuture.completedFuture(response))
        val installation = ApnsInstallation(refreshToken(), "sensitive-device-token", sandbox = true)
        whenever(repository.findAllDeliverableByMemberId(any(), any())).thenReturn(listOf(installation))
        val logger = LoggerFactory.getLogger(ApnsPushService::class.java) as Logger
        val appender = ListAppender<ILoggingEvent>().apply { start() }
        logger.addAppender(appender)

        val notificationId = UUID.fromString("123e4567-e89b-12d3-a456-426614174000")
        try {
            enabledService(httpClient).sendToMember(
                1L,
                PushNotificationPayload(
                    type = NotificationType.FRIEND_REQUEST_RECEIVED,
                    notificationId = notificationId.toString(),
                    notification = NotificationDto(
                        id = notificationId,
                        type = NotificationType.FRIEND_REQUEST_RECEIVED,
                        referenceType = null,
                        referenceId = null,
                        actorId = 2L,
                        payload = FriendRequestReceivedPayload(
                            actor = NotificationActorSnapshot("Actor Name", false, 0),
                        ),
                        isRead = false,
                        createdAt = LocalDateTime.now(),
                    ),
                ),
            )
        } finally {
            logger.detachAppender(appender)
        }

        assertThat(appender.list).hasSize(1)
        assertThat(appender.list.single().formattedMessage)
            .contains(
                "403",
                "UnrelatedKeyIdInToken",
                "550e8400-e29b-41d4-a716-446655440000",
                "FRIEND_REQUEST_RECEIVED",
                notificationId.toString(),
                "Actor Name",
                "2",
                "1",
                installation.getId().toString(),
                "71",
            )
            .doesNotContain("do-not-log", "sensitive-device-token", "bearer")
        assertThat(appender.list.single().throwableProxy).isNull()
    }

    @Test
    fun `transport failure logs safe cause context and push target identifiers`() {
        val httpClient: HttpClient = mock()
        val responseFailure = IllegalStateException("device token=sensitive-device-token endpoint=https://private.example/path")
        whenever(httpClient.sendAsync(any(), any<HttpResponse.BodyHandler<String>>()))
            .thenReturn(CompletableFuture.failedFuture(responseFailure))
        val installation = ApnsInstallation(refreshToken(), "sensitive-device-token", sandbox = true)
        whenever(repository.findAllDeliverableByMemberId(any(), any())).thenReturn(listOf(installation))
        val logger = LoggerFactory.getLogger(ApnsPushService::class.java) as Logger
        val appender = ListAppender<ILoggingEvent>().apply { start() }
        logger.addAppender(appender)

        try {
            enabledService(httpClient).sendToMember(
                1L,
                PushNotificationPayload(
                    type = NotificationType.FRIEND_REQUEST_ACCEPTED,
                    notificationId = "notification-123",
                ),
            )
        } finally {
            logger.detachAppender(appender)
        }

        assertThat(appender.list).hasSize(1)
        val event = appender.list.single()
        assertThat(event.formattedMessage)
            .contains(
                "IllegalStateException",
                "FRIEND_REQUEST_ACCEPTED",
                "notification-123",
                "1",
                installation.getId().toString(),
                "71",
            )
            .doesNotContain("sensitive-device-token", "private.example", "device token=", "bearer")
        assertThat(event.throwableProxy).isNull()
    }

    @Test
    fun `payload passes actor as localization argument`() {
        val notification = NotificationDto(
            id = UUID.randomUUID(),
            type = NotificationType.FRIEND_REQUEST_RECEIVED,
            referenceType = null,
            referenceId = null,
            actorId = 2L,
            payload = FriendRequestReceivedPayload(
                actor = NotificationActorSnapshot("Shane", false, 0),
            ),
            isRead = false,
            createdAt = LocalDateTime.now(),
        )
        val service = disabledService()

        val result = service.buildPayload(
            PushNotificationPayload(type = NotificationType.FRIEND_REQUEST_RECEIVED, notification = notification)
        )

        @Suppress("UNCHECKED_CAST")
        val aps = result["aps"] as Map<String, Any>
        @Suppress("UNCHECKED_CAST")
        val alert = aps["alert"] as Map<String, Any>
        assertThat(alert["loc-key"]).isEqualTo("notifications.items.friendRequestReceived")
        assertThat(alert["loc-args"]).isEqualTo(listOf("Shane"))
    }

    @Test
    fun `inquiry answered payload localizes with subject and falls back when it is blank`() {
        val service = disabledService()

        assertThat(locKeyAndArgs(service, "일정이 보이지 않습니다"))
            .isEqualTo("notifications.items.inquiryAnswered" to listOf("일정이 보이지 않습니다"))
        assertThat(locKeyAndArgs(service, null))
            .isEqualTo("notifications.items.inquiryAnsweredFallback" to null)
        assertThat(locKeyAndArgs(service, "  "))
            .isEqualTo("notifications.items.inquiryAnsweredFallback" to null)
    }

    @Test
    fun `report reviewed and profile name reset use localized alert keys`() {
        val service = disabledService()

        assertThat(locKey(service, NotificationType.REPORT_REVIEWED, ReportReviewedPayload(outcome = "RESOLVED")))
            .isEqualTo("notifications.items.reportReviewedResolved")
        assertThat(locKey(service, NotificationType.REPORT_REVIEWED, ReportReviewedPayload(outcome = "DISMISSED")))
            .isEqualTo("notifications.items.reportReviewedDismissed")
        assertThat(locKey(service, NotificationType.REPORT_REVIEWED, ReportReviewedPayload(outcome = null)))
            .isEqualTo("notifications.items.reportReviewedFallback")
        assertThat(locKey(service, NotificationType.PROFILE_NAME_RESET, ProfileNameResetPayload()))
            .isEqualTo("notifications.items.profileNameReset")
    }

    @Test
    fun `TODO_ASSIGNED uses todoAssigned loc key and args`() {
        val service = disabledService()
        val payload = TodoAssignedPayload(
            actor = NotificationActorSnapshot("Shane", false, 0),
            todoTitle = "보고서 정리",
        )

        assertThat(alertOf(service, NotificationType.TODO_ASSIGNED, payload))
            .isEqualTo("notifications.items.todoAssigned" to listOf("Shane", "보고서 정리"))
    }

    @Test
    fun `TODO_ASSIGNED without actor uses todoAssignedFallback loc key`() {
        val service = disabledService()
        val payload = TodoAssignedPayload(
            actor = NotificationActorSnapshot("  ", false, 0),
            todoTitle = "보고서 정리",
        )

        assertThat(alertOf(service, NotificationType.TODO_ASSIGNED, payload))
            .isEqualTo("notifications.items.todoAssignedFallback" to listOf("보고서 정리"))
    }

    @Test
    fun `TEAM_INVITE_RECEIVED passes actor and team name and falls back without actor`() {
        val service = disabledService()

        assertThat(
            alertOf(
                service,
                NotificationType.TEAM_INVITE_RECEIVED,
                TeamInviteReceivedPayload(actor = NotificationActorSnapshot("Shane", false, 0), teamName = "야간조"),
            )
        ).isEqualTo("notifications.items.teamInviteReceived" to listOf("Shane", "야간조"))
        assertThat(
            alertOf(
                service,
                NotificationType.TEAM_INVITE_RECEIVED,
                TeamInviteReceivedPayload(actor = NotificationActorSnapshot(" ", false, 0), teamName = "야간조"),
            )
        ).isEqualTo("notifications.items.teamInviteReceivedFallback" to listOf("야간조"))
    }

    private fun alertOf(service: ApnsPushService, type: NotificationType, payload: NotificationPayload): Pair<String?, Any?> {
        val notification = NotificationDto(
            id = UUID.randomUUID(),
            type = type,
            referenceType = null,
            referenceId = null,
            actorId = null,
            payload = payload,
            isRead = false,
            createdAt = LocalDateTime.now(),
        )
        val result = service.buildPayload(PushNotificationPayload(type = type, notification = notification))

        @Suppress("UNCHECKED_CAST")
        val alert = (result["aps"] as Map<String, Any>)["alert"] as Map<String, Any>
        return alert["loc-key"] as String? to alert["loc-args"]
    }

    private fun locKey(service: ApnsPushService, type: NotificationType, payload: NotificationPayload): String? {
        val notification = NotificationDto(
            id = UUID.randomUUID(),
            type = type,
            referenceType = null,
            referenceId = null,
            actorId = null,
            payload = payload,
            isRead = false,
            createdAt = LocalDateTime.now(),
        )
        val result = service.buildPayload(PushNotificationPayload(type = type, notification = notification))

        @Suppress("UNCHECKED_CAST")
        val alert = (result["aps"] as Map<String, Any>)["alert"] as Map<String, Any>
        return alert["loc-key"] as String?
    }

    private fun locKeyAndArgs(service: ApnsPushService, subject: String?): Pair<String?, Any?> {
        val notification = NotificationDto(
            id = UUID.randomUUID(),
            type = NotificationType.INQUIRY_ANSWERED,
            referenceType = null,
            referenceId = null,
            actorId = null,
            payload = InquiryAnsweredPayload(subject = subject),
            isRead = false,
            createdAt = LocalDateTime.now(),
        )

        val result = service.buildPayload(
            PushNotificationPayload(type = NotificationType.INQUIRY_ANSWERED, notification = notification)
        )

        @Suppress("UNCHECKED_CAST")
        val aps = result["aps"] as Map<String, Any>
        @Suppress("UNCHECKED_CAST")
        val alert = aps["alert"] as Map<String, Any>
        return alert["loc-key"] as String? to alert["loc-args"]
    }

    private fun enabledService(httpClient: HttpClient) = ApnsPushService(
        repository,
        objectMapper,
        "TEAMID123",
        "KEYID123",
        privateKeyPem(),
        httpClient,
    )

    private fun disabledService() = ApnsPushService(
        repository,
        objectMapper,
        "",
        "",
        "",
    )

    private fun successfulHttpClient(): HttpClient {
        val httpClient: HttpClient = mock()
        val response: HttpResponse<String> = mock()
        whenever(response.statusCode()).thenReturn(200)
        whenever(httpClient.sendAsync(any(), any<HttpResponse.BodyHandler<String>>()))
            .thenReturn(CompletableFuture.completedFuture(response))
        return httpClient
    }

    private fun jwtKeyId(request: HttpRequest): String {
        val authorization = request.headers().firstValue("authorization").orElseThrow()
        val encodedHeader = authorization.removePrefix("bearer ").substringBefore('.')
        val headerJson = String(Base64.getUrlDecoder().decode(encodedHeader))
        return objectMapper.readTree(headerJson).get("kid").asText()
    }

    private fun refreshToken(): RefreshToken = RefreshToken(
        member = Member("member", "member@duty.park", "password"),
        validUntil = LocalDateTime.now().plusDays(1),
        remoteAddr = null,
        userAgent = null,
    ).also { ReflectionTestUtils.setField(it, "id", 71L) }

    private fun privateKeyPem(): String {
        val generator = KeyPairGenerator.getInstance("EC")
        generator.initialize(ECGenParameterSpec("secp256r1"))
        val encoded = Base64.getEncoder().encodeToString(generator.generateKeyPair().private.encoded)
        return "-----BEGIN PRIVATE KEY-----\n$encoded\n-----END PRIVATE KEY-----"
    }

    private class BodySubscriber : java.util.concurrent.Flow.Subscriber<java.nio.ByteBuffer> {
        val body = CompletableFuture<ByteArray>()
        private val bytes = mutableListOf<Byte>()

        override fun onSubscribe(subscription: java.util.concurrent.Flow.Subscription) = subscription.request(Long.MAX_VALUE)

        override fun onNext(item: java.nio.ByteBuffer) {
            while (item.hasRemaining()) bytes += item.get()
        }

        override fun onError(throwable: Throwable) = body.completeExceptionally(throwable).let { Unit }

        override fun onComplete() = body.complete(bytes.toByteArray()).let { Unit }
    }
}
