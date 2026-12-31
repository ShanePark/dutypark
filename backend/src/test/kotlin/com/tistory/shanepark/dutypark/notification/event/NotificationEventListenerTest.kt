package com.tistory.shanepark.dutypark.notification.event

import ch.qos.logback.classic.Level
import ch.qos.logback.classic.Logger
import ch.qos.logback.classic.spi.ILoggingEvent
import ch.qos.logback.core.read.ListAppender
import com.tistory.shanepark.dutypark.member.block.service.BlockService
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.repository.MemberRepository
import com.tistory.shanepark.dutypark.notification.domain.entity.Notification
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationReferenceType
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationType
import com.tistory.shanepark.dutypark.notification.domain.payload.FamilyRequestAcceptedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.FamilyRequestReceivedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.FriendRequestAcceptedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.FriendRequestReceivedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.InquiryAnsweredPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.NotificationActorSnapshot
import com.tistory.shanepark.dutypark.notification.domain.payload.NotificationPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.ProfileNameResetPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.ReportReviewedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.ScheduleTaggedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TeamInviteReceivedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoStatusDonePayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoStatusInProgressPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoStatusTodoPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoAssignedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoTaggedPayload
import com.tistory.shanepark.dutypark.notification.domain.repository.NotificationRepository
import com.tistory.shanepark.dutypark.notification.dto.NotificationDto
import com.tistory.shanepark.dutypark.notification.service.NotificationService
import com.tistory.shanepark.dutypark.push.apns.service.ApnsPushService
import com.tistory.shanepark.dutypark.push.dto.PushNotificationPayload
import com.tistory.shanepark.dutypark.push.service.WebPushService
import com.tistory.shanepark.dutypark.todo.domain.entity.TodoStatus
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertDoesNotThrow
import org.mockito.Mockito.inOrder
import org.mockito.kotlin.any
import org.mockito.kotlin.argumentCaptor
import org.mockito.kotlin.doThrow
import org.mockito.kotlin.eq
import org.mockito.kotlin.mock
import org.mockito.kotlin.times
import org.mockito.kotlin.verify
import org.mockito.kotlin.verifyNoInteractions
import org.mockito.kotlin.whenever
import org.slf4j.LoggerFactory
import org.springframework.test.util.ReflectionTestUtils
import java.util.Optional
import java.util.UUID

class NotificationEventListenerTest {

    private val notificationService: NotificationService = mock()
    private val notificationRepository: NotificationRepository = mock()
    private val memberRepository: MemberRepository = mock()
    private val webPushService: WebPushService = mock()
    private val apnsPushService: ApnsPushService = mock()

    private val blockService: BlockService = mock()

    private val listener = NotificationEventListener(
        notificationService = notificationService,
        notificationRepository = notificationRepository,
        memberRepository = memberRepository,
        webPushService = webPushService,
        apnsPushService = apnsPushService,
        blockService = blockService,
    )

    @Test
    fun `handleFriendRequestSent builds actor snapshot payload and sends push`() {
        val member = memberWithId(1L, "receiver")
        val actor = memberWithId(2L, "actor").apply {
            profilePhotoPath = "actor.jpg"
            profilePhotoVersion = 3
        }
        val requestId = 10L
        val payload = FriendRequestReceivedPayload(actor = actorSnapshot(actor))
        val notification = notificationWith(
            member = member,
            type = NotificationType.FRIEND_REQUEST_RECEIVED,
            referenceType = NotificationReferenceType.FRIEND_REQUEST,
            referenceId = requestId.toString(),
            actorId = actor.id,
            payload = payload,
        )

        whenever(memberRepository.findById(actor.id!!)).thenReturn(Optional.of(actor))
        whenever(
            notificationService.createNotification(
                member.id!!,
                NotificationType.FRIEND_REQUEST_RECEIVED,
                actor.id,
                NotificationReferenceType.FRIEND_REQUEST,
                requestId.toString(),
                payload,
            )
        ).thenReturn(notification)
        whenever(notificationRepository.countByMemberIdAndIsReadFalse(member.id!!)).thenReturn(3)

        listener.handleFriendRequestSent(FriendRequestSentEvent(requestId, actor.id!!, member.id!!))

        verify(notificationService).createNotification(
            member.id!!,
            NotificationType.FRIEND_REQUEST_RECEIVED,
            actor.id,
            NotificationReferenceType.FRIEND_REQUEST,
            requestId.toString(),
            payload,
        )
        val payloadCaptor = argumentCaptor<PushNotificationPayload>()
        val apnsPayloadCaptor = argumentCaptor<PushNotificationPayload>()
        val pushOrder = inOrder(webPushService, apnsPushService)
        pushOrder.verify(webPushService).sendToMember(eq(member.id!!), payloadCaptor.capture())
        pushOrder.verify(apnsPushService).sendToMember(eq(member.id!!), apnsPayloadCaptor.capture())
        assertThat(apnsPayloadCaptor.firstValue).isSameAs(payloadCaptor.firstValue)
        assertThat(payloadCaptor.firstValue.type).isEqualTo(NotificationType.FRIEND_REQUEST_RECEIVED)
        assertThat(payloadCaptor.firstValue.url).isEqualTo("/friends")
        assertThat(payloadCaptor.firstValue.unreadCount).isEqualTo(3)
        assertThat(payloadCaptor.firstValue.notification).isEqualTo(NotificationDto.of(notification, payload))
    }

