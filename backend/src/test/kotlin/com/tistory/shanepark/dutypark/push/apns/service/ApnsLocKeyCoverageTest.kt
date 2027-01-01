package com.tistory.shanepark.dutypark.push.apns.service

import com.tistory.shanepark.dutypark.TestUtils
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
import com.tistory.shanepark.dutypark.notification.domain.payload.ScheduleUpdatedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TeamInviteReceivedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoAssignedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoStatusDonePayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoStatusInProgressPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoStatusTodoPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoTaggedPayload
import com.tistory.shanepark.dutypark.notification.dto.NotificationDto
import com.tistory.shanepark.dutypark.push.dto.PushNotificationPayload
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.mockito.kotlin.mock
import java.nio.file.Files
import java.nio.file.Path
import java.time.LocalDateTime
import java.util.UUID

/**
 * iOS renders an APNs alert from its `loc-key` in the app's Localizable catalog. A key missing there
 * shows up raw on the lock screen, so every key the push service can send must be defined.
 */
class ApnsLocKeyCoverageTest {

    private val objectMapper = TestUtils.jsr310JsonMapper()
    private val service = ApnsPushService(mock(), objectMapper, "", "", "")

    @Test
    fun `every APNs loc-key is defined in the iOS Localizable catalog`() {
        val catalogKeys = objectMapper.readTree(Files.readString(LOCALIZABLE_CATALOG))
            .get("strings").propertyNames().toSet()

        val locKeys = NotificationType.entries.flatMap { type ->
            (payloadVariants(type) + null).map { locKey(type, it) }
        }.toSet()

        assertThat(locKeys).contains(
            "notifications.items.scheduleUpdatedFallback",
            "notifications.items.scheduleUpdatedTitleDescriptionTime",
            "notifications.items.reportReviewedFallback",
        )
        assertThat(catalogKeys).containsAll(locKeys)
    }

    private fun locKey(type: NotificationType, payload: NotificationPayload?): String {
        val notification = payload?.let {
            NotificationDto(
                id = UUID.randomUUID(), type = type, referenceType = null, referenceId = null, actorId = null,
                payload = it, isRead = false, createdAt = LocalDateTime.now(),
            )
        }
        val built = service.buildPayload(PushNotificationPayload(type = type, notification = notification))
        @Suppress("UNCHECKED_CAST")
        val alert = (built["aps"] as Map<String, Any>)["alert"] as Map<String, Any>
        return alert["loc-key"] as String
    }

    /** Exhaustive over [NotificationType], so a new type fails to compile until it is covered here. */
    private fun payloadVariants(type: NotificationType): List<NotificationPayload> = when (type) {
        NotificationType.FRIEND_REQUEST_RECEIVED -> actors.map { FriendRequestReceivedPayload(actor = it) }
        NotificationType.FRIEND_REQUEST_ACCEPTED -> actors.map { FriendRequestAcceptedPayload(actor = it) }
        NotificationType.FAMILY_REQUEST_RECEIVED -> actors.map { FamilyRequestReceivedPayload(actor = it) }
        NotificationType.FAMILY_REQUEST_ACCEPTED -> actors.map { FamilyRequestAcceptedPayload(actor = it) }
        NotificationType.SCHEDULE_TAGGED -> actors.map { ScheduleTaggedPayload(actor = it, scheduleTitle = "T") }
        NotificationType.SCHEDULE_UPDATED -> actors.flatMap { actor ->
            changedFieldSubsets().map { fields ->
                ScheduleUpdatedPayload(actor = actor, scheduleVersion = 1, changedFields = fields)
            }
        }
        NotificationType.TODO_TAGGED -> actors.map { TodoTaggedPayload(actor = it, todoTitle = "T") }
        NotificationType.TODO_ASSIGNED -> actors.map { TodoAssignedPayload(actor = it, todoTitle = "T") }
        NotificationType.TODO_STATUS_TODO -> actors.map { TodoStatusTodoPayload(actor = it, todoTitle = "T") }
        NotificationType.TODO_STATUS_IN_PROGRESS ->
            actors.map { TodoStatusInProgressPayload(actor = it, todoTitle = "T") }
        NotificationType.TODO_STATUS_DONE -> actors.map { TodoStatusDonePayload(actor = it, todoTitle = "T") }
        NotificationType.INQUIRY_ANSWERED -> listOf("Subject", " ", null).map { InquiryAnsweredPayload(subject = it) }
        NotificationType.REPORT_REVIEWED ->
            listOf("RESOLVED", "DISMISSED", "UNKNOWN", null).map { ReportReviewedPayload(outcome = it) }
        NotificationType.PROFILE_NAME_RESET -> listOf(ProfileNameResetPayload())
        NotificationType.TEAM_INVITE_RECEIVED -> actors.map { TeamInviteReceivedPayload(actor = it, teamName = "T") }
    }

    private val actors = listOf(
        NotificationActorSnapshot("Actor", false, 0),
        NotificationActorSnapshot(" ", false, 0),
        NotificationActorSnapshot(null, false, 0),
    )

    private fun changedFieldSubsets(): List<List<String>> {
        val fields = listOf("TITLE", "DESCRIPTION", "TIME")
        return (0 until (1 shl fields.size)).map { mask -> fields.filterIndexed { i, _ -> mask and (1 shl i) != 0 } }
    }

    companion object {
        private val LOCALIZABLE_CATALOG: Path = Path.of("../ios/Dutypark/Resources/Localizable.xcstrings")
    }
}
