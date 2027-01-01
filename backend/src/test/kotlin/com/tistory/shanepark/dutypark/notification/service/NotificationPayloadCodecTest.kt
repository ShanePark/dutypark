package com.tistory.shanepark.dutypark.notification.service

import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationType
import com.tistory.shanepark.dutypark.notification.domain.payload.FriendRequestReceivedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.InquiryAnsweredPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.NotificationActorSnapshot
import com.tistory.shanepark.dutypark.notification.domain.payload.ProfileNameResetPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.ReportReviewedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.ScheduleTaggedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TeamInviteReceivedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoAssignedPayload
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import tools.jackson.module.kotlin.jacksonMapperBuilder

class NotificationPayloadCodecTest {
    private val codec = NotificationPayloadCodec(jacksonMapperBuilder().build())

    @Test
    fun `decodes schedule update summary without exposing old or new content`() {
        val type = NotificationType.entries.singleOrNull { it.name == "SCHEDULE_UPDATED" }
        assertThat(type).describedAs("schedule update notification type").isNotNull()
        val json = """{"version":1,"actor":{"name":"Editor","hasProfilePhoto":false,"profilePhotoVersion":0},"scheduleVersion":3,"changedFields":["TITLE","TIME"]}"""

        val decoded = codec.safeDeserialize(type!!, 1, json)

        assertThat(decoded).isInstanceOf(NotificationPayloadDecodeResult.Success::class.java)
        val roundTrip = codec.serialize((decoded as NotificationPayloadDecodeResult.Success).payload)
        assertThat(roundTrip).contains("\"scheduleVersion\":3", "\"TITLE\"", "\"TIME\"")
        assertThat(roundTrip).doesNotContain("scheduleTitle", "before", "after", "description")
    }

    @Test
    fun `round-trips friend request payload`() {
        val payload = FriendRequestReceivedPayload(
            actor = NotificationActorSnapshot(
                name = "Shane",
                hasProfilePhoto = true,
                profilePhotoVersion = 3,
            ),
        )

        val json = codec.serialize(payload)
        val decoded = codec.safeDeserialize(NotificationType.FRIEND_REQUEST_RECEIVED, payload.version, json)

        assertThat(decoded).isEqualTo(NotificationPayloadDecodeResult.Success(payload))
    }

    @Test
    fun `round-trips schedule tagged payload`() {
        val payload = ScheduleTaggedPayload(
            actor = NotificationActorSnapshot(
                name = "Shane",
                hasProfilePhoto = true,
                profilePhotoVersion = 3,
            ),
            scheduleTitle = "팀 회의",
        )

        val json = codec.serialize(payload)
        val decoded = codec.safeDeserialize(NotificationType.SCHEDULE_TAGGED, payload.version, json)

        assertThat(decoded).isEqualTo(NotificationPayloadDecodeResult.Success(payload))
    }

    @Test
    fun `round-trips todo assigned payload`() {
        val payload = TodoAssignedPayload(
            actor = NotificationActorSnapshot(
                name = "Shane",
                hasProfilePhoto = true,
                profilePhotoVersion = 3,
            ),
            todoTitle = "보고서 정리",
        )

        val json = codec.serialize(payload)
        val decoded = codec.safeDeserialize(NotificationType.TODO_ASSIGNED, payload.version, json)

        assertThat(decoded).isEqualTo(NotificationPayloadDecodeResult.Success(payload))
    }

    @Test
    fun `round-trips inquiry answered payload with and without subject`() {
        val withSubject = InquiryAnsweredPayload(subject = "일정이 보이지 않습니다")
        val withoutSubject = InquiryAnsweredPayload(subject = null)

        assertThat(
            codec.safeDeserialize(
                NotificationType.INQUIRY_ANSWERED,
                withSubject.version,
                codec.serialize(withSubject),
            )
        ).isEqualTo(NotificationPayloadDecodeResult.Success(withSubject))
        assertThat(
            codec.safeDeserialize(
                NotificationType.INQUIRY_ANSWERED,
                withoutSubject.version,
                codec.serialize(withoutSubject),
            )
        ).isEqualTo(NotificationPayloadDecodeResult.Success(withoutSubject))
    }

    @Test
    fun `safeDeserialize returns missing result for blank payload json`() {
        val decoded = codec.safeDeserialize(NotificationType.TODO_TAGGED, null, null)

        assertThat(decoded).isEqualTo(
            NotificationPayloadDecodeResult.Missing("Notification payload JSON is blank")
        )
    }

    @Test
    fun `deserializes json column value when payload is wrapped as a quoted json string`() {
        val payload = FriendRequestReceivedPayload(
            actor = NotificationActorSnapshot(
                name = "Shane",
                hasProfilePhoto = false,
                profilePhotoVersion = 0,
            ),
        )
        val wrappedJson = jacksonMapperBuilder().build().writeValueAsString(codec.serialize(payload))

        val decoded = codec.safeDeserialize(NotificationType.FRIEND_REQUEST_RECEIVED, payload.version, wrappedJson)

        assertThat(decoded).isEqualTo(NotificationPayloadDecodeResult.Success(payload))
    }

