package com.tistory.shanepark.dutypark.admin.service

import com.tistory.shanepark.dutypark.common.config.logger
import org.springframework.jdbc.core.JdbcTemplate
import org.springframework.stereotype.Component
import java.time.LocalDateTime

/**
 * Finds the `created_date` that migration 2.2.8 stamped on every member that existed before signup
 * dates were recorded. That backfill ran `now()` once, so it is the most common value written
 * shortly before the migration was recorded as installed.
 */
@Component
class SignupTrackingBoundary(
    private val jdbcTemplate: JdbcTemplate,
) {
    private val log = logger()

    @Volatile
    private var resolved: Resolved? = null

    fun isBeforeTracking(createdDate: LocalDateTime?): Boolean {
        val backfilled = backfilledCreatedDate() ?: return false
        return createdDate == backfilled
    }

    fun backfilledCreatedDate(): LocalDateTime? {
        resolved?.let { return it.value }
        // A failed lookup is not cached, so a transient database error does not hide the boundary
        // until restart.
        val value = try {
            detect()
        } catch (e: Exception) {
            log.info("Signup tracking boundary unavailable: {}", e.message)
            return null
        }
        resolved = Resolved(value)
        return value
    }

    private fun detect(): LocalDateTime? {
        val installedOn = jdbcTemplate.query(
            "SELECT installed_on FROM flyway_schema_history WHERE version = ? AND success = TRUE",
            { rs, _ -> rs.getTimestamp(1)?.toLocalDateTime() },
            BACKFILL_VERSION,
        ).firstOrNull() ?: return null

        return jdbcTemplate.query(
            """
            SELECT created_date FROM member
            WHERE created_date BETWEEN ? AND ?
            GROUP BY created_date
            ORDER BY COUNT(*) DESC, created_date DESC
            LIMIT 1
            """.trimIndent(),
            { rs, _ -> rs.getTimestamp(1)?.toLocalDateTime() },
            installedOn.minus(BACKFILL_WINDOW),
            installedOn,
        ).firstOrNull()
    }

    private data class Resolved(val value: LocalDateTime?)

    companion object {
        const val BACKFILL_VERSION = "2.2.8"
        private val BACKFILL_WINDOW = java.time.Duration.ofMinutes(10)
    }
}
