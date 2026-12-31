package com.tistory.shanepark.dutypark.schedule.timeparsing.service

import com.tistory.shanepark.dutypark.common.config.logger
import com.tistory.shanepark.dutypark.common.logging.auditContext
import com.tistory.shanepark.dutypark.common.scheduling.DeploymentSlot
import com.tistory.shanepark.dutypark.consent.service.AiScheduleParsingConsentService
import com.tistory.shanepark.dutypark.schedule.domain.entity.Schedule
import com.tistory.shanepark.dutypark.schedule.domain.enums.ParsingTimeStatus.SKIP
import com.tistory.shanepark.dutypark.schedule.domain.enums.ParsingTimeStatus.WAIT
import com.tistory.shanepark.dutypark.schedule.repository.ScheduleRepository
import com.tistory.shanepark.dutypark.schedule.timeparsing.domain.ScheduleTimeParsingTask
import jakarta.annotation.PostConstruct
import jakarta.annotation.PreDestroy
import org.springframework.beans.factory.annotation.Value
import org.springframework.scheduling.annotation.Scheduled
import org.springframework.stereotype.Component
import org.springframework.transaction.support.TransactionSynchronization
import org.springframework.transaction.support.TransactionSynchronizationManager
import java.io.IOException
import java.nio.file.Files
import java.nio.file.attribute.FileTime
import java.time.Duration
import java.time.LocalDateTime
import java.util.*
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ScheduledThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