    @Test
    fun `handleFriendRequestSent keeps generic actor snapshot when actor lookup fails`() {
        val member = memberWithId(1L, "receiver")
        val requestId = 10L
        val payload = FriendRequestReceivedPayload(
            actor = NotificationActorSnapshot(
                name = null,
                hasProfilePhoto = false,
                profilePhotoVersion = 0,
            ),
        )
        val notification = notificationWith(
            member = member,
            type = NotificationType.FRIEND_REQUEST_RECEIVED,
            referenceType = NotificationReferenceType.FRIEND_REQUEST,
            referenceId = requestId.toString(),
            actorId = 2L,
            payload = payload,
        )

        whenever(memberRepository.findById(2L)).thenReturn(Optional.empty())
        whenever(
            notificationService.createNotification(
                member.id!!,
                NotificationType.FRIEND_REQUEST_RECEIVED,
                2L,
                NotificationReferenceType.FRIEND_REQUEST,
                requestId.toString(),
                payload,
            )
        ).thenReturn(notification)
        whenever(notificationRepository.countByMemberIdAndIsReadFalse(member.id!!)).thenReturn(1)

        listener.handleFriendRequestSent(FriendRequestSentEvent(requestId, 2L, member.id!!))

        verify(notificationService).createNotification(
            member.id!!,
            NotificationType.FRIEND_REQUEST_RECEIVED,
            2L,
            NotificationReferenceType.FRIEND_REQUEST,
            requestId.toString(),
            payload,
        )
        val payloadCaptor = argumentCaptor<PushNotificationPayload>()
        verify(webPushService).sendToMember(eq(member.id!!), payloadCaptor.capture())
        assertThat(payloadCaptor.firstValue.type).isEqualTo(NotificationType.FRIEND_REQUEST_RECEIVED)
        assertThat(payloadCaptor.firstValue.url).isEqualTo("/friends")
        assertThat(payloadCaptor.firstValue.notification).isEqualTo(NotificationDto.of(notification, payload))
    }

    @Test
    fun `handleScheduleTagged stores schedule title in payload and sends schedule url`() {
        val member = memberWithId(1L, "receiver")
        val scheduleId = UUID.randomUUID()
        val payload = ScheduleTaggedPayload(
            actor = NotificationActorSnapshot(
                name = null,
                hasProfilePhoto = false,
                profilePhotoVersion = 0,
            ),
            scheduleTitle = "meeting",
        )
        val notification = notificationWith(
            member = member,
            type = NotificationType.SCHEDULE_TAGGED,
            referenceType = NotificationReferenceType.SCHEDULE,
            referenceId = scheduleId.toString(),
            actorId = 2L,
            payload = payload,
        )

        whenever(memberRepository.findById(2L)).thenReturn(Optional.empty())
        whenever(
            notificationService.createNotification(
                member.id!!,
                NotificationType.SCHEDULE_TAGGED,
                2L,
                NotificationReferenceType.SCHEDULE,
                scheduleId.toString(),
                payload,
            )
        ).thenReturn(notification)
        whenever(notificationRepository.countByMemberIdAndIsReadFalse(member.id!!)).thenReturn(0)

        listener.handleScheduleTagged(ScheduleTaggedEvent(scheduleId, 2L, member.id!!, "meeting"))

        verify(notificationService).createNotification(
            member.id!!,
            NotificationType.SCHEDULE_TAGGED,
            2L,
            NotificationReferenceType.SCHEDULE,
            scheduleId.toString(),
            payload,
        )
        val payloadCaptor = argumentCaptor<PushNotificationPayload>()
        verify(webPushService).sendToMember(eq(member.id!!), payloadCaptor.capture())
        assertThat(payloadCaptor.firstValue.type).isEqualTo(NotificationType.SCHEDULE_TAGGED)
        assertThat(payloadCaptor.firstValue.url).isEqualTo("/duty/${member.id}")
        assertThat(payloadCaptor.firstValue.notification).isEqualTo(NotificationDto.of(notification, payload))
    }

