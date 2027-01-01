package com.tistory.shanepark.dutypark.admin.service

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.springframework.jdbc.core.JdbcTemplate
import org.springframework.jdbc.datasource.DriverManagerDataSource
import java.sql.Timestamp
import java.time.LocalDateTime
import java.util.UUID

class SignupTrackingBoundaryTest {

    private val installedOn = LocalDateTime.of(2025, 3, 1, 12, 0, 0)
    private val backfilled = installedOn.minusSeconds(30)

    @Test
    fun `detects the most common created date written just before the backfill migration`() {
        val jdbc = database(withHistory = true)
        insertMembers(jdbc, backfilled, 3)
        insertMembers(jdbc, installedOn.minusMinutes(5), 1)
        insertMembers(jdbc, installedOn.plusDays(3), 4)

        val boundary = SignupTrackingBoundary(jdbc)

        assertThat(boundary.backfilledCreatedDate()).isEqualTo(backfilled)
        assertThat(boundary.isBeforeTracking(backfilled)).isTrue()
        assertThat(boundary.isBeforeTracking(installedOn.plusDays(3))).isFalse()
        assertThat(boundary.isBeforeTracking(null)).isFalse()
    }

    @Test
    fun `reports no boundary when the migration history is missing`() {
        val jdbc = database(withHistory = false)
        insertMembers(jdbc, backfilled, 3)

        val boundary = SignupTrackingBoundary(jdbc)

        assertThat(boundary.backfilledCreatedDate()).isNull()
        assertThat(boundary.isBeforeTracking(backfilled)).isFalse()
    }

    @Test
    fun `retries the lookup after a database error instead of caching the failure`() {
        val jdbc = database(withHistory = false)
        insertMembers(jdbc, backfilled, 3)
        val boundary = SignupTrackingBoundary(jdbc)

        assertThat(boundary.backfilledCreatedDate()).isNull()

        createHistory(jdbc)

        assertThat(boundary.backfilledCreatedDate()).isEqualTo(backfilled)
        assertThat(boundary.isBeforeTracking(backfilled)).isTrue()
    }

    @Test
    fun `keeps a resolved boundary once the lookup has succeeded`() {
        val jdbc = database(withHistory = true)
        insertMembers(jdbc, backfilled, 3)
        val boundary = SignupTrackingBoundary(jdbc)

        assertThat(boundary.backfilledCreatedDate()).isEqualTo(backfilled)

        jdbc.execute("DROP TABLE flyway_schema_history")

        assertThat(boundary.backfilledCreatedDate()).isEqualTo(backfilled)
    }

    private fun database(withHistory: Boolean): JdbcTemplate {
        val dataSource = DriverManagerDataSource("jdbc:h2:mem:signup-${UUID.randomUUID()};DB_CLOSE_DELAY=-1", "sa", "")
        val jdbc = JdbcTemplate(dataSource)
        jdbc.execute("CREATE TABLE member (id BIGINT AUTO_INCREMENT PRIMARY KEY, created_date TIMESTAMP)")
        if (withHistory) {
            createHistory(jdbc)
        }
        return jdbc
    }

    private fun createHistory(jdbc: JdbcTemplate) {
        jdbc.execute(
            "CREATE TABLE flyway_schema_history (version VARCHAR(50), success BOOLEAN, installed_on TIMESTAMP)"
        )
        jdbc.update(
            "INSERT INTO flyway_schema_history (version, success, installed_on) VALUES (?, TRUE, ?)",
            SignupTrackingBoundary.BACKFILL_VERSION,
            Timestamp.valueOf(installedOn),
        )
        jdbc.update(
            "INSERT INTO flyway_schema_history (version, success, installed_on) VALUES ('2.2.9', TRUE, ?)",
            Timestamp.valueOf(installedOn.plusDays(1)),
        )
    }

    private fun insertMembers(jdbc: JdbcTemplate, createdDate: LocalDateTime, count: Int) {
        repeat(count) {
            jdbc.update("INSERT INTO member (created_date) VALUES (?)", Timestamp.valueOf(createdDate))
        }
    }
}
