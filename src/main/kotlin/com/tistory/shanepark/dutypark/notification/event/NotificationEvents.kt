package com.tistory.shanepark.dutypark.notification.event

import com.tistory.shanepark.dutypark.notification.domain.payload.ScheduleUpdatedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TeamInviteReceivedPayload
import com.tistory.shanepark.dutypark.todo.domain.entity.TodoStatus
import java.util.*

data class FriendRequestSentEvent(
    val requestId: Long,
    val fromMemberId: Long,
    val toMemberId: Long
)

data class FriendRequestAcceptedEvent(
    val fromMemberId: Long,
    val toMemberId: Long
)

data class FamilyRequestSentEvent(
    val requestId: Long,
    val fromMemberId: Long,
    val toMemberId: Long
)

data class FamilyRequestAcceptedEvent(
    val fromMemberId: Long,
    val toMemberId: Long
)

data class ScheduleTaggedEvent(
    val scheduleId: UUID,
    val ownerId: Long,
    val taggedMemberId: Long,
    val scheduleTitle: String,
    val actorId: Long = ownerId,
)

data class ScheduleUpdateNotificationPersistedEvent(
    val notificationId: UUID,
    val payload: ScheduleUpdatedPayload,
)

/**
 * 팀 초대 알림은 팀 서비스가 직접 저장한다. 저장한 트랜잭션에서 이 이벤트를 발행하면 커밋 후 푸시가 전송된다.
 */
data class TeamInviteNotificationPersistedEvent(
    val notificationId: UUID,
    val payload: TeamInviteReceivedPayload,
)

data class TodoTaggedEvent(
    val todoId: UUID,
    val ownerId: Long,
    val taggedMemberId: Long,
    val todoTitle: String
)

data class TodoAssignedEvent(
    val todoId: UUID,
    val actorId: Long,
    val assignedMemberId: Long,
    val todoTitle: String
)

data class TodoStatusChangedEvent(
    val todoId: UUID,
    val actorId: Long,
    val recipientMemberId: Long,
    val todoTitle: String,
    val newStatus: TodoStatus
)

data class InquiryAnsweredEvent(
    val inquiryId: UUID,
    val memberId: Long,
    val subject: String?
)

data class ReportReviewedEvent(
    val reportId: UUID,
    val reporterId: Long,
    val outcome: String,
)

data class ProfileNameResetEvent(
    val memberId: Long,
)