    @Test
    fun `handleTodoTagged uses todo payload and todo url`() {
        val member = memberWithId(1L, "receiver")
        val actor = memberWithId(2L, "owner")
        val todoId = UUID.randomUUID()
        val payload = TodoTaggedPayload(
            actor = actorSnapshot(actor),
            todoTitle = "보고서 정리",
        )
        val notification = notificationWith(
            member = member,
            type = NotificationType.TODO_TAGGED,
            referenceType = NotificationReferenceType.TODO,
            referenceId = todoId.toString(),
            actorId = actor.id,
            payload = payload,
        )

        whenever(memberRepository.findById(actor.id!!)).thenReturn(Optional.of(actor))
        whenever(
            notificationService.createNotification(
                member.id!!,
                NotificationType.TODO_TAGGED,
                actor.id,
                NotificationReferenceType.TODO,
                todoId.toString(),
                payload,
            )
        ).thenReturn(notification)
        whenever(notificationRepository.countByMemberIdAndIsReadFalse(member.id!!)).thenReturn(2)

        listener.handleTodoTagged(TodoTaggedEvent(todoId, actor.id!!, member.id!!, "보고서 정리"))

        verify(notificationService).createNotification(
            member.id!!,
            NotificationType.TODO_TAGGED,
            actor.id,
            NotificationReferenceType.TODO,
            todoId.toString(),
            payload,
        )
        val payloadCaptor = argumentCaptor<PushNotificationPayload>()
        verify(webPushService).sendToMember(eq(member.id!!), payloadCaptor.capture())
        assertThat(payloadCaptor.firstValue.type).isEqualTo(NotificationType.TODO_TAGGED)
        assertThat(payloadCaptor.firstValue.url).isEqualTo("/todo")
        assertThat(payloadCaptor.firstValue.unreadCount).isEqualTo(2)
        assertThat(payloadCaptor.firstValue.notification).isEqualTo(NotificationDto.of(notification, payload))
    }

    @Test
    fun `handleTodoAssigned uses todo payload and todo url`() {
        val member = memberWithId(1L, "receiver")
        val actor = memberWithId(2L, "assigner")
        val todoId = UUID.randomUUID()
        val payload = TodoAssignedPayload(
            actor = actorSnapshot(actor),
            todoTitle = "보고서 정리",
        )
        val notification = notificationWith(
            member = member,
            type = NotificationType.TODO_ASSIGNED,
            referenceType = NotificationReferenceType.TODO,
            referenceId = todoId.toString(),
            actorId = actor.id,
            payload = payload,
        )

        whenever(memberRepository.findById(actor.id!!)).thenReturn(Optional.of(actor))
        whenever(
            notificationService.createNotification(
                member.id!!,
                NotificationType.TODO_ASSIGNED,
                actor.id,
                NotificationReferenceType.TODO,
                todoId.toString(),
                payload,
            )
        ).thenReturn(notification)
        whenever(notificationRepository.countByMemberIdAndIsReadFalse(member.id!!)).thenReturn(2)

        listener.handleTodoAssigned(TodoAssignedEvent(todoId, actor.id!!, member.id!!, "보고서 정리"))

        verify(notificationService).createNotification(
            member.id!!,
            NotificationType.TODO_ASSIGNED,
            actor.id,
            NotificationReferenceType.TODO,
            todoId.toString(),
            payload,
        )
        val payloadCaptor = argumentCaptor<PushNotificationPayload>()
        verify(webPushService).sendToMember(eq(member.id!!), payloadCaptor.capture())
        assertThat(payloadCaptor.firstValue.type).isEqualTo(NotificationType.TODO_ASSIGNED)
        assertThat(payloadCaptor.firstValue.url).isEqualTo("/todo")
        assertThat(payloadCaptor.firstValue.unreadCount).isEqualTo(2)
        assertThat(payloadCaptor.firstValue.notification).isEqualTo(NotificationDto.of(notification, payload))
    }

