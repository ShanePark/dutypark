package com.tistory.shanepark.dutypark.policy.migration

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import java.nio.file.Files
import java.nio.file.Path
import java.sql.DriverManager
import java.sql.Statement

class EnglishPolicyContentMigrationTest {

    private val migration = Path.of(System.getProperty("user.dir")).resolve(
        "src/main/resources/db/migration/v2/V2.2.64__add_english_policy_content.sql"
    )
    private val migrationVersion = listOf(2, 2, 64)
    private val translatedVersions = mapOf(
        "TERMS" to "2026-08-20",
        "PRIVACY" to "2026-08-19",
        "AI_SCHEDULE_PARSING" to "2026-08-14",
    )
    private val englishTitles = mapOf(
        "TERMS" to "Dutypark Terms of Service",
        "PRIVACY" to "Privacy Policy",
        "AI_SCHEDULE_PARSING" to "Optional Consent Notice for AI Schedule Time Recognition",
    )
    private val translationNotice =
        "This English version is provided for convenience. If it differs from the Korean version, the Korean version prevails."

    @Test
    fun `migration only adds English bodies to the current version of each policy`() {
        assertThat(Files.exists(migration)).isTrue()
        val sql = Files.readString(migration)
        assertThat(sql).contains("ALTER TABLE policy_version", "ADD COLUMN content_en TEXT NULL")
        assertThat(sql).doesNotContain("INSERT INTO policy_version", "DELETE FROM policy_version", "SET content =")

        withMigratedDatabase("english-policy-content-history") { statement, before ->
            assertThat(rows(statement)).isEqualTo(before)

            val translated = statement.executeQuery(
                "SELECT policy_type, version FROM policy_version WHERE content_en IS NOT NULL ORDER BY policy_type"
            ).use { result ->
                buildMap { while (result.next()) put(result.getString(1), result.getString(2)) }
            }
            assertThat(translated).isEqualTo(translatedVersions)
        }
    }

    @Test
    fun `English bodies mirror the Korean structure and start with the translation notice`() {
        withMigratedDatabase("english-policy-content-structure") { statement, _ ->
            translatedVersions.forEach { (policyType, version) ->
                val (korean, english) = statement.executeQuery(
                    """
                    SELECT content, content_en FROM policy_version
                    WHERE policy_type = '$policyType' AND version = '$version'
                    """.trimIndent()
                ).use { result ->
                    assertThat(result.next()).isTrue()
                    result.getString("content") to result.getString("content_en")
                }

                assertThat(english)
                    .describedAs(policyType)
                    .startsWith("${englishTitles.getValue(policyType)}\n\n$translationNotice\n\n")
                    .doesNotContainPattern("[\\uAC00-\\uD7A3]")
                    .doesNotContain("\r")

                val koreanLines = korean.lines()
                // The notice paragraph and its trailing blank line are the only additions.
                val englishLines = english.lines().let { it.take(2) + it.drop(4) }
                assertThat(englishLines.map(::lineKind))
                    .describedAs("$policyType line structure")
                    .isEqualTo(koreanLines.map(::lineKind))

                assertThat(dates.findAll(english).map { it.value }.toList())
                    .describedAs("$policyType dates")
                    .isEqualTo(dates.findAll(korean).map { it.value }.toList())
                assertThat(links.findAll(english).map { it.value }.toList())
                    .describedAs("$policyType links")
                    .isEqualTo(links.findAll(korean).map { it.value }.toList())
            }
        }
    }

    private fun withMigratedDatabase(name: String, block: (Statement, List<List<Any?>>) -> Unit) {
        DriverManager.getConnection("jdbc:h2:mem:$name;MODE=MySQL").use { connection ->
            connection.createStatement().use { statement ->
                PolicyMigrationChain.apply(statement) { PolicyMigrationChain.compareVersions(it, migrationVersion) < 0 }
                val before = rows(statement)
                statement.execute(Files.readString(migration))
                block(statement, before)
            }
        }
    }

    private fun rows(statement: Statement): List<List<Any?>> = statement.executeQuery(
        "SELECT id, policy_type, version, content, effective_date, created_at FROM policy_version ORDER BY id"
    ).use { result ->
        buildList { while (result.next()) add((1..6).map { result.getObject(it) }) }
    }

    /** Markdown shape of a line, so the English body renders with the same headings, lists and tables. */
    private fun lineKind(line: String): String = when {
        line.isBlank() -> "blank"
        line.startsWith("## ") -> "heading"
        line.startsWith("|") && line.trim('|').all { it == '-' || it == '|' } -> "table-separator:${line.count { it == '|' }}"
        line.startsWith("|") -> "table-row:${line.count { it == '|' }}"
        Regex("""^\d+\. """).containsMatchIn(line) -> "ordered:${line.substringBefore('.')}"
        Regex("""^ {3}\d+\) """).containsMatchIn(line) -> "nested-ordered:${line.trim().substringBefore(')')}"
        line.startsWith("   - ") -> "nested-bullet"
        line.startsWith("- ") -> "bullet"
        else -> "text"
    }

    private companion object {
        val dates = Regex("""\d{4}-\d{2}-\d{2}""")
        val links = Regex("""https?://\S+|/support\b""")
    }
}
