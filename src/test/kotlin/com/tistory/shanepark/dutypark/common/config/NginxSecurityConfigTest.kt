package com.tistory.shanepark.dutypark.common.config

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource
import java.io.File

class NginxSecurityConfigTest {

    @ParameterizedTest
    @ValueSource(strings = ["data/nginx.conf", "data/nginx.local.conf"])
    fun `access logs use only approved request metadata`(path: String) {
        val config = File(path).readLines().map { it.substringBefore('#').trim() }
        assertThat(config.filter { it.startsWith("access_log ") })
            .containsExactly("access_log /var/log/nginx/access.log metadata;")

        val format = config.joinToString(" ").substringAfter("log_format metadata ", "").substringBefore(';')
        val fields = Regex("""\$\w+|\$\{\w+}""").findAll(format).map { it.value }.toList()
        assertThat(fields).containsExactlyInAnyOrder(
            "\$remote_addr", "\$time_iso8601", "\$request_method", "\$status",
            "\$body_bytes_sent", "\$request_time", "\$upstream_http_x_request_id"
        )
    }

    @ParameterizedTest
    @ValueSource(strings = ["data/nginx.conf", "data/nginx.local.conf"])
    fun `nginx hides version and disables MIME sniffing for SPA responses and assets`(path: String) {
        val config = File(path).readLines().map { it.substringBefore('#').trim() }
        assertThat(config.filter { it.startsWith("server_tokens ") }).containsExactly("server_tokens off;")
        for (location in listOf("= /index.html", "@spa_fallback", "/assets/")) {
            val block = config.dropWhile { it != "location $location {" }.takeWhile { it != "}" }
            assertThat(block).describedAs(location).contains("add_header X-Content-Type-Options nosniff always;")
        }
    }

    @ParameterizedTest
    @ValueSource(strings = ["data/nginx.conf", "data/nginx.local.conf"])
    fun `only same origin pages can frame the SPA`(path: String) {
        val config = File(path).readLines().map { it.substringBefore('#').trim() }
        for (location in listOf("= /index.html", "@spa_fallback")) {
            val block = config.dropWhile { it != "location $location {" }.takeWhile { it != "}" }
            assertThat(block).describedAs(location).contains(
                "add_header Content-Security-Policy \"frame-ancestors 'self'\" always;",
                "add_header X-Frame-Options SAMEORIGIN always;"
            )
        }
    }
}