    @Test
    fun `handleTodoStatusChanged maps status to notification type and payload`() {
        val member = memberWithId(1L, "receiver")
        val actor = memberWithId(2L, "actor")
        val todoId = UUID.randomUUID()
        val payload = TodoStatusInProgressPayload(
            actor = actorSnapshot(actor),
            todoTitle = "보고서 정리",
        )
        val notification = notificationWith(
            member = member,
            type = NotificationType.TODO_STATUS_IN_PROGRESS,
            referenceType = NotificationReferenceType.TODO,
            referenceId = todoId.toString(),
            actorId = actor.id,
            payload = payload,
        )

        whenever(memberRepository.findById(actor.id!!)).thenReturn(Optional.of(actor))
        whenever(
            notificationService.createNotification(
                member.id!!,
                NotificationType.TODO_STATUS_IN_PROGRESS,
                actor.id,
                NotificationReferenceType.TODO,
                todoId.toString(),
                payload,
            )
        ).thenReturn(notification)
        whenever(notificationRepository.countByMemberIdAndIsReadFalse(member.id!!)).thenReturn(4)

        listener.handleTodoStatusChanged(
            TodoStatusChangedEvent(
                todoId = todoId,
                actorId = actor.id!!,
                recipientMemberId = member.id!!,
                todoTitle = "보고서 정리",
                newStatus = TodoStatus.IN_PROGRESS,
            )
        )

        verify(notificationService).createNotification(
            member.id!!,
            NotificationType.TODO_STATUS_IN_PROGRESS,
            actor.id,
            NotificationReferenceType.TODO,
            todoId.toString(),
            payload,
        )
        val payloadCaptor = argumentCaptor<PushNotificationPayload>()
        verify(webPushService).sendToMember(eq(member.id!!), payloadCaptor.capture())
        assertThat(payloadCaptor.firstValue.type).isEqualTo(NotificationType.TODO_STATUS_IN_PROGRESS)
        assertThat(payloadCaptor.firstValue.url).isEqualTo("/todo")
        assertThat(payloadCaptor.firstValue.unreadCount).isEqualTo(4)
        assertThat(payloadCaptor.firstValue.notification).isEqualTo(NotificationDto.of(notification, payload))
    }

    @Test
    fun `handleTodoStatusChanged supports todo and done statuses`() {
        val member = memberWithId(1L, "receiver")
        val actor = memberWithId(2L, "actor")
        whenever(memberRepository.findById(actor.id!!)).thenReturn(Optional.of(actor))
        whenever(notificationRepository.countByMemberIdAndIsReadFalse(member.id!!)).thenReturn(1)

        data class TodoCase(
            val status: TodoStatus,
            val type: NotificationType,
            val payload: NotificationPayload,
        )

        val cases = listOf(
            TodoCase(
                status = TodoStatus.TODO,
                type = NotificationType.TODO_STATUS_TODO,
                payload = TodoStatusTodoPayload(actor = actorSnapshot(actor), todoTitle = "초안 작성"),
            ),
            TodoCase(
                status = TodoStatus.DONE,
                type = NotificationType.TODO_STATUS_DONE,
                payload = TodoStatusDonePayload(actor = actorSnapshot(actor), todoTitle = "초안 작성"),
            ),
        )

        cases.forEachIndexed { index, testCase ->
            val todoId = UUID.randomUUID()
            whenever(
                notificationService.createNotification(
                    member.id!!,
                    testCase.type,
                    actor.id,
                    NotificationReferenceType.TODO,
                    todoId.toString(),
                    testCase.payload,
                )
            ).thenReturn(
                notificationWith(
                    member = member,
                    type = testCase.type,
                    referenceType = NotificationReferenceType.TODO,
                    referenceId = todoId.toString(),
                    actorId = actor.id,
                    payload = testCase.payload,
                )
            )

            listener.handleTodoStatusChanged(
                TodoStatusChangedEvent(
                    todoId = todoId,
                    actorId = actor.id!!,
                    recipientMemberId = member.id!!,
                    todoTitle = "초안 작성",
                    newStatus = testCase.status,
                )
            )

            verify(notificationService).createNotification(
                member.id!!,
                testCase.type,
                actor.id,
                NotificationReferenceType.TODO,
                todoId.toString(),
                testCase.payload,
            )
        }

        val payloadCaptor = argumentCaptor<PushNotificationPayload>()
        verify(webPushService, times(2)).sendToMember(eq(member.id!!), payloadCaptor.capture())
        assertThat(payloadCaptor.allValues.map { it.type }).containsExactly(
            NotificationType.TODO_STATUS_TODO,
            NotificationType.TODO_STATUS_DONE,
        )
        assertThat(payloadCaptor.allValues.map { it.url }).containsOnly("/todo")
        assertThat(payloadCaptor.allValues.map { it.notification?.payload }).containsExactly(
            cases[0].payload,
            cases[1].payload,
        )
    }

