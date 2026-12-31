package com.tistory.shanepark.dutypark.notification.domain.payload

sealed interface NotificationPayload {
    val version: Int
}

data class UnknownNotificationPayload(
    override val version: Int = 0,
) : NotificationPayload

sealed interface ActorNotificationPayload : NotificationPayload {
    val actor: NotificationActorSnapshot
}

data class NotificationActorSnapshot(
    val name: String?,
    val hasProfilePhoto: Boolean,
    val profilePhotoVersion: Long,
)

data class FriendRequestReceivedPayload(
    override val version: Int = 1,
    override val actor: NotificationActorSnapshot,
) : ActorNotificationPayload

data class FriendRequestAcceptedPayload(
    override val version: Int = 1,
    override val actor: NotificationActorSnapshot,
) : ActorNotificationPayload

data class FamilyRequestReceivedPayload(
    override val version: Int = 1,
    override val actor: NotificationActorSnapshot,
) : ActorNotificationPayload

data class FamilyRequestAcceptedPayload(
    override val version: Int = 1,
    override val actor: NotificationActorSnapshot,
) : ActorNotificationPayload

data class ScheduleTaggedPayload(
    override val version: Int = 1,
    override val actor: NotificationActorSnapshot,
    val scheduleTitle: String,
) : ActorNotificationPayload

data class ScheduleUpdatedPayload(
    override val version: Int = 1,
    override val actor: NotificationActorSnapshot,
    val scheduleVersion: Long,
    val changedFields: List<String>,
) : ActorNotificationPayload

data class TodoTaggedPayload(
    override val version: Int = 1,
    override val actor: NotificationActorSnapshot,
    val todoTitle: String,
) : ActorNotificationPayload

data class TodoAssignedPayload(
    override val version: Int = 1,
    override val actor: NotificationActorSnapshot,
    val todoTitle: String,
) : ActorNotificationPayload

data class TodoStatusTodoPayload(
    override val version: Int = 1,
    override val actor: NotificationActorSnapshot,
    val todoTitle: String,
) : ActorNotificationPayload

data class TodoStatusInProgressPayload(
    override val version: Int = 1,
    override val actor: NotificationActorSnapshot,
    val todoTitle: String,
) : ActorNotificationPayload

data class TodoStatusDonePayload(
    override val version: Int = 1,
    override val actor: NotificationActorSnapshot,
    val todoTitle: String,
) : ActorNotificationPayload

/**
 * 문의 답변 알림은 관리자 신원을 노출하지 않으므로 actor 를 담지 않는다.
 */
data class InquiryAnsweredPayload(
    override val version: Int = 1,
    val subject: String?,
) : NotificationPayload

/**
 * 신고 처리 결과 알림. 관리자 신원과 구체적인 조치는 신고자에게 알리지 않는다.
 * [outcome] 은 RESOLVED 또는 DISMISSED 다.
 */
data class ReportReviewedPayload(
    override val version: Int = 1,
    val outcome: String?,
) : NotificationPayload

/** 운영 조치로 이름이 초기화됐음을 본인에게 알린다. */
data class ProfileNameResetPayload(
    override val version: Int = 1,
) : NotificationPayload

/** 팀 초대. 알림 id 자체가 초대 토큰이며, 수락/거절하면 알림이 삭제된다. */
data class TeamInviteReceivedPayload(
    override val version: Int = 1,
    override val actor: NotificationActorSnapshot,
    val teamName: String,
) : ActorNotificationPayload
