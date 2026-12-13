package com.tistory.shanepark.dutypark.duty.service

import com.tistory.shanepark.dutypark.common.domain.dto.CalendarView
import com.tistory.shanepark.dutypark.duty.domain.dto.DutyPatternUpdateDto
import com.tistory.shanepark.dutypark.duty.repository.DutyRepository
import com.tistory.shanepark.dutypark.duty.repository.DutyTypeRepository
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.repository.MemberRepository
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import com.tistory.shanepark.dutypark.team.domain.entity.Team
import com.tistory.shanepark.dutypark.team.repository.TeamRepository
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.mockito.kotlin.any
import org.mockito.kotlin.doAnswer
import org.mockito.kotlin.whenever
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.TestPropertySource
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean
import org.springframework.transaction.support.TransactionTemplate
import java.time.Clock
import java.time.DayOfWeek.MONDAY
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Runs on a connection pool defaulting to REPEATABLE READ, like MySQL/InnoDB, to show that a lookup
 * which resolved the month before a concurrent lookup committed still sees those rows after the lock.
 */
@SpringBootTest
@TestPropertySource(
    properties = [
        "spring.datasource.url=jdbc:h2:mem:duty-lookup-isolation",
        "spring.datasource.hikari.transaction-isolation=TRANSACTION_REPEATABLE_READ",
    ]
)
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
class DutyLookupIsolationIntegrationTest {
    @Autowired lateinit var dutyService: DutyService
    @Autowired lateinit var dutyPatternService: DutyPatternService
    @Autowired lateinit var dutyRepository: DutyRepository
    @Autowired lateinit var dutyTypeRepository: DutyTypeRepository
    @Autowired lateinit var memberRepository: MemberRepository
    @Autowired lateinit var teamRepository: TeamRepository
    @Autowired lateinit var transactionTemplate: TransactionTemplate
    @Autowired lateinit var clock: Clock

    @MockitoSpyBean
    lateinit var dutyResolver: DutyResolver

    @Test
    fun `lookup that resolved before a concurrent lookup committed does not materialize the month again`() {
        assertPausedLookupDoesNotDuplicate { memberId, month, loginMember ->
            dutyService.getDuties(memberId, month.year, month.monthValue, loginMember)
        }
    }

    @Test
    fun `comparison lookup that resolved before a concurrent lookup committed does not materialize the month again`() {
        assertPausedLookupDoesNotDuplicate { memberId, month, loginMember ->
            dutyService.getOtherDuties(loginMember, listOf(memberId), month.year, month.monthValue)
        }
    }

    private fun assertPausedLookupDoesNotDuplicate(pausedLookup: (Long, YearMonth, LoginMember) -> Unit) {
        val memberId = transactionTemplate.execute {
            val team = teamRepository.save(Team("iso-${System.nanoTime().toString().takeLast(12)}"))
            dutyTypeRepository.saveAndFlush(team.addDutyType("근무", "#123456"))
            val member = Member("격리수준")
            team.addMember(member)
            requireNotNull(memberRepository.saveAndFlush(member).id)
        }
        dutyPatternService.updateMine(memberId, DutyPatternUpdateDto(setOf(MONDAY), false))
        val month = firstCalendarMonthFullyCoveredByPattern()
        val loginMember = LoginMember(memberId, name = "격리수준")

        val previewResolved = CountDownLatch(1)
        val release = CountDownLatch(1)
        var pausedOnce = false
        doAnswer { invocation ->
            val resolved = invocation.callRealMethod()
            if (Thread.currentThread().name == PAUSED_THREAD && !pausedOnce) {
                pausedOnce = true
                previewResolved.countDown()
                release.await(10, TimeUnit.SECONDS)
            }
            resolved
        }.whenever(dutyResolver).resolve(any<Member>(), any<Collection<LocalDate>>())

        val executor = Executors.newSingleThreadExecutor { Thread(it, PAUSED_THREAD) }
        try {
            val paused = executor.submit { pausedLookup(memberId, month, loginMember) }
            assertThat(previewResolved.await(10, TimeUnit.SECONDS)).isTrue()

            dutyService.getDuties(memberId, month.year, month.monthValue, loginMember)
            release.countDown()
            paused.get(15, TimeUnit.SECONDS)
        } finally {
            release.countDown()
            executor.shutdownNow()
            executor.awaitTermination(5, TimeUnit.SECONDS)
        }

        transactionTemplate.execute {
            val member = memberRepository.findById(memberId).orElseThrow()
            val view = CalendarView(month.year, month.monthValue)
            val duties = dutyRepository.findAllByMemberAndDutyDateBetween(member, view.startDate, view.endDate)
            assertThat(duties.map { it.dutyDate }).doesNotHaveDuplicates().hasSize(CalendarView.SIZE)
        }
    }

    private fun firstCalendarMonthFullyCoveredByPattern(): YearMonth {
        val effectiveFrom = LocalDate.now(clock.withZone(ZoneId.of("Asia/Seoul")))
        return generateSequence(YearMonth.from(effectiveFrom).plusMonths(1)) { it.plusMonths(1) }
            .first { month -> !CalendarView(month.year, month.monthValue).startDate.isBefore(effectiveFrom) }
    }

    companion object {
        private const val PAUSED_THREAD = "paused-duty-lookup"
    }
}