    @Test
    fun `handleFamilyRequestAccepted uses friends url`() {
        val member = memberWithId(1L, "receiver")
        val actor = memberWithId(2L, "family")
        val payload = FamilyRequestAcceptedPayload(actor = actorSnapshot(actor))
        val notification = notificationWith(
            member = member,
            type = NotificationType.FAMILY_REQUEST_ACCEPTED,
            referenceType = NotificationReferenceType.FRIEND_REQUEST,
            referenceId = null,
            actorId = actor.id,
            payload = payload,
        )

        whenever(memberRepository.findById(actor.id!!)).thenReturn(Optional.of(actor))
        whenever(
            notificationService.createNotification(
                member.id!!,
                NotificationType.FAMILY_REQUEST_ACCEPTED,
                actor.id,
                NotificationReferenceType.FRIEND_REQUEST,
                null,
                payload,
            )
        ).thenReturn(notification)
        whenever(notificationRepository.countByMemberIdAndIsReadFalse(member.id!!)).thenReturn(1)

        listener.handleFamilyRequestAccepted(FamilyRequestAcceptedEvent(member.id!!, actor.id!!))

        val payloadCaptor = argumentCaptor<PushNotificationPayload>()
        verify(webPushService).sendToMember(eq(member.id!!), payloadCaptor.capture())
        assertThat(payloadCaptor.firstValue.url).isEqualTo("/friends")
        assertThat(payloadCaptor.firstValue.notification).isEqualTo(NotificationDto.of(notification, payload))
    }

    @Test
    fun `handleFamilyRequestSent uses friends url`() {
        val member = memberWithId(1L, "receiver")
        val actor = memberWithId(2L, "sender")
        val requestId = 10L
        val payload = FamilyRequestReceivedPayload(actor = actorSnapshot(actor))
        val notification = notificationWith(
            member = member,
            type = NotificationType.FAMILY_REQUEST_RECEIVED,
            referenceType = NotificationReferenceType.FRIEND_REQUEST,
            referenceId = requestId.toString(),
            actorId = actor.id,
            payload = payload,
        )

        whenever(memberRepository.findById(actor.id!!)).thenReturn(Optional.of(actor))
        whenever(
            notificationService.createNotification(
                member.id!!,
                NotificationType.FAMILY_REQUEST_RECEIVED,
                actor.id,
                NotificationReferenceType.FRIEND_REQUEST,
                requestId.toString(),
                payload,
            )
        ).thenReturn(notification)
        whenever(notificationRepository.countByMemberIdAndIsReadFalse(member.id!!)).thenReturn(1)

        listener.handleFamilyRequestSent(FamilyRequestSentEvent(requestId, actor.id!!, member.id!!))

        val payloadCaptor = argumentCaptor<PushNotificationPayload>()
        verify(webPushService).sendToMember(eq(member.id!!), payloadCaptor.capture())
        assertThat(payloadCaptor.firstValue.type).isEqualTo(NotificationType.FAMILY_REQUEST_RECEIVED)
        assertThat(payloadCaptor.firstValue.url).isEqualTo("/friends")
        assertThat(payloadCaptor.firstValue.notification).isEqualTo(NotificationDto.of(notification, payload))
    }

