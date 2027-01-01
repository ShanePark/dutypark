package com.tistory.shanepark.dutypark.schedule.timeparsing.service

import ch.qos.logback.classic.Logger
import ch.qos.logback.classic.spi.ILoggingEvent
import ch.qos.logback.core.read.ListAppender
import com.tistory.shanepark.dutypark.common.scheduling.DeploymentSlot
import com.tistory.shanepark.dutypark.consent.service.AiScheduleParsingConsentService
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.schedule.domain.entity.Schedule
import com.tistory.shanepark.dutypark.schedule.domain.enums.ParsingTimeStatus
import com.tistory.shanepark.dutypark.schedule.domain.enums.ParsingTimeStatus.PARSED
import com.tistory.shanepark.dutypark.schedule.domain.enums.ParsingTimeStatus.WAIT
import com.tistory.shanepark.dutypark.schedule.repository.ScheduleRepository
import com.tistory.shanepark.dutypark.schedule.timeparsing.domain.ScheduleTimeParsingTask
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.extension.ExtendWith
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource
import org.mockito.Mock
import org.mockito.Mockito.`when`
import org.mockito.Mockito.lenient
import org.mockito.junit.jupiter.MockitoExtension
import org.mockito.kotlin.any
import org.mockito.kotlin.never
import org.mockito.kotlin.times
import org.mockito.kotlin.verify
import org.mockito.kotlin.whenever
import org.slf4j.LoggerFactory
import org.springframework.test.util.ReflectionTestUtils
import org.springframework.transaction.support.TransactionSynchronizationManager
import java.nio.file.Path
import java.time.LocalDateTime
import java.util.concurrent.CountDownLatch
import java.util.concurrent.RunnableScheduledFuture
import java.util.concurrent.ScheduledThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

@ExtendWith(MockitoExtension::class)
class ScheduleTimeParsingQueueManagerTest {

    private val fixedDateTime = LocalDateTime.of(2025, 1, 15, 12, 0, 0)
    private val standalone = DeploymentSlot("", Path.of("."))

    @Mock
    lateinit var worker: ScheduleTimeParsingWorker

    @Mock
    lateinit var scheduleRepository: ScheduleRepository

    @Mock
    lateinit var aiScheduleParsingConsentService: AiScheduleParsingConsentService

    lateinit var queueManager: ScheduleTimeParsingQueueManager

    @BeforeEach
    fun setUp() {
        queueManager = ScheduleTimeParsingQueueManager(
            worker = worker,
            scheduleRepository = scheduleRepository,
            aiScheduleParsingConsentService = aiScheduleParsingConsentService,
            geminiApiKey = "GEMINI_KEY",
            rpmLimit = 30,
            rpdLimit = 14400,
            deployment = standalone,
        )
        lenient().`when`(aiScheduleParsingConsentService.hasCurrentConsent(any())).thenReturn(true)
        // Queue contents are asserted and drained by hand, so keep the background worker from taking tasks.
        workerRunning().set(true)
    }

    @AfterEach
    fun tearDown() {
        queueManager.shutdown()
    }

    @Test
    fun `init should load WAIT schedules into queue`() {
        val schedules = listOf(
            makeSchedule(),
            makeSchedule(),
        )
        `when`(scheduleRepository.findAllByParsingTimeStatus(WAIT)).thenReturn(schedules)

        queueManager.init()

        assertEquals(2, queueManager.queueSize())
        verify(scheduleRepository, times(1)).findAllByParsingTimeStatus(WAIT)
    }

    @Test
    fun `init reclassifies WAIT schedules without owner consent as SKIP`() {
        val consented = makeSchedule(memberId = 1L)
        val nonConsented = makeSchedule(memberId = 2L)
        whenever(scheduleRepository.findAllByParsingTimeStatus(WAIT)).thenReturn(listOf(consented, nonConsented))
        whenever(aiScheduleParsingConsentService.hasCurrentConsent(1L)).thenReturn(true)
        whenever(aiScheduleParsingConsentService.hasCurrentConsent(2L)).thenReturn(false)
        whenever(
            scheduleRepository.updateParsingStatusIfCurrent(
                nonConsented.id,
                nonConsented.parsingGeneration,
                WAIT,
                ParsingTimeStatus.SKIP,
            )
        ).thenReturn(1)

        queueManager.init()

        assertEquals(1, queueManager.queueSize())
        assertEquals(ParsingTimeStatus.SKIP, nonConsented.parsingTimeStatus)
        verify(scheduleRepository).updateParsingStatusIfCurrent(
            nonConsented.id,
            nonConsented.parsingGeneration,
            WAIT,
            ParsingTimeStatus.SKIP,
        )
    }

