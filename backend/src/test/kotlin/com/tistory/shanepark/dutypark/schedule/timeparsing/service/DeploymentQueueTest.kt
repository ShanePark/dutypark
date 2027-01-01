package com.tistory.shanepark.dutypark.schedule.timeparsing.service

import com.tistory.shanepark.dutypark.common.scheduling.DeploymentSlot
import com.tistory.shanepark.dutypark.consent.service.AiScheduleParsingConsentService
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.schedule.domain.entity.Schedule
import com.tistory.shanepark.dutypark.schedule.domain.enums.ParsingTimeStatus.WAIT
import com.tistory.shanepark.dutypark.schedule.repository.ScheduleRepository
import com.tistory.shanepark.dutypark.schedule.timeparsing.domain.ScheduleTimeParsingTask
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import org.mockito.kotlin.any
import org.mockito.kotlin.mock
import org.mockito.kotlin.never
import org.mockito.kotlin.times
import org.mockito.kotlin.verify
import org.mockito.kotlin.verifyNoInteractions
import org.mockito.kotlin.whenever
import org.springframework.boot.autoconfigure.aop.AopAutoConfiguration
import org.springframework.context.annotation.AnnotationConfigApplicationContext
import org.springframework.core.env.SystemEnvironmentPropertySource
import org.springframework.scheduling.annotation.Scheduled
import org.springframework.test.context.support.TestPropertySourceUtils
import org.springframework.test.util.ReflectionTestUtils
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.StandardCopyOption.REPLACE_EXISTING
import java.nio.file.attribute.FileTime
import java.time.LocalDateTime
import java.util.concurrent.ScheduledThreadPoolExecutor
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.io.path.writeText

class DeploymentQueueTest {
    @TempDir
    lateinit var directory: Path

    private val worker = mock<ScheduleTimeParsingWorker>()
    private val repository = mock<ScheduleRepository>()
    private val consent = mock<AiScheduleParsingConsentService>()
    private val marker get() = directory.resolve("active-slot")

    @Test
    fun `standby skips recovery and leaves incoming tasks in WAIT for the active slot`() {
        marker.writeText("blue\n")
        queueContext("green").use { context ->
            val queue = context.getBean(ScheduleTimeParsingQueueManager::class.java)
            queue.addTask(schedule())

            verify(repository, never()).findAllByParsingTimeStatus(WAIT)
            assertThat(queue.queueSize()).isZero()
            verifyNoInteractions(worker)
        }
    }

    @Test
    fun `stable activation does not scan the schedule table on every poll`() {
        marker.writeText("blue")
        queueContext("blue").use { context ->
            val queue = context.getBean(ScheduleTimeParsingQueueManager::class.java)
            repeat(5) { queue.recoverAfterHandoff() }
            verify(repository).findAllByParsingTimeStatus(WAIT)

            val replacement = directory.resolve("active-slot.new")
            replacement.writeText("blue")
            Files.setLastModifiedTime(replacement, FileTime.fromMillis(1000))
            Files.move(replacement, marker, REPLACE_EXISTING)
            queue.recoverAfterHandoff()
            verify(repository, times(2)).findAllByParsingTimeStatus(WAIT)
        }
    }

    @Test
    fun `a draining worker holding the parsing lock delays but never loses recovered work`() {
        marker.writeText("blue")
        queueContext("green").use { context ->
            val queue = context.getBean(ScheduleTimeParsingQueueManager::class.java)
            (ReflectionTestUtils.getField(queue, "isRunning") as AtomicBoolean).set(true)
            val retries = ReflectionTestUtils.getField(queue, "retryScheduler") as ScheduledThreadPoolExecutor
            whenever(consent.hasCurrentConsent(1L)).thenReturn(true)
            whenever(repository.findAllByParsingTimeStatus(WAIT)).thenReturn(listOf(schedule()))

            DeploymentSlot("blue", directory).runIfActive("schedule-parsing") {
                marker.writeText("green")
                queue.recoverAfterHandoff()
                ReflectionTestUtils.invokeMethod<Unit>(queue, "run")
                verifyNoInteractions(worker)
            }
            retries.queue.single().run()
            ReflectionTestUtils.invokeMethod<Unit>(queue, "run")
            verify(worker).run(any())
            verify(repository).findAllByParsingTimeStatus(WAIT)
        }
    }

