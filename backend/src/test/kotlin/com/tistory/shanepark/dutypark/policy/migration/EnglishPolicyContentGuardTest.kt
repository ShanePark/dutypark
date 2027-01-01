package com.tistory.shanepark.dutypark.policy.migration

import com.tistory.shanepark.dutypark.policy.domain.enums.PolicyType
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import java.nio.file.Files
import java.sql.DriverManager
import kotlin.io.path.name

/**
 * Every policy version published from V2.2.64 on must ship an English body (content_en),
 * so English clients never fall back to Korean for a current policy.
 */
class EnglishPolicyContentGuardTest {

    private val englishContentVersion = listOf(2, 2, 64)
    private val insertColumns = Regex("""INSERT\s+INTO\s+policy_version\s*\(([^)]*)\)""", RegexOption.IGNORE_CASE)

    @Test
    fun `policy migrations after English content was introduced insert content_en`() {
        val missing = PolicyMigrationChain.policyMigrations()
            .filter { PolicyMigrationChain.compareVersions(PolicyMigrationChain.version(it), englishContentVersion) > 0 }
            .filter { insertsWithoutEnglish(Files.readString(it)) > 0 }
            .map { it.name }

        assertThat(missing).describedAs("migrations publishing a policy version without content_en").isEmpty()
    }

    @Test
    fun `insert detector flags a policy version without content_en`() {
        assertThat(
            insertsWithoutEnglish(
                "INSERT INTO policy_version (policy_type, version, content, effective_date, created_at) SELECT 1;"
            )
        ).isEqualTo(1)
        assertThat(
            insertsWithoutEnglish(
                "insert into policy_version (policy_type, version, content, content_en, effective_date, created_at) select 1;"
            )
        ).isZero()
    }

    private fun insertsWithoutEnglish(sql: String): Int = insertColumns.findAll(sql)
        .count { insert -> insert.groupValues[1].split(',').none { it.trim().equals("content_en", ignoreCase = true) } }

    @Test
    fun `latest version of every policy type has an English body`() {
        DriverManager.getConnection("jdbc:h2:mem:english-policy-content-guard;MODE=MySQL").use { connection ->
            connection.createStatement().use { statement ->
                PolicyMigrationChain.apply(statement)

                PolicyType.entries.forEach { policyType ->
                    statement.executeQuery(
                        """
                        SELECT version, content_en FROM policy_version
                        WHERE policy_type = '${policyType.name}'
                        ORDER BY effective_date DESC, id DESC
                        LIMIT 1
                        """.trimIndent()
                    ).use { result ->
                        assertThat(result.next()).describedAs("$policyType has a published version").isTrue()
                        assertThat(result.getString("content_en"))
                            .describedAs("$policyType ${result.getString("version")} English body")
                            .isNotBlank()
                    }
                }
            }
        }
    }
}