    @Test
    fun `addTask should add only WAIT status tasks to queue`() {
        val waitSchedule = makeSchedule()
        val nonWaitSchedule = makeSchedule(PARSED)

        queueManager.addTask(waitSchedule)
        queueManager.addTask(nonWaitSchedule)

        assertEquals(1, queueManager.queueSize())
    }

    @Test
    fun `idle queue starts a new task immediately`() {
        val started = CountDownLatch(1)
        whenever(worker.run(any())).thenAnswer {
            started.countDown()
            false
        }
        workerRunning().set(false)

        queueManager.addTask(makeSchedule())

        assertThat(started.await(5, TimeUnit.SECONDS)).isTrue()
    }

    @Test
    fun `addTask inside a transaction enqueues only after commit`() {
        val schedule = makeSchedule()
        TransactionSynchronizationManager.initSynchronization()
        TransactionSynchronizationManager.setActualTransactionActive(true)

        try {
            queueManager.addTask(schedule)

            assertEquals(0, queueManager.queueSize())

            TransactionSynchronizationManager.getSynchronizations().forEach { it.afterCommit() }
            assertEquals(1, queueManager.queueSize())
        } finally {
            TransactionSynchronizationManager.setActualTransactionActive(false)
            TransactionSynchronizationManager.clearSynchronization()
        }
    }

    @Test
    fun `rolled back transaction does not enqueue task`() {
        val schedule = makeSchedule()
        TransactionSynchronizationManager.initSynchronization()
        TransactionSynchronizationManager.setActualTransactionActive(true)

        try {
            queueManager.addTask(schedule)
            TransactionSynchronizationManager.getSynchronizations().forEach {
                it.afterCompletion(org.springframework.transaction.support.TransactionSynchronization.STATUS_ROLLED_BACK)
            }

            assertEquals(0, queueManager.queueSize())
        } finally {
            TransactionSynchronizationManager.setActualTransactionActive(false)
            TransactionSynchronizationManager.clearSynchronization()
        }
    }

    @ParameterizedTest
    @ValueSource(strings = ["", "EMPTY"])
    fun `missing API key disables startup recovery and new tasks`(apiKey: String) {
        queueManager.shutdown()
        queueManager = ScheduleTimeParsingQueueManager(
            worker = worker,
            scheduleRepository = scheduleRepository,
            aiScheduleParsingConsentService = aiScheduleParsingConsentService,
            geminiApiKey = apiKey,
            rpmLimit = 30,
            rpdLimit = 14400,
            deployment = standalone,
        )
        val schedule = makeSchedule()

        queueManager.init()
        queueManager.addTask(schedule)

        assertEquals(0, queueManager.queueSize())
        verify(scheduleRepository, never()).findAllByParsingTimeStatus(WAIT)
    }

    @Test
    fun `init never logs API key fragments`() {
        queueManager.shutdown()
        val secret = "abcdSECRETwxyz"
        queueManager = ScheduleTimeParsingQueueManager(
            worker = worker,
            scheduleRepository = scheduleRepository,
            aiScheduleParsingConsentService = aiScheduleParsingConsentService,
            geminiApiKey = secret,
            rpmLimit = 30,
            rpdLimit = 14400,
            deployment = standalone,
        )
        whenever(scheduleRepository.findAllByParsingTimeStatus(WAIT)).thenReturn(emptyList())
        val logger = LoggerFactory.getLogger(ScheduleTimeParsingQueueManager::class.java) as Logger
        val appender = ListAppender<ILoggingEvent>().apply { start() }
        logger.addAppender(appender)

        try {
            queueManager.init()
        } finally {
            logger.detachAppender(appender)
            appender.stop()
        }

        val messages = appender.list.map(ILoggingEvent::getFormattedMessage)
        assertFalse(messages.any { message ->
            message.contains(secret) ||
                message.contains(secret.take(4)) ||
                message.contains(secret.takeLast(4))
        })
    }

    @Test
    fun `shutdown rejects new in-memory tasks and leaves schedule in WAIT`() {
        val schedule = makeSchedule()

        queueManager.shutdown()
        queueManager.addTask(schedule)

        assertEquals(0, queueManager.queueSize())
        assertEquals(WAIT, schedule.parsingTimeStatus)
    }

