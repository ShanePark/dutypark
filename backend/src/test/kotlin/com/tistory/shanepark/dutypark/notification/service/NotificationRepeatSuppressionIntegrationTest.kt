package com.tistory.shanepark.dutypark.notification.service

import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.common.time.AdjustableTestClock
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationReferenceType
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationType
import com.tistory.shanepark.dutypark.notification.domain.payload.FamilyRequestReceivedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.FriendRequestReceivedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.NotificationActorSnapshot
import com.tistory.shanepark.dutypark.notification.domain.payload.NotificationPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.ScheduleTaggedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoAssignedPayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoStatusDonePayload
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoTaggedPayload
import com.tistory.shanepark.dutypark.notification.domain.repository.NotificationRepository
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.TestConfiguration
import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Import
import org.springframework.context.annotation.Primary
import java.time.Duration
import java.time.Instant
import java.util.UUID

@Import(NotificationRepeatSuppressionIntegrationTest.TestClockConfig::class)
class NotificationRepeatSuppressionIntegrationTest : DutyparkIntegrationTest() {

    @Autowired
    lateinit var notificationService: NotificationService

    @Autowired
    lateinit var notificationRepository: NotificationRepository

    @Autowired
    lateinit var clock: AdjustableTestClock

    @BeforeEach
    fun syncClockWithCreatedDates() {
        // created_date is stamped from the system clock, so the test clock starts there.
        clock.advance(Duration.between(clock.instant(), Instant.now()))
    }

    @Test
    fun `assign, unassign and assign again within the window creates one notification`() {
        val todoId = UUID.randomUUID()

        assigned(to = TestData.member2, by = TestData.member, todoId = todoId)
        clock.advance(Duration.ofMinutes(9))
        assigned(to = TestData.member2, by = TestData.member, todoId = todoId)

        assertThat(countFor(TestData.member2)).isEqualTo(1)
    }

    @Test
    fun `assigning again after the window creates a second notification`() {
        val todoId = UUID.randomUUID()

        assigned(to = TestData.member2, by = TestData.member, todoId = todoId)
        clock.advance(Duration.ofMinutes(11))
        assigned(to = TestData.member2, by = TestData.member, todoId = todoId)

        assertThat(countFor(TestData.member2)).isEqualTo(2)
    }

    @Test
    fun `a different actor, member or todo is not suppressed`() {
        val todoId = UUID.randomUUID()

        assigned(to = TestData.member2, by = TestData.member, todoId = todoId)
        assigned(to = TestData.member2, by = TestData.admin, todoId = todoId)
        assigned(to = TestData.admin, by = TestData.member, todoId = todoId)
        assigned(to = TestData.member2, by = TestData.member, todoId = UUID.randomUUID())

        assertThat(countFor(TestData.member2)).isEqualTo(3)
        assertThat(countFor(TestData.admin)).isEqualTo(1)
    }

    @Test
    fun `a type outside the cooldown list is not suppressed`() {
        val todoId = UUID.randomUUID()
        val payload = TodoStatusDonePayload(actor = actor(TestData.member), todoTitle = "Report")

        repeat(2) {
            create(TestData.member2, NotificationType.TODO_STATUS_DONE, TestData.member,
                NotificationReferenceType.TODO, todoId.toString(), payload)
        }

        assertThat(countFor(TestData.member2)).isEqualTo(2)
    }

    @Test
    fun `retagging the same schedule within the window creates one notification`() {
        val scheduleId = UUID.randomUUID().toString()
        val payload = ScheduleTaggedPayload(actor = actor(TestData.member), scheduleTitle = "Meeting")

        repeat(2) {
            create(TestData.member2, NotificationType.SCHEDULE_TAGGED, TestData.member,
                NotificationReferenceType.SCHEDULE, scheduleId, payload)
        }

        assertThat(countFor(TestData.member2)).isEqualTo(1)
    }

    @Test
    fun `retagging the same todo within the window creates one notification`() {
        val todoId = UUID.randomUUID().toString()
        val payload = TodoTaggedPayload(actor = actor(TestData.member), todoTitle = "Report")

        repeat(2) {
            create(TestData.member2, NotificationType.TODO_TAGGED, TestData.member,
                NotificationReferenceType.TODO, todoId, payload)
        }

        assertThat(countFor(TestData.member2)).isEqualTo(1)
    }

    @Test
    fun `resending a friend request within the window creates one notification despite a new request id`() {
        val payload = FriendRequestReceivedPayload(actor = actor(TestData.member))

        create(TestData.member2, NotificationType.FRIEND_REQUEST_RECEIVED, TestData.member,
            NotificationReferenceType.FRIEND_REQUEST, "101", payload)
        create(TestData.member2, NotificationType.FRIEND_REQUEST_RECEIVED, TestData.member,
            NotificationReferenceType.FRIEND_REQUEST, "102", payload)

        assertThat(countFor(TestData.member2)).isEqualTo(1)
    }

    @Test
    fun `resending a family request within the window creates one notification despite a new request id`() {
        val payload = FamilyRequestReceivedPayload(actor = actor(TestData.member))

        create(TestData.member2, NotificationType.FAMILY_REQUEST_RECEIVED, TestData.member,
            NotificationReferenceType.FRIEND_REQUEST, "201", payload)
        create(TestData.member2, NotificationType.FAMILY_REQUEST_RECEIVED, TestData.member,
            NotificationReferenceType.FRIEND_REQUEST, "202", payload)

        assertThat(countFor(TestData.member2)).isEqualTo(1)
    }

    private fun assigned(to: Member, by: Member, todoId: UUID) {
        create(to, NotificationType.TODO_ASSIGNED, by, NotificationReferenceType.TODO, todoId.toString(),
            TodoAssignedPayload(actor = actor(by), todoTitle = "Report"))
    }

    private fun create(
        member: Member,
        type: NotificationType,
        actor: Member,
        referenceType: NotificationReferenceType,
        referenceId: String,
        payload: NotificationPayload,
    ) {
        notificationService.createNotification(member.id!!, type, actor.id, referenceType, referenceId, payload)
    }

    private fun countFor(member: Member): Long = notificationRepository.countByMemberId(member.id!!)

    private fun actor(member: Member) = NotificationActorSnapshot(member.name, false, 0)

    @TestConfiguration
    class TestClockConfig {
        @Bean
        @Primary
        fun adjustableTestClock(): AdjustableTestClock = AdjustableTestClock()
    }
}
