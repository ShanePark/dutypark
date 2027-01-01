package com.tistory.shanepark.dutypark.notification.service

import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.common.time.AdjustableTestClock
import com.tistory.shanepark.dutypark.notification.domain.entity.Notification
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationReferenceType
import com.tistory.shanepark.dutypark.notification.domain.enums.NotificationType
import com.tistory.shanepark.dutypark.notification.domain.payload.NotificationActorSnapshot
import com.tistory.shanepark.dutypark.notification.domain.payload.TodoAssignedPayload
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.context.annotation.Import
import org.springframework.data.domain.PageRequest
import org.springframework.jdbc.core.JdbcTemplate
import java.time.Duration
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import java.util.TimeZone
import java.util.UUID

/**
 * created_date holds Seoul wall time without an offset. These tests switch the JVM default zone to
 * simulate a server restarted in another zone; stored values must keep their meaning.
 */
@Import(NotificationRepeatSuppressionIntegrationTest.TestClockConfig::class)
class NotificationTimestampIntegrationTest : DutyparkIntegrationTest() {

    @Autowired
    lateinit var notificationService: NotificationService

    @Autowired
    lateinit var cleanupScheduler: NotificationCleanupScheduler

    @Autowired
    lateinit var jdbcTemplate: JdbcTemplate

    @Autowired
    lateinit var clock: AdjustableTestClock

    private val seoul = ZoneId.of("Asia/Seoul")
    private val utc = ZoneId.of("UTC")

    @BeforeEach
    fun syncClockWithSystemTime() {
        clock.advance(Duration.between(clock.instant(), Instant.now()))
    }

    @Test
    fun `created date is stored as Seoul wall time on a UTC JVM and exposed unchanged`() {
        withDefaultZone(utc) {
            val before = LocalDateTime.now(seoul)
            val notification = assign(UUID.randomUUID())!!
            em.flush()
            val after = LocalDateTime.now(seoul)

            val stored = storedCreatedDate(notification.id)
            assertThat(stored).isBetween(before, after)

            em.clear()
            val dto = notificationService.getNotifications(TestData.member2.id!!, PageRequest.of(0, 50))
                .content.single { it.id == notification.id }
            assertThat(dto.createdAt).isEqualTo(stored)
        }
    }

    @Test
    fun `a row stored on a Seoul JVM keeps its wall time when read on a UTC JVM`() {
        val notification = withDefaultZone(seoul) { assign(UUID.randomUUID())!!.also { em.flush() } }
        val stored = storedCreatedDate(notification.id)
        em.clear()

        withDefaultZone(utc) {
            val dto = notificationService.getNotifications(TestData.member2.id!!, PageRequest.of(0, 50))
                .content.single { it.id == notification.id }
            assertThat(dto.createdAt).isEqualTo(stored)
        }
    }

    @Test
    fun `a repeat cooldown started on a Seoul JVM ends after ten minutes on a UTC JVM`() {
        val todoId = UUID.randomUUID()
        withDefaultZone(seoul) { assign(todoId) }

        withDefaultZone(utc) {
            clock.advance(Duration.ofMinutes(9))
            assertThat(assign(todoId)).isNull()

            clock.advance(Duration.ofMinutes(2))
            assertThat(assign(todoId)).isNotNull()
        }
    }

    @Test
    fun `cleanup removes rows older than thirty days in Seoul wall time`() {
        val expired = assign(UUID.randomUUID())!!
        val retained = assign(UUID.randomUUID())!!
        em.flush()
        val seoulNow = LocalDateTime.now(clock.withZone(seoul))
        setStoredCreatedDate(expired.id, seoulNow.minusDays(30).minusHours(1))
        setStoredCreatedDate(retained.id, seoulNow.minusDays(30).plusHours(1))
        em.clear()

        withDefaultZone(utc) { cleanupScheduler.cleanupOldNotifications() }

        assertThat(exists(expired.id)).isFalse()
        assertThat(exists(retained.id)).isTrue()
    }

    private fun assign(todoId: UUID): Notification? = notificationService.createNotification(
        TestData.member2.id!!,
        NotificationType.TODO_ASSIGNED,
        TestData.member.id,
        NotificationReferenceType.TODO,
        todoId.toString(),
        TodoAssignedPayload(actor = NotificationActorSnapshot(TestData.member.name, false, 0), todoTitle = "Report"),
    )

    private fun storedCreatedDate(id: UUID): LocalDateTime = jdbcTemplate.queryForObject(
        "select created_date from notifications where id = ?", LocalDateTime::class.java, id.toString(),
    )!!

    private fun setStoredCreatedDate(id: UUID, createdDate: LocalDateTime) {
        jdbcTemplate.update("update notifications set created_date = ? where id = ?", createdDate, id.toString())
    }

    private fun exists(id: UUID): Boolean = jdbcTemplate.queryForObject(
        "select count(*) from notifications where id = ?", Int::class.java, id.toString(),
    ) == 1

    /**
     * Simulates a server restarted in [zone]: the JDBC connection of a restarted server takes the new zone
     * too, but this test's pooled H2 connection fixed its zone when it opened. Without aligning it, Hibernate
     * and H2 convert Timestamps with different zones, which cannot happen in a real restart.
     */
    private fun <T> withDefaultZone(zone: ZoneId, block: () -> T): T {
        val original = TimeZone.getDefault().toZoneId()
        setServerZone(zone)
        try {
            return block()
        } finally {
            setServerZone(original)
        }
    }

    private fun setServerZone(zone: ZoneId) {
        em.flush()
        TimeZone.setDefault(TimeZone.getTimeZone(zone))
        jdbcTemplate.execute("SET TIME ZONE '${zone.id}'")
    }
}