    @Test
    fun `handleFriendRequestAccepted uses friends url`() {
        val member = memberWithId(1L, "receiver")
        val actor = memberWithId(2L, "friend")
        val payload = FriendRequestAcceptedPayload(actor = actorSnapshot(actor))
        val notification = notificationWith(
            member = member,
            type = NotificationType.FRIEND_REQUEST_ACCEPTED,
            referenceType = NotificationReferenceType.FRIEND_REQUEST,
            referenceId = null,
            actorId = actor.id,
            payload = payload,
        )

        whenever(memberRepository.findById(actor.id!!)).thenReturn(Optional.of(actor))
        whenever(
            notificationService.createNotification(
                member.id!!,
                NotificationType.FRIEND_REQUEST_ACCEPTED,
                actor.id,
                NotificationReferenceType.FRIEND_REQUEST,
                null,
                payload,
            )
        ).thenReturn(notification)
        whenever(notificationRepository.countByMemberIdAndIsReadFalse(member.id!!)).thenReturn(1)

        listener.handleFriendRequestAccepted(FriendRequestAcceptedEvent(member.id!!, actor.id!!))

        val payloadCaptor = argumentCaptor<PushNotificationPayload>()
        verify(webPushService).sendToMember(eq(member.id!!), payloadCaptor.capture())
        assertThat(payloadCaptor.firstValue.type).isEqualTo(NotificationType.FRIEND_REQUEST_ACCEPTED)
        assertThat(payloadCaptor.firstValue.url).isEqualTo("/friends")
        assertThat(payloadCaptor.firstValue.notification).isEqualTo(NotificationDto.of(notification, payload))
    }

    @Test
    fun `listener swallows failures from notification creation`() {
        whenever(
            notificationService.createNotification(
                any(),
                any(),
                any(),
                any(),
                any(),
                any(),
            )
        ).doThrow(RuntimeException("boom"))

        assertDoesNotThrow {
            listener.handleFriendRequestSent(FriendRequestSentEvent(1L, 2L, 3L))
        }

        verifyNoInteractions(webPushService)
        verifyNoInteractions(apnsPushService)
    }

    @Test
    fun `notification creation failure logs event and available actor context without unsafe exception text`() {
        val actor = memberWithId(2L, "Actor Name")
        whenever(memberRepository.findById(actor.id!!)).thenReturn(Optional.of(actor))
        whenever(
            notificationService.createNotification(
                any(),
                any(),
                any(),
                any(),
                any(),
                any(),
            )
        ).doThrow(IllegalStateException("https://push.example/private-endpoint"))
        val logger = LoggerFactory.getLogger(NotificationEventListener::class.java) as Logger
        val appender = ListAppender<ILoggingEvent>().apply { start() }
        logger.addAppender(appender)

        try {
            listener.handleFriendRequestSent(FriendRequestSentEvent(10L, actor.id!!, 3L))
        } finally {
            logger.detachAppender(appender)
        }

        val event = appender.list.single()
        assertThat(event.formattedMessage)
            .contains("friend_request_sent", "10", "FRIEND_REQUEST_RECEIVED", "3", "2", "Actor Name")
            .doesNotContain("push.example", "private-endpoint")
        assertThat(event.throwableProxy).isNull()
    }

    @Test
    fun `sends no push when the notification is skipped as a repeat`() {
        val actor = memberWithId(2L, "actor")
        val todoId = UUID.randomUUID()
        whenever(memberRepository.findById(actor.id!!)).thenReturn(Optional.of(actor))
        // createNotification is left unstubbed, so the mock returns null: the skipped result.
        val logger = LoggerFactory.getLogger(NotificationEventListener::class.java) as Logger
        val appender = ListAppender<ILoggingEvent>().apply { start() }
        logger.addAppender(appender)

        try {
            listener.handleTodoAssigned(
                TodoAssignedEvent(todoId = todoId, actorId = actor.id!!, assignedMemberId = 3L, todoTitle = "title")
            )
        } finally {
            logger.detachAppender(appender)
        }

        verifyNoInteractions(webPushService)
        verifyNoInteractions(apnsPushService)
        assertThat(appender.list.filter { it.level == Level.ERROR }).isEmpty()
    }

    @Test
    fun `skips notification and push when actor and recipient are blocked`() {
        whenever(blockService.isBlockedEitherWay(2L, 3L)).thenReturn(true)

        listener.handleFriendRequestSent(FriendRequestSentEvent(1L, 2L, 3L))

        verifyNoInteractions(notificationService)
        verifyNoInteractions(webPushService)
        verifyNoInteractions(apnsPushService)
    }

    @Test
    fun `skips tagged notification when actor and recipient are blocked`() {
        whenever(blockService.isBlockedEitherWay(2L, 3L)).thenReturn(true)

        listener.handleScheduleTagged(
            ScheduleTaggedEvent(
                scheduleId = UUID.randomUUID(),
                ownerId = 2L,
                taggedMemberId = 3L,
                scheduleTitle = "title",
            )
        )

        verifyNoInteractions(notificationService)
        verifyNoInteractions(webPushService)
        verifyNoInteractions(apnsPushService)
    }

