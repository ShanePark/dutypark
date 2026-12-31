package com.tistory.shanepark.dutypark.duty.service

import com.tistory.shanepark.dutypark.common.exceptions.ForbiddenException

import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.common.domain.dto.CalendarView
import com.tistory.shanepark.dutypark.duty.domain.dto.DutySource
import com.tistory.shanepark.dutypark.duty.domain.entity.Duty
import com.tistory.shanepark.dutypark.duty.domain.entity.DutyType
import com.tistory.shanepark.dutypark.duty.domain.entity.MemberDutyPattern
import com.tistory.shanepark.dutypark.duty.repository.DutyRepository
import com.tistory.shanepark.dutypark.duty.repository.MemberDutyPatternRepository
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.domain.enums.Visibility
import com.tistory.shanepark.dutypark.member.service.FriendService
import com.tistory.shanepark.dutypark.team.domain.entity.Team
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import org.springframework.beans.factory.annotation.Autowired
import java.time.DayOfWeek
import java.time.LocalDate

internal class DutyServiceIntegrationTest : DutyparkIntegrationTest() {

    @Autowired
    lateinit var dutyService: DutyService

    @Autowired
    lateinit var dutyRepository: DutyRepository

    @Autowired
    lateinit var friendService: FriendService

    @Autowired
    lateinit var patternRepository: MemberDutyPatternRepository

    @Test
    fun `test getDuties`() {
        val member = TestData.member
        val dutyTypes = TestData.dutyTypes
        dutyRepository.save(
            Duty(
                dutyDate = LocalDate.of(2023, 3, 31),
                dutyType = dutyTypes[0],
                member = member
            )
        )
        dutyRepository.save(
            Duty(
                dutyDate = LocalDate.of(2023, 4, 10),
                dutyType = dutyTypes[0],
                member = member
            )
        )

        val duties = dutyService.getDuties(member.id!!, 2023, 4, loginMember(member))

        assertThat(duties).hasSize(42)
        assertThat(duties[0].month).isEqualTo(3)
        assertThat(duties[0].day).isEqualTo(26)
        assertThat(duties[5].dutyType).isEqualTo(dutyTypes[0].name)
        assertThat(duties[6].day).isEqualTo(1)
        val dutyDto = duties[15]
        assertThat(dutyDto.day).isEqualTo(10)
        assertThat(dutyDto.dutyType).isEqualTo(dutyTypes[0].name)
        duties[41].let {
            assertThat(it.month).isEqualTo(5)
            assertThat(it.day).isEqualTo(6)
        }
    }

    @Test
    fun `if not friend and calendar is only open for friends and they are not in same team, then can't get duty`() {
        val member = TestData.member
        val dutyTypes = TestData.dutyTypes
        dutyRepository.save(
            Duty(
                dutyDate = LocalDate.of(2023, 3, 31),
                dutyType = dutyTypes[0],
                member = member
            )
        )
        dutyRepository.save(
            Duty(
                dutyDate = LocalDate.of(2023, 4, 10),
                dutyType = dutyTypes[0],
                member = member
            )
        )

        val member2 = TestData.member2

        member.team = TestData.team
        member2.team = TestData.team2
        memberRepository.save(member)
        memberRepository.save(member2)

        assertThrows<ForbiddenException> {
            dutyService.getDuties(member.id!!, 2023, 4, loginMember(member2))
        }
    }

    @Test
    fun `if friend and calendar is only open for friends can get duty`() {
        val target = TestData.member
        updateVisibility(target, Visibility.FRIENDS)
        val login = TestData.member2

        val dutyTypes = TestData.dutyTypes
        dutyRepository.save(
            Duty(
                dutyDate = LocalDate.of(2023, 3, 31),
                dutyType = dutyTypes[0],
                member = target
            )
        )
        dutyRepository.save(
            Duty(
                dutyDate = LocalDate.of(2023, 4, 10),
                dutyType = dutyTypes[0],
                member = target
            )
        )

        friendService.sendFriendRequest(loginMember(login), target.id!!)
        friendService.acceptFriendRequest(loginMember(target), login.id!!)

        val duties = dutyService.getDuties(target.id!!, 2023, 4, loginMember(login))

        assertThat(duties).hasSize(42)
    }