    @Test
    fun `falls back to version one when payload version column is null`() {
        val payloadJson = """
            {
              "actor": {
                "name": "Shane",
                "hasProfilePhoto": true,
                "profilePhotoVersion": 3
              }
            }
        """.trimIndent()

        val decoded = codec.safeDeserialize(NotificationType.FRIEND_REQUEST_RECEIVED, null, payloadJson)

        assertThat(decoded).isEqualTo(
            NotificationPayloadDecodeResult.Success(
                FriendRequestReceivedPayload(
                    actor = NotificationActorSnapshot(
                        name = "Shane",
                        hasProfilePhoto = true,
                        profilePhotoVersion = 3,
                    ),
                ),
            )
        )
    }

    @Test
    fun `reads version from payload json when version column is missing`() {
        val payloadJson = """
            {
              "version": 1,
              "actor": {
                "name": "Shane",
                "hasProfilePhoto": false,
                "profilePhotoVersion": 0
              },
              "scheduleTitle": "팀 회의"
            }
        """.trimIndent()

        val decoded = codec.safeDeserialize(NotificationType.SCHEDULE_TAGGED, null, payloadJson)

        assertThat(decoded).isEqualTo(
            NotificationPayloadDecodeResult.Success(
                ScheduleTaggedPayload(
                    actor = NotificationActorSnapshot(
                        name = "Shane",
                        hasProfilePhoto = false,
                        profilePhotoVersion = 0,
                    ),
                    scheduleTitle = "팀 회의",
                ),
            )
        )
    }

    @Test
    fun `safeDeserialize returns invalid result for unsupported payload version`() {
        val payloadJson = """
            {
              "version": 2,
              "actor": {
                "name": "Shane",
                "hasProfilePhoto": false,
                "profilePhotoVersion": 0
              }
            }
        """.trimIndent()

        val decoded = codec.safeDeserialize(NotificationType.FRIEND_REQUEST_RECEIVED, 2, payloadJson)

        assertThat(decoded).isEqualTo(
            NotificationPayloadDecodeResult.Invalid(
                "Unsupported notification payload version 2 for FRIEND_REQUEST_RECEIVED"
            )
        )
    }

    @Test
    fun `ensureCompatible throws for mismatched payload type`() {
        val payload = ScheduleTaggedPayload(
            actor = NotificationActorSnapshot(
                name = "Shane",
                hasProfilePhoto = false,
                profilePhotoVersion = 0,
            ),
            scheduleTitle = "팀 회의",
        )

        org.junit.jupiter.api.assertThrows<IllegalArgumentException> {
            codec.ensureCompatible(NotificationType.FRIEND_REQUEST_RECEIVED, payload)
        }
    }

    @Test
    fun `round-trips report reviewed and profile name reset payloads`() {
        val reviewed = ReportReviewedPayload(outcome = "DISMISSED")
        val reset = ProfileNameResetPayload()

        assertThat(codec.safeDeserialize(NotificationType.REPORT_REVIEWED, reviewed.version, codec.serialize(reviewed)))
            .isEqualTo(NotificationPayloadDecodeResult.Success(reviewed))
        assertThat(codec.safeDeserialize(NotificationType.PROFILE_NAME_RESET, reset.version, codec.serialize(reset)))
            .isEqualTo(NotificationPayloadDecodeResult.Success(reset))
        assertThat(codec.serialize(reviewed)).doesNotContain("memo", "reason", "action")
    }

    @Test
    fun `decodes team invite payload v1 and rejects mismatched payloads`() {
        val json = """{"version":1,"actor":{"name":"Leader","hasProfilePhoto":true,"profilePhotoVersion":2},"teamName":"Night Shift"}"""
        val expected = TeamInviteReceivedPayload(
            actor = NotificationActorSnapshot(name = "Leader", hasProfilePhoto = true, profilePhotoVersion = 2),
            teamName = "Night Shift",
        )

        assertThat(codec.safeDeserialize(NotificationType.TEAM_INVITE_RECEIVED, 1, json))
            .isEqualTo(NotificationPayloadDecodeResult.Success(expected))
        assertThat(codec.safeDeserialize(NotificationType.TEAM_INVITE_RECEIVED, 1, codec.serialize(expected)))
            .isEqualTo(NotificationPayloadDecodeResult.Success(expected))
        codec.ensureCompatible(NotificationType.TEAM_INVITE_RECEIVED, expected)
        org.junit.jupiter.api.assertThrows<IllegalArgumentException> {
            codec.ensureCompatible(NotificationType.TEAM_INVITE_RECEIVED, FriendRequestReceivedPayload(actor = expected.actor))
        }
    }
}