@Component
class ScheduleTimeParsingQueueManager(
    private val worker: ScheduleTimeParsingWorker,
    private val scheduleRepository: ScheduleRepository,
    private val aiScheduleParsingConsentService: AiScheduleParsingConsentService,
    @param:Value("\${spring.ai.openai.api-key}") private val geminiApiKey: String,
    @param:Value("\${spring.ai.rate-limit.rpm}") private val rpmLimit: Int,
    @param:Value("\${spring.ai.rate-limit.rpd}") private val rpdLimit: Int,
    private val deployment: DeploymentSlot,
) {
    private val log = logger()
    private val executorService = Executors.newSingleThreadExecutor()
    private val retryScheduler = ScheduledThreadPoolExecutor(1)
    private val queue = ConcurrentLinkedQueue<ScheduleTimeParsingTask>()
    // A WAIT row can already be queued, running, or waiting for a delayed retry.
    private val pending = ConcurrentHashMap.newKeySet<Pair<UUID, UUID>>()
    private val recoverySignal = deployment.directory.resolve("schedule-parsing.pending")
    private var recoveredActivation: FileTime? = null
    private val isRunning = AtomicBoolean(false)
    private val isShuttingDown = AtomicBoolean(false)

    private val completedTasks: Queue<LocalDateTime> = ConcurrentLinkedQueue()
    private val completedDailyTasks: Queue<LocalDateTime> = ConcurrentLinkedQueue()

    private var doTask = true

    @PostConstruct
    fun init() {
        if (geminiApiKey.isBlank() || geminiApiKey == "EMPTY") {
            log.info("AI time parsing disabled: Gemini API key is not configured")
            doTask = false
            return
        }
        log.info("AI time parsing enabled")
        if (deployment.coordinated) recoverAfterHandoff() else restorePending()
    }

    @Scheduled(fixedDelay = 5, initialDelay = 5, timeUnit = TimeUnit.SECONDS)
    fun recoverAfterHandoff() {
        if (!deployment.coordinated || !doTask || isShuttingDown.get() || !deployment.isActive()) return
        // Each promotion atomically replaces active-slot. Consume the signal before
        // querying so any later commit on the draining slot triggers another pass.
        val activation = deployment.activationTime()
        if (!Files.deleteIfExists(recoverySignal) && recoveredActivation == activation) return
        recoveredActivation = null
        restorePending()
        recoveredActivation = activation
    }

    private fun restorePending() {
        val allWaitJobs = scheduleRepository.findAllByParsingTimeStatus(WAIT)
            .filterNot { (it.id to it.parsingGeneration) in pending }
        val consentedJobs = allWaitJobs.filter { schedule ->
            val hasConsent = aiScheduleParsingConsentService.hasCurrentConsent(schedule.member.id!!)
            if (!hasConsent) {
                reclassifyAsSkipped(schedule)
            }
            hasConsent
        }
        consentedJobs.forEach { schedule -> addTask(schedule) }
        if (allWaitJobs.isNotEmpty()) {
            log.info(
                "Pending schedules restored: queued={}, skippedWithoutConsent={}",
                consentedJobs.size,
                allWaitJobs.size - consentedJobs.size,
            )
        }
    }

    private fun reclassifyAsSkipped(schedule: Schedule) {
        val updated = scheduleRepository.updateParsingStatusIfCurrent(
            id = schedule.id,
            parsingGeneration = schedule.parsingGeneration,
            expectedStatus = WAIT,
            newStatus = SKIP,
        ) == 1
        if (updated) {
            schedule.parsingTimeStatus = SKIP
        }
    }

    fun addTask(schedule: Schedule) {
        if (schedule.parsingTimeStatus != WAIT || !doTask || isShuttingDown.get()) return

        val task = ScheduleTimeParsingTask(schedule)
        if (TransactionSynchronizationManager.isSynchronizationActive() &&
            TransactionSynchronizationManager.isActualTransactionActive()
        ) {
            TransactionSynchronizationManager.registerSynchronization(object : TransactionSynchronization {
                override fun afterCommit() {
                    enqueue(task)
                }
            })
            return
        }

        enqueue(task)
    }

    private fun enqueue(task: ScheduleTimeParsingTask, retry: Boolean = false) {
        if (isShuttingDown.get()) return
        val key = task.scheduleId to task.parsingGeneration
        if (!deployment.isActive()) {
            if (retry) {
                pending.remove(key)
            } else {
                try {
                    Files.writeString(recoverySignal, "")
                } catch (e: IOException) {
                    log.error("Cannot signal pending schedule recovery after commit", e)
                }
            }
            return
        }
        if (!retry && !pending.add(key)) return
        queue.add(task)
        startWorkIfNeeded()
    }

    private fun startWorkIfNeeded() {
        if (isShuttingDown.get() || queue.isEmpty() || !isRunning.compareAndSet(false, true)) return

        try {
            executorService.execute {
                try {
                    run()
                } finally {
                    isRunning.set(false)
                    startWorkIfNeeded()
                }
            }
        } catch (e: RejectedExecutionException) {
            isRunning.set(false)
            if (!isShuttingDown.get()) throw e
        }
    }

    private fun run() {
        while (!isShuttingDown.get() && queue.isNotEmpty()) {
            while (!isShuttingDown.get() && shouldWait()) {
                log.info(
                    "Waiting for AI API rate limit: queueSize={}, rpmLimit={}, rpdLimit={}, completedInMinute={}, completedToday={}",
                    queue.size,
                    rpmLimit,
                    rpdLimit,
                    completedTasks.size,
                    completedDailyTasks.size,
                )
                TimeUnit.MINUTES.sleep(1)
            }
            if (isShuttingDown.get()) return

            val task = queue.poll() ?: continue
            var retry: Duration? = null
            try {
                val ran = deployment.runIfActive("schedule-parsing") {
                    if (worker.run(task)) {
                        recordCompletion()
                    }
                    retry = task.takePendingRetryDelay()
                }
                // The old slot may still be committing a result. Retain this task
                // until the lock is free, then the worker rechecks WAIT and generation.
                if (!ran && deployment.isActive()) retry = Duration.ofSeconds(5)
            } catch (e: Exception) {
                log.error(
                    "Unexpected schedule time parsing failure: {}",
                    auditContext(
                        mapOf(
                            "scheduleId" to task.scheduleId,
                            "parsingGeneration" to task.parsingGeneration,
                            "causeTypes" to generateSequence(e as Throwable?) { it.cause }
                                .take(5)
                                .map { it.javaClass.simpleName }
                                .toList(),
                            "stackFrames" to generateSequence(e as Throwable?) { it.cause }
                                .take(5)
                                .flatMap { cause ->
                                    cause.stackTrace.take(8).asSequence().map { frame ->
                                        "${frame.className}.${frame.methodName}:${frame.lineNumber}"
                                    }
                                }
                                .take(24)
                                .toList(),
                        )
                    ),
                )
                // Count conservatively because the failure may have happened after the external AI request.
                recordCompletion()
                if (task.canRetryAfterUnexpectedFailure()) {
                    retry = UNEXPECTED_FAILURE_RETRY_DELAY
                }
            } finally {
                val delay = retry
                if (delay == null) pending.remove(task.scheduleId to task.parsingGeneration)
                else scheduleRetry(task, delay)
            }
        }
    }

    // The same task goes back through the queue so rate limits, consent and generation checks apply again.
    private fun scheduleRetry(task: ScheduleTimeParsingTask, delay: Duration) {
        if (isShuttingDown.get()) return
        try {
            retryScheduler.schedule({ enqueue(task, retry = true) }, delay.toMillis(), TimeUnit.MILLISECONDS)
        } catch (e: RejectedExecutionException) {
            if (!isShuttingDown.get()) throw e
        }
    }

    @PreDestroy
    fun shutdown() {
        isShuttingDown.set(true)
        retryScheduler.shutdownNow()
        if (deployment.coordinated) {
            executorService.shutdown()
            if (executorService.awaitTermination(60, TimeUnit.SECONDS)) return
        }
        executorService.shutdownNow()
        if (!executorService.awaitTermination(5, TimeUnit.SECONDS)) {
            log.warn("Schedule time parsing executor did not stop within 5 seconds")
        }
    }

    private fun shouldWait(): Boolean {
        val now = LocalDateTime.now()

        completedTasks.peek()?.let {
            if (completedTasks.size >= rpmLimit && it.isAfter(now.minusMinutes(1))) {
                return true
            }
        }

        completedDailyTasks.peek()?.let {
            if (completedDailyTasks.size >= rpdLimit && it.isAfter(now.minusDays(1))) {
                return true
            }
        }

        return false
    }

    private fun recordCompletion() {
        val now = LocalDateTime.now()

        completedTasks.add(now)
        while (completedTasks.size > rpmLimit) {
            completedTasks.poll()
        }

        completedDailyTasks.add(now)
        while (completedDailyTasks.size > rpdLimit) {
            completedDailyTasks.poll()
        }
    }

    fun queueSize(): Int {
        return queue.size
    }

    companion object {
        private val UNEXPECTED_FAILURE_RETRY_DELAY = Duration.ofSeconds(10)
    }

}