    @Test
    fun `if not my calendar and the member's calendar visibility is private can't get duty`() {
        val target = TestData.member
        target.team = TestData.team2
        val login = TestData.member2
        login.team = TestData.team

        memberRepository.save(target)
        memberRepository.save(login)
        updateVisibility(target, Visibility.PRIVATE)

        assertThrows<ForbiddenException> {
            dutyService.getDuties(target.id!!, 2023, 4, loginMember(login))
        }
    }

    @Test
    fun `even if calendar visibility is private, if they are on the same group they can see each other's duty`() {
        val target = TestData.member
        target.team = TestData.team
        val login = TestData.member2
        login.team = TestData.team

        memberRepository.save(target)
        memberRepository.save(login)
        updateVisibility(target, Visibility.PRIVATE)

        dutyService.getDuties(target.id!!, 2023, 4, loginMember(login))
    }

    @Test
    fun `member who left the team still sees recorded past duties but no invented days`() {
        val oldTeam = teamRepository.findById(TestData.team.id!!).orElseThrow()
        oldTeam.defaultDutyName = "쉬는날"
        oldTeam.defaultDutyColor = "#010203"
        val member = memberRepository.findById(TestData.member.id!!).orElseThrow()
        val dutyTypes = dutyTypeRepository.findAllById(TestData.dutyTypes.map { it.id!! }).sortedBy { it.position }
        savePastAprilPattern(member, oldTeam, dutyTypes[1])
        dutyRepository.save(Duty(LocalDate.of(2023, 4, 10), dutyTypes[0], member, teamId = oldTeam.id))
        dutyRepository.save(Duty(LocalDate.of(2023, 3, 31), null, member, teamId = oldTeam.id))
        oldTeam.removeMember(member)
        em.flush()
        em.clear()

        val duties = dutyService.getDuties(member.id!!, 2023, 4, loginMember(memberRepository.findById(member.id!!).orElseThrow()))
            .associateBy { LocalDate.of(it.year, it.month, it.day) }

        // March 31 is a manual OFF and April is fully covered by the pattern; other calendar days have no record.
        assertThat(duties.keys).hasSize(31).contains(LocalDate.of(2023, 3, 31), LocalDate.of(2023, 4, 30))
        assertThat(duties.keys).doesNotContain(LocalDate.of(2023, 3, 30), LocalDate.of(2023, 5, 1))
        assertThat(duties.getValue(LocalDate.of(2023, 4, 10)).let { it.dutyType to it.source })
            .isEqualTo("오전" to DutySource.OVERRIDE)
        assertThat(duties.getValue(LocalDate.of(2023, 4, 17)).let { it.dutyType to it.source })
            .isEqualTo("오후" to DutySource.PATTERN)
        listOf(LocalDate.of(2023, 3, 31), LocalDate.of(2023, 4, 18)).forEach { date ->
            val off = duties.getValue(date)
            assertThat(off.isOff).isTrue()
            assertThat(off.dutyType to off.dutyColor).isEqualTo("쉬는날" to "#010203")
        }
        assertThat(dutyService.getDuties(member.id!!, 2099, 1, loginMember(memberRepository.findById(member.id!!).orElseThrow())))
            .isEmpty()
    }

    @Test
    fun `teamless member's past duties stay hidden from friends`() {
        val member = memberRepository.findById(TestData.member.id!!).orElseThrow()
        dutyRepository.save(Duty(LocalDate.of(2023, 4, 10), TestData.dutyTypes[0], member, teamId = TestData.team.id))
        makeThemFriend(member, TestData.member2)
        teamRepository.findById(TestData.team.id!!).orElseThrow().removeMember(member)
        em.flush()
        em.clear()

        assertThat(dutyService.getDuties(member.id!!, 2023, 4, loginMember(TestData.member2))).isEmpty()
    }