    @Test
    fun `handleInquiryAnswered notifies without actor and links to the support history tab`() {
        val member = memberWithId(1L, "receiver")
        val inquiryId = UUID.randomUUID()
        val payload = InquiryAnsweredPayload(subject = "일정이 보이지 않습니다")
        val notification = notificationWith(
            member = member,
            type = NotificationType.INQUIRY_ANSWERED,
            referenceType = NotificationReferenceType.INQUIRY,
            referenceId = inquiryId.toString(),
            actorId = null,
            payload = payload,
        )

        whenever(
            notificationService.createNotification(
                member.id!!,
                NotificationType.INQUIRY_ANSWERED,
                null,
                NotificationReferenceType.INQUIRY,
                inquiryId.toString(),
                payload,
            )
        ).thenReturn(notification)
        whenever(notificationRepository.countByMemberIdAndIsReadFalse(member.id!!)).thenReturn(1)

        listener.handleInquiryAnswered(
            InquiryAnsweredEvent(
                inquiryId = inquiryId,
                memberId = member.id!!,
                subject = "일정이 보이지 않습니다",
            )
        )

        verify(notificationService).createNotification(
            member.id!!,
            NotificationType.INQUIRY_ANSWERED,
            null,
            NotificationReferenceType.INQUIRY,
            inquiryId.toString(),
            payload,
        )
        verifyNoInteractions(blockService)
        val payloadCaptor = argumentCaptor<PushNotificationPayload>()
        verify(webPushService).sendToMember(eq(member.id!!), payloadCaptor.capture())
        assertThat(payloadCaptor.firstValue.type).isEqualTo(NotificationType.INQUIRY_ANSWERED)
        assertThat(payloadCaptor.firstValue.url).isEqualTo("/support?tab=history")
        assertThat(payloadCaptor.firstValue.notification).isEqualTo(NotificationDto.of(notification, payload))
        assertThat(payloadCaptor.firstValue.notification?.actorId).isNull()
    }

    @Test
    fun `handleReportReviewed notifies the reporter and links to the support reports tab`() {
        val member = memberWithId(1L, "reporter")
        val reportId = UUID.randomUUID()
        val payload = ReportReviewedPayload(outcome = "RESOLVED")
        val notification = notificationWith(
            member = member,
            type = NotificationType.REPORT_REVIEWED,
            referenceType = NotificationReferenceType.REPORT,
            referenceId = reportId.toString(),
            actorId = null,
            payload = payload,
        )
        whenever(
            notificationService.createNotification(
                member.id!!,
                NotificationType.REPORT_REVIEWED,
                null,
                NotificationReferenceType.REPORT,
                reportId.toString(),
                payload,
            )
        ).thenReturn(notification)
        whenever(notificationRepository.countByMemberIdAndIsReadFalse(member.id!!)).thenReturn(1)

        listener.handleReportReviewed(ReportReviewedEvent(reportId, member.id!!, "RESOLVED"))

        val payloadCaptor = argumentCaptor<PushNotificationPayload>()
        verify(webPushService).sendToMember(eq(member.id!!), payloadCaptor.capture())
        verify(apnsPushService).sendToMember(eq(member.id!!), any())
        assertThat(payloadCaptor.firstValue.type).isEqualTo(NotificationType.REPORT_REVIEWED)
        assertThat(payloadCaptor.firstValue.url).isEqualTo("/support?tab=reports")
        assertThat(payloadCaptor.firstValue.notification?.actorId).isNull()
        verifyNoInteractions(blockService)
    }

    @Test
    fun `handleProfileNameReset notifies the member and links to the profile page`() {
        val member = memberWithId(1L, "회원1")
        val payload = ProfileNameResetPayload()
        val notification = notificationWith(
            member = member,
            type = NotificationType.PROFILE_NAME_RESET,
            referenceType = NotificationReferenceType.PROFILE,
            referenceId = member.id.toString(),
            actorId = null,
            payload = payload,
        )
        whenever(
            notificationService.createNotification(
                member.id!!,
                NotificationType.PROFILE_NAME_RESET,
                null,
                NotificationReferenceType.PROFILE,
                member.id.toString(),
                payload,
            )
        ).thenReturn(notification)
        whenever(notificationRepository.countByMemberIdAndIsReadFalse(member.id!!)).thenReturn(1)

        listener.handleProfileNameReset(ProfileNameResetEvent(member.id!!))

        val payloadCaptor = argumentCaptor<PushNotificationPayload>()
        verify(webPushService).sendToMember(eq(member.id!!), payloadCaptor.capture())
        assertThat(payloadCaptor.firstValue.type).isEqualTo(NotificationType.PROFILE_NAME_RESET)
        assertThat(payloadCaptor.firstValue.url).isEqualTo("/member")
    }

