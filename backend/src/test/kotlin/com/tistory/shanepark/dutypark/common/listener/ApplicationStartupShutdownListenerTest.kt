package com.tistory.shanepark.dutypark.common.listener

import com.google.gson.JsonObject
import com.tistory.shanepark.dutypark.common.scheduling.DeploymentSlot
import com.tistory.shanepark.dutypark.common.slack.SlackEventLevel
import com.tistory.shanepark.dutypark.common.slack.notifier.SlackEventNotifier
import com.tistory.shanepark.dutypark.common.slack.notifier.SlackNotifier
import net.gpedro.integrations.slack.SlackMessage
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import org.mockito.kotlin.argumentCaptor
import org.mockito.kotlin.mock
import org.mockito.kotlin.verify
import org.mockito.kotlin.verifyNoInteractions
import org.springframework.core.task.SyncTaskExecutor
import org.springframework.core.task.TaskExecutor
import org.springframework.core.task.TaskRejectedException
import java.nio.file.Path
import kotlin.io.path.writeText

class ApplicationStartupShutdownListenerTest {

    private val notifier: SlackNotifier = mock()

    @TempDir
    lateinit var directory: Path

    @Test
    fun `ready alert shows the deployed branch and commit`() {
        listener(SyncTaskExecutor()).onApplicationReady()

        val attachment = capturedAttachment()
        assertThat(attachment["title"].asString).isEqualTo("🟢 Application ready")
        assertThat(attachment["text"].asString).isEqualTo("`main`  `a57ce8a`")
        assertThat(attachment["color"].asString).isEqualTo(SlackEventLevel.INFO.color)
    }

    @Test
    fun `shutdown alert is delivered even after the Slack executor stops accepting tasks`() {
        val closedExecutor = TaskExecutor { throw TaskRejectedException("executor shut down") }

        listener(closedExecutor).onApplicationShutdown()

        val attachment = capturedAttachment()
        assertThat(attachment["title"].asString).isEqualTo("🔴 Application shutting down")
        assertThat(attachment["color"].asString).isEqualTo(SlackEventLevel.MUTED.color)
    }

    @Test
    fun `candidate stays silent without an active marker or while the other slot is active`() {
        val candidate = listener(SyncTaskExecutor(), "green")
        candidate.onApplicationReady()
        candidate.onApplicationShutdown()
        directory.resolve("active-slot").writeText("blue\n")
        candidate.onApplicationReady()
        candidate.onApplicationShutdown()

        verifyNoInteractions(notifier)
    }

    @Test
    fun `ready alert identifies an active restart and the retired slot shuts down silently`() {
        val marker = directory.resolve("active-slot")
        marker.writeText("blue\n")
        val blue = listener(SyncTaskExecutor(), "blue")
        blue.onApplicationReady()
        marker.writeText("green\n")
        blue.onApplicationShutdown()

        val attachment = capturedAttachment()
        assertThat(attachment["text"].asString).isEqualTo("`blue`  `main`  `a57ce8a`")
    }

    @Test
    fun `candidate that becomes active sends a synchronous shutdown alert with slot and commit`() {
        val marker = directory.resolve("active-slot")
        marker.writeText("blue\n")
        val green = listener(TaskExecutor { throw TaskRejectedException("executor shut down") }, "green")
        green.onApplicationReady()
        marker.writeText("green\n")
        green.onApplicationShutdown()

        val attachment = capturedAttachment()
        assertThat(attachment["title"].asString).isEqualTo("🔴 Application shutting down")
        assertThat(attachment["text"].asString).isEqualTo("`green`  `a57ce8a`")
    }

    private fun listener(executor: TaskExecutor, slot: String = "") = ApplicationStartupShutdownListener(
        slackEventNotifier = SlackEventNotifier(notifier, executor),
        commitId = "a57ce8a",
        branch = "main",
        deploymentSlot = DeploymentSlot(slot, directory),
    )

    private fun capturedAttachment(): JsonObject {
        val captor = argumentCaptor<SlackMessage>()
        verify(notifier).call(captor.capture())
        return captor.firstValue.prepare()["attachments"].asJsonArray.single().asJsonObject
    }
}