    @Test
    fun `after a team change only the member sees duties recorded under earlier teams`() {
        val oldTeam = teamRepository.findById(TestData.team.id!!).orElseThrow()
        oldTeam.defaultDutyName = "이전팀휴무"
        val newTeam = teamRepository.findById(TestData.team2.id!!).orElseThrow()
        newTeam.defaultDutyName = "새팀휴무"
        newTeam.defaultDutyColor = "#0a0b0c"
        val member = memberRepository.findById(TestData.member.id!!).orElseThrow()
        val teammate = memberRepository.findById(TestData.member2.id!!).orElseThrow()
        val dutyTypes = dutyTypeRepository.findAllById(TestData.dutyTypes.map { it.id!! }).sortedBy { it.position }
        savePastAprilPattern(member, oldTeam, dutyTypes[1])
        dutyRepository.save(Duty(LocalDate.of(2023, 4, 10), dutyTypes[0], member, teamId = oldTeam.id))
        dutyRepository.save(Duty(LocalDate.of(2023, 4, 11), null, member, teamId = oldTeam.id))
        dutyRepository.save(Duty(LocalDate.of(2023, 4, 12), dutyTypes[2], member, teamId = null))
        dutyRepository.save(Duty(LocalDate.of(2023, 4, 20), null, member, teamId = newTeam.id))
        oldTeam.removeMember(member)
        newTeam.addMember(member)
        oldTeam.removeMember(teammate)
        newTeam.addMember(teammate)
        makeThemFriend(member, teammate)
        em.flush()
        em.clear()

        val hiddenBefore = dutyService.getDuties(member.id!!, 2023, 4, loginMember(teammate))
        val own = dutyService.getDuties(member.id!!, 2023, 4, loginMember(member)).associateBy { LocalDate.of(it.year, it.month, it.day) }
        val hiddenAfter = dutyService.getDuties(member.id!!, 2023, 4, loginMember(teammate))
        val others = dutyService.getOtherDuties(loginMember(teammate), listOf(member.id!!), 2023, 4).single().duties

        assertThat(own).hasSize(CalendarView.SIZE)
        assertThat(own.getValue(LocalDate.of(2023, 4, 10)).dutyType).isEqualTo("오전")
        assertThat(own.getValue(LocalDate.of(2023, 4, 11)).let { it.isOff to it.dutyType }).isEqualTo(true to "이전팀휴무")
        assertThat(own.getValue(LocalDate.of(2023, 4, 12)).dutyType).isEqualTo("야간")
        assertThat(own.getValue(LocalDate.of(2023, 4, 17)).dutyType).isEqualTo("오후")
        assertThat(own.getValue(LocalDate.of(2023, 4, 20)).let { it.source to it.dutyType })
            .isEqualTo(DutySource.OVERRIDE to "새팀휴무")
        listOf(hiddenBefore, hiddenAfter, others).forEach { duties ->
            assertThat(duties).hasSize(CalendarView.SIZE)
            assertThat(duties).allMatch { it.isOff && it.dutyTypeId == null && it.dutyType == "새팀휴무" }
            assertThat(duties.filter { it.source != DutySource.DEFAULT_OFF }.map { it.day }).containsExactly(20)
        }
    }

    private fun savePastAprilPattern(member: Member, team: Team, mondayType: DutyType) {
        val pattern = MemberDutyPattern(member, team, mapOf(DayOfWeek.MONDAY to mondayType), false, LocalDate.of(2023, 4, 1))
        pattern.closeAt(LocalDate.of(2023, 5, 1))
        patternRepository.save(pattern)
    }

}
