package com.tistory.shanepark.dutypark.policy.migration

import java.nio.file.Files
import java.nio.file.Path
import java.sql.Statement
import kotlin.io.path.name

/**
 * Replays every Flyway migration that writes `policy_version`, in version order, on an H2 (MySQL mode) database,
 * so tests see the same policy rows production has.
 */
object PolicyMigrationChain {
    private val migrationDir: Path = Path.of(System.getProperty("user.dir"))
        .resolve("src/main/resources/db/migration/v2")
    private val writesPolicyVersion = Regex(
        """\b(CREATE TABLE|ALTER TABLE|INSERT INTO|UPDATE)\s+policy_version\b""",
        RegexOption.IGNORE_CASE,
    )

    fun policyMigrations(): List<Path> = Files.list(migrationDir).use { files ->
        files.filter { it.name.startsWith("V") && it.name.endsWith(".sql") }
            .filter { writesPolicyVersion.containsMatchIn(Files.readString(it)) }
            .toList()
            .sortedWith { a, b -> compareVersions(version(a), version(b)) }
    }

    fun version(migration: Path): List<Int> =
        migration.name.removePrefix("V").substringBefore("__").split('.').map(String::toInt)

    fun compareVersions(a: List<Int>, b: List<Int>): Int {
        a.zip(b).forEach { (x, y) -> if (x != y) return x.compareTo(y) }
        return a.size.compareTo(b.size)
    }

    /** Applies the policy migrations whose version passes [include]. */
    fun apply(statement: Statement, include: (List<Int>) -> Boolean = { true }) {
        // V2.2.29 creates a consent table with a foreign key to member.
        statement.execute("CREATE TABLE IF NOT EXISTS member (id BIGINT AUTO_INCREMENT PRIMARY KEY)")
        policyMigrations()
            .filter { include(version(it)) }
            .forEach { statement.execute(Files.readString(it)) }
    }
}