    @Test
    fun `takeover recovers late commits but not an in-flight or delayed generation`() {
        queueContext("blue").use { original ->
            val old = original.getBean(ScheduleTimeParsingQueueManager::class.java)
            verifyHandoff(old)
        }
    }

    private fun verifyHandoff(old: ScheduleTimeParsingQueueManager) {
        queueContext("green").use { context ->
            val queue = context.getBean(ScheduleTimeParsingQueueManager::class.java)
            (ReflectionTestUtils.getField(queue, "isRunning") as AtomicBoolean).set(true)
            val first = schedule()
            val late = schedule()
            whenever(consent.hasCurrentConsent(1L)).thenReturn(true)
            whenever(repository.findAllByParsingTimeStatus(WAIT)).thenReturn(listOf(first))
            whenever(worker.run(any())).thenAnswer { invocation ->
                old.addTask(first)
                queue.recoverAfterHandoff()
                invocation.getArgument<ScheduleTimeParsingTask>(0).reserveTransientRetry()
                true
            }

            marker.writeText("green")
            queue.recoverAfterHandoff()
            queue.addTask(first)
            assertThat(queue.queueSize()).isOne()
            ReflectionTestUtils.invokeMethod<Unit>(queue, "run")
            verify(worker).run(any())

            whenever(repository.findAllByParsingTimeStatus(WAIT)).thenReturn(listOf(first, late))
            old.addTask(late)
            queue.recoverAfterHandoff()
            assertThat(queue.queueSize()).isOne()
            marker.writeText("blue")
            ReflectionTestUtils.invokeMethod<Unit>(queue, "run")
            verify(worker).run(any())
        }
    }

    @Test
    fun `scheduled methods require activation and cannot overlap across a slot switch`() {
        queueContext("blue").use { blue ->
            queueContext("green").use { green ->
                val original = blue.getBean(Jobs::class.java)
                val candidate = green.getBean(Jobs::class.java)
                original.cleanup()
                assertThat(original.runs).isZero()
                marker.writeText("blue")
                candidate.cleanup()
                assertThat(candidate.runs).isZero()

                original.duringCleanup = {
                    marker.writeText("green")
                    candidate.cleanup()
                    candidate.independentJob()
                }
                original.cleanup()
                assertThat(original.runs).isOne()
                assertThat(candidate.runs).isZero()
                assertThat(candidate.otherRuns).isOne()
                candidate.cleanup()
                assertThat(candidate.runs).isOne()
            }
        }
    }

    open class Jobs {
        open var runs = 0
        open var otherRuns = 0
        open var duringCleanup: () -> Unit = {}

        @Scheduled(cron = "0 30 2 * * *")
        open fun cleanup() {
            runs++
            duringCleanup()
        }

        @Scheduled(fixedDelay = 5000)
        open fun independentJob() {
            otherRuns++
        }
    }

    private fun schedule(): Schedule {
        val member = Member("").also { ReflectionTestUtils.setField(it, "id", 1L) }
        val now = LocalDateTime.now()
        return Schedule(member, "meeting", startDateTime = now, endDateTime = now)
    }

    private fun queueContext(slot: String) = AnnotationConfigApplicationContext().apply {
        environment.propertySources.addFirst(
            SystemEnvironmentPropertySource("deployment", mapOf("DUTYPARK_DEPLOYMENT_SLOT" to slot))
        )
        TestPropertySourceUtils.addInlinedPropertiesToEnvironment(
            this,
            "dutypark.deployment.directory=$directory",
            "spring.ai.openai.api-key=test",
            "spring.ai.rate-limit.rpm=30",
            "spring.ai.rate-limit.rpd=14400",
        )
        beanFactory.registerSingleton("worker", worker)
        beanFactory.registerSingleton("repository", repository)
        beanFactory.registerSingleton("consent", consent)
        scan("com.tistory.shanepark.dutypark.common.scheduling")
        register(AopAutoConfiguration::class.java, ScheduleTimeParsingQueueManager::class.java, Jobs::class.java)
        refresh()
    }
}