    @Test
    fun `unexpected worker failure is retried after a delay without blocking the next queued task`() {
        val first = makeSchedule()
        val second = makeSchedule()
        whenever(worker.run(any()))
            .thenThrow(RuntimeException("temporary repository failure"))
            .thenReturn(false)
        val logger = LoggerFactory.getLogger(ScheduleTimeParsingQueueManager::class.java) as Logger
        val appender = ListAppender<ILoggingEvent>().apply { start() }
        logger.addAppender(appender)
        queueManager.addTask(first)
        queueManager.addTask(second)

        try {
            ReflectionTestUtils.invokeMethod<Unit>(queueManager, "run")
        } finally {
            logger.detachAppender(appender)
            appender.stop()
        }

        verify(worker, times(2)).run(any())
        assertEquals(0, queueManager.queueSize())
        val pendingRetry = retryScheduler().queue.single() as RunnableScheduledFuture<*>
        assertThat(pendingRetry.getDelay(TimeUnit.SECONDS)).isBetween(5L, 10L)

        pendingRetry.run()
        ReflectionTestUtils.invokeMethod<Unit>(queueManager, "run")

        verify(worker, times(3)).run(any())
        assertEquals(0, queueManager.queueSize())
        val failureLog = appender.list.first().formattedMessage
        assertThat(failureLog)
            .contains(first.id.toString())
            .contains(first.parsingGeneration.toString())
            .contains("\"causeTypes\":[\"RuntimeException\"]")
            .contains("\"stackFrames\":[")
            .doesNotContain("temporary repository failure")
    }

    @Test
    fun `shutdown leaves already queued tasks untouched for next startup recovery`() {
        queueManager.addTask(makeSchedule())
        queueManager.addTask(makeSchedule())

        queueManager.shutdown()
        ReflectionTestUtils.invokeMethod<Unit>(queueManager, "run")

        verify(worker, never()).run(any())
        assertEquals(2, queueManager.queueSize())
    }

    @Test
    fun `transient failure re-enqueues the same task through the queue after the reserved delay`() {
        val schedule = makeSchedule()
        val runTasks = mutableListOf<ScheduleTimeParsingTask>()
        whenever(worker.run(any())).thenAnswer { invocation ->
            val task = invocation.getArgument<ScheduleTimeParsingTask>(0)
            runTasks += task
            task.reserveTransientRetry()
            true
        }
        queueManager.addTask(schedule)

        ReflectionTestUtils.invokeMethod<Unit>(queueManager, "run")

        assertEquals(0, queueManager.queueSize())
        val pendingRetry = retryScheduler().queue.single() as RunnableScheduledFuture<*>
        assertThat(pendingRetry.getDelay(TimeUnit.SECONDS)).isBetween(55L, 60L)

        pendingRetry.run()

        assertEquals(1, queueManager.queueSize())
        ReflectionTestUtils.invokeMethod<Unit>(queueManager, "run")
        assertThat(runTasks).hasSize(2)
        assertThat(runTasks[1]).isSameAs(runTasks[0])
        assertThat(runTasks[1].attempt).isEqualTo(3)
    }

    @Test
    fun `shutdown drops pending delayed retries and leaves the schedule for startup recovery`() {
        whenever(worker.run(any())).thenAnswer { invocation ->
            invocation.getArgument<ScheduleTimeParsingTask>(0).reserveTransientRetry()
            true
        }
        queueManager.addTask(makeSchedule())
        ReflectionTestUtils.invokeMethod<Unit>(queueManager, "run")
        val pendingRetry = retryScheduler().queue.single() as RunnableScheduledFuture<*>

        queueManager.shutdown()
        pendingRetry.run()

        assertThat(retryScheduler().isShutdown).isTrue()
        assertEquals(0, queueManager.queueSize())
    }

    @Test
    fun `transient failure reported while shutting down does not schedule a retry`() {
        whenever(worker.run(any())).thenAnswer { invocation ->
            invocation.getArgument<ScheduleTimeParsingTask>(0).reserveTransientRetry()
            queueManager.shutdown()
            true
        }
        queueManager.addTask(makeSchedule())

        ReflectionTestUtils.invokeMethod<Unit>(queueManager, "run")

        assertThat(retryScheduler().queue).isEmpty()
        assertEquals(0, queueManager.queueSize())
    }

    private fun workerRunning(): AtomicBoolean =
        ReflectionTestUtils.getField(queueManager, "isRunning") as AtomicBoolean

    private fun retryScheduler(): ScheduledThreadPoolExecutor =
        ReflectionTestUtils.getField(queueManager, "retryScheduler") as ScheduledThreadPoolExecutor

    private fun makeSchedule(
        parsingTimeStatus: ParsingTimeStatus = WAIT,
        memberId: Long = 1L,
    ): Schedule {
        val member = Member("")
        ReflectionTestUtils.setField(member, "id", memberId)
        val schedule = Schedule(member = member, content = "", startDateTime = fixedDateTime, endDateTime = fixedDateTime)
        schedule.parsingTimeStatus = parsingTimeStatus
        return schedule
    }

}
