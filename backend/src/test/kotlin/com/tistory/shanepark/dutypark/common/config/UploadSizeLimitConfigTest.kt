package com.tistory.shanepark.dutypark.common.config

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource
import org.springframework.boot.env.YamlPropertySourceLoader
import org.springframework.core.env.PropertySource
import org.springframework.core.io.FileSystemResource
import org.springframework.util.unit.DataSize
import java.io.File

/**
 * Guards the production upload limits against the nginx proxy that fronts the API.
 * The test application.yml shadows the production one on the classpath, so both files are read from disk.
 */
class UploadSizeLimitConfigTest {

    private val production: PropertySource<*> = YamlPropertySourceLoader()
        .load("application", FileSystemResource("src/main/resources/application.yml"))
        .first()

    private fun dataSize(name: String): DataSize =
        DataSize.parse(requireNotNull(production.getProperty(name)) { "$name is missing" }.toString())

    @ParameterizedTest
    @ValueSource(strings = ["../deploy/data/nginx.conf", "../deploy/data/nginx.local.conf", "../deploy/data/nginx.deploy.conf"])
    fun `multipart request limit matches the proxy body limit`(nginxConf: String) {
        // nginx sizes use binary units: 10M = 10 * 1024 * 1024 bytes, the same as Spring's 10MB.
        val proxyLimit = Regex("""client_max_body_size\s+(\d+)([kKmM]?);""")
            .find(File(nginxConf).readText())
            ?.destructured
            ?.let { (value, unit) -> DataSize.parse("$value${unit.uppercase()}B") }

        assertThat(proxyLimit).isEqualTo(DataSize.ofMegabytes(10))
        assertThat(dataSize("spring.servlet.multipart.max-request-size")).isEqualTo(proxyLimit)
        assertThat(dataSize("spring.servlet.multipart.max-file-size")).isEqualTo(proxyLimit)
    }

    @Test
    fun `stored file limit leaves headroom for the multipart envelope`() {
        val requestLimit = dataSize("spring.servlet.multipart.max-request-size")

        assertThat(dataSize("dutypark.storage.max-file-size").toBytes())
            .isEqualTo(requestLimit.toBytes() - DataSize.ofKilobytes(64).toBytes())
            .isEqualTo(10_420_224L)
    }
}