    @Test
    fun `handleTeamInviteNotificationPersisted pushes the stored invite and links to notifications`() {
        val member = memberWithId(1L, "invitee")
        val payload = TeamInviteReceivedPayload(
            actor = NotificationActorSnapshot("leader", false, 0),
            teamName = "Night Shift",
        )
        val notification = notificationWith(
            member = member,
            type = NotificationType.TEAM_INVITE_RECEIVED,
            referenceType = NotificationReferenceType.TEAM,
            referenceId = "7",
            actorId = 2L,
            payload = payload,
        )
        whenever(notificationRepository.findById(notification.id)).thenReturn(Optional.of(notification))
        whenever(notificationRepository.countByMemberIdAndIsReadFalse(member.id!!)).thenReturn(4)

        listener.handleTeamInviteNotificationPersisted(TeamInviteNotificationPersistedEvent(notification.id, payload))

        val payloadCaptor = argumentCaptor<PushNotificationPayload>()
        val apnsPayloadCaptor = argumentCaptor<PushNotificationPayload>()
        verify(webPushService).sendToMember(eq(member.id!!), payloadCaptor.capture())
        verify(apnsPushService).sendToMember(eq(member.id!!), apnsPayloadCaptor.capture())
        assertThat(apnsPayloadCaptor.firstValue).isSameAs(payloadCaptor.firstValue)
        with(payloadCaptor.firstValue) {
            assertThat(type).isEqualTo(NotificationType.TEAM_INVITE_RECEIVED)
            assertThat(url).isEqualTo("/notifications")
            assertThat(notificationId).isEqualTo(notification.id.toString())
            assertThat(unreadCount).isEqualTo(4)
            assertThat(this.notification?.payload).isEqualTo(payload)
            assertThat(this.notification?.referenceId).isEqualTo("7")
        }
        verifyNoInteractions(notificationService)
    }

    @Test
    fun `handleTeamInviteNotificationPersisted skips push when the invite is gone or members are blocked`() {
        val member = memberWithId(1L, "invitee")
        val payload = TeamInviteReceivedPayload(
            actor = NotificationActorSnapshot("leader", false, 0),
            teamName = "Night Shift",
        )
        val notification = notificationWith(
            member = member,
            type = NotificationType.TEAM_INVITE_RECEIVED,
            referenceType = NotificationReferenceType.TEAM,
            referenceId = "7",
            actorId = 2L,
            payload = payload,
        )
        val missingId = UUID.randomUUID()
        whenever(notificationRepository.findById(missingId)).thenReturn(Optional.empty())
        whenever(notificationRepository.findById(notification.id)).thenReturn(Optional.of(notification))
        whenever(blockService.isBlockedEitherWay(2L, member.id!!)).thenReturn(true)

        listener.handleTeamInviteNotificationPersisted(TeamInviteNotificationPersistedEvent(missingId, payload))
        listener.handleTeamInviteNotificationPersisted(TeamInviteNotificationPersistedEvent(notification.id, payload))

        verifyNoInteractions(webPushService, apnsPushService)
    }

    private fun notificationWith(
        member: Member,
        type: NotificationType,
        referenceType: NotificationReferenceType?,
        referenceId: String?,
        actorId: Long?,
        payload: NotificationPayload,
    ): Notification {
        return Notification(
            member = member,
            type = type,
            referenceType = referenceType,
            referenceId = referenceId,
            actorId = actorId,
            payloadJson = """{"version":${payload.version}}""",
            payloadVersion = payload.version,
        ).also {
            ReflectionTestUtils.setField(it, "id", UUID.randomUUID())
        }
    }

    private fun actorSnapshot(actor: Member): NotificationActorSnapshot {
        return NotificationActorSnapshot(
            name = actor.name,
            hasProfilePhoto = actor.hasProfilePhoto(),
            profilePhotoVersion = actor.profilePhotoVersion,
        )
    }

    private fun memberWithId(id: Long, name: String): Member {
        val member = Member(name = name, email = "$name@duty.park", password = "password")
        ReflectionTestUtils.setField(member, "id", id)
        return member
    }
}
