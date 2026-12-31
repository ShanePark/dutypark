package com.tistory.shanepark.dutypark.common.scheduling

import com.tistory.shanepark.dutypark.common.config.logger
import org.aopalliance.intercept.MethodInterceptor
import org.springframework.aop.support.StaticMethodMatcherPointcutAdvisor
import org.springframework.beans.factory.annotation.Value
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty
import org.springframework.core.Ordered
import org.springframework.scheduling.annotation.Scheduled
import org.springframework.stereotype.Component
import java.io.IOException
import java.lang.reflect.Method
import java.nio.channels.FileChannel
import java.nio.channels.OverlappingFileLockException
import java.nio.file.Files
import java.nio.file.NoSuchFileException
import java.nio.file.Path
import java.nio.file.StandardOpenOption.CREATE
import java.nio.file.StandardOpenOption.WRITE
import java.nio.file.attribute.FileTime

@Component
class DeploymentSlot(
    @param:Value("\${dutypark.deployment.slot:}") private val slot: String,
    @param:Value("\${dutypark.deployment.directory:/dutypark/coordination}") val directory: Path,
) {
    private val log = logger()
    private val marker = directory.resolve("active-slot")
    val coordinated = slot.isNotEmpty()

    init {
        if (coordinated) {
            require(slot == "blue" || slot == "green") { "Invalid deployment slot" }
            require(Files.isDirectory(directory) && Files.isWritable(directory)) {
                "Deployment coordination directory must be writable"
            }
        }
    }

    fun isActive(): Boolean {
        if (!coordinated) return true
        return try {
            Files.readString(marker).trim() == slot
        } catch (_: NoSuchFileException) {
            false
        } catch (e: IOException) {
            log.warn("Cannot read deployment slot, pausing background work", e)
            false
        }
    }

    fun activationTime(): FileTime = Files.getLastModifiedTime(marker)

    // The marker can change while an old worker is still running. Keep each job's lock
    // on a separate, stable inode in the shared host directory, never on the marker.
    fun runIfActive(job: String, action: () -> Unit): Boolean {
        if (!coordinated) {
            action()
            return true
        }
        if (!isActive()) return false
        FileChannel.open(directory.resolve("$job.lock"), CREATE, WRITE).use { channel ->
            val lock = try {
                channel.tryLock()
            } catch (_: OverlappingFileLockException) {
                null
            }
            if (lock == null) return false
            lock.use {
                if (!isActive()) return false
                action()
                return true
            }
        }
    }
}

@Component
@ConditionalOnProperty("dutypark.deployment.slot")
class ActiveSlotScheduledJobs(slot: DeploymentSlot) : StaticMethodMatcherPointcutAdvisor(
    MethodInterceptor { invocation ->
        val method = invocation.method
        slot.runIfActive("${method.declaringClass.simpleName}.${method.name}") { invocation.proceed() }
        null
    }
) {
    init {
        // Hold the lock until any @Transactional advice has committed.
        order = Ordered.HIGHEST_PRECEDENCE
    }

    override fun matches(method: Method, targetClass: Class<*>) =
        method.isAnnotationPresent(Scheduled::class.java)
}
