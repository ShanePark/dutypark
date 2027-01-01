package com.tistory.shanepark.dutypark.team.service

import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.duty.domain.entity.Duty
import com.tistory.shanepark.dutypark.duty.domain.entity.DutyType
import com.tistory.shanepark.dutypark.duty.domain.entity.MemberDutyPattern
import com.tistory.shanepark.dutypark.duty.repository.DutyRepository
import com.tistory.shanepark.dutypark.duty.repository.MemberDutyPatternRepository
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.team.domain.entity.Team
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.ZoneId

class TeamShiftHistoryIntegrationTest : DutyparkIntegrationTest() {

    @Autowired
    private lateinit var service: TeamService

    @Autowired
    private lateinit var dutyRepository: DutyRepository

    @Autowired
    private lateinit var patternRepository: MemberDutyPatternRepository

    private val today = LocalDate.now(ZoneId.of("Asia/Seoul"))
    private val pastDate = today.minusDays(10)

    private lateinit var manager: Member
    private lateinit var leaver: Member

    @BeforeEach
    fun setUpManagerAndLeaver() {
        val team = team()
        manager = memberRepository.findById(TestData.member.id!!).orElseThrow()
        team.addManager(manager)
        leaver = memberRepository.save(Member(name = "leaver", email = "shift-history-leaver@duty.park"))
        team.addMember(leaver)
        em.flush()
    }

    @Test
    fun `manager sees a former member's stored past duty for that date`() {
        dutyRepository.save(Duty(pastDate, morning(), leaver, teamId = TestData.team.id))
        leave(leaver)

        val shifts = shiftMembers(manager, pastDate)

        assertThat(shifts[morning().id]).contains(leaver.id)
    }

    @Test
    fun `manager sees a former member's stored past OFF record in the OFF group`() {
        dutyRepository.save(Duty(pastDate, null, leaver, teamId = TestData.team.id))
        leave(leaver)

        val shifts = shiftMembers(manager, pastDate)

        assertThat(shifts[null]).contains(leaver.id)
    }

    @Test
    fun `manager sees a former member's closed pattern duty without persisted entries`() {
        val pattern = MemberDutyPattern(
            member = leaver,
            team = team(),
            dayTypes = DayOfWeek.entries.associateWith { morning() },
            holidayOff = false,
            effectiveFrom = pastDate.minusDays(5),
        )
        pattern.closeAt(today.minusDays(3))
        patternRepository.save(pattern)
        leave(leaver)

        assertThat(shiftMembers(manager, pastDate)[morning().id]).contains(leaver.id)
        assertThat(allMemberIds(manager, today.minusDays(2))).doesNotContain(leaver.id)
        assertThat(allMemberIds(manager, pastDate.minusDays(6))).doesNotContain(leaver.id)
    }

    @Test
    fun `former member without evidence for the date is not fabricated`() {
        dutyRepository.save(Duty(pastDate, morning(), leaver, teamId = TestData.team.id))
        leave(leaver)

        assertThat(allMemberIds(manager, pastDate.minusDays(1))).doesNotContain(leaver.id)
    }

    @Test
    fun `ordinary team member does not see former member history`() {
        dutyRepository.save(Duty(pastDate, morning(), leaver, teamId = TestData.team.id))
        leave(leaver)

        assertThat(allMemberIds(TestData.member2, pastDate)).doesNotContain(leaver.id)
    }

    @Test
    fun `former member history is not shown for today or future dates`() {
        dutyRepository.save(Duty(today, morning(), leaver, teamId = TestData.team.id))
        leave(leaver)

        assertThat(allMemberIds(manager, today)).doesNotContain(leaver.id)
    }

    @Test
    fun `former team history is not mixed into the member's new team even for its manager`() {
        dutyRepository.save(Duty(pastDate, morning(), leaver, teamId = TestData.team.id))
        leave(leaver)
        val newTeam = teamRepository.findById(TestData.team2.id!!).orElseThrow()
        val newTeamType = dutyTypeRepository.save(DutyType("new", 0, newTeam, "#ffb3ba"))
        newTeam.addMember(memberRepository.findById(leaver.id!!).orElseThrow())
        val newManager = memberRepository.save(Member(name = "newManager", email = "shift-history-new@duty.park"))
        newTeam.addMember(newManager)
        newTeam.addManager(newManager)
        em.flush()

        val newTeamShifts = shiftMembers(newManager, pastDate)

        assertThat(newTeamShifts.keys).doesNotContain(morning().id)
        assertThat(newTeamShifts[newTeamType.id]).doesNotContain(leaver.id)
        assertThat(newTeamShifts[null]).contains(leaver.id)
        assertThat(shiftMembers(leaver, pastDate)[null]).contains(leaver.id)
        assertThat(shiftMembers(manager, pastDate)[morning().id]).contains(leaver.id)
    }

    @Test
    fun `former team manager does not see the member's records from their new team`() {
        leave(leaver)
        val newTeam = teamRepository.findById(TestData.team2.id!!).orElseThrow()
        newTeam.addMember(memberRepository.findById(leaver.id!!).orElseThrow())
        dutyRepository.save(Duty(pastDate, null, leaver, teamId = newTeam.id))
        em.flush()

        assertThat(allMemberIds(manager, pastDate)).doesNotContain(leaver.id)
    }

    @Test
    fun `current member without duty stays in OFF`() {
        assertThat(shiftMembers(manager, pastDate)[null]).contains(TestData.member2.id)
    }

    private fun team(): Team = teamRepository.findById(TestData.team.id!!).orElseThrow()

    private fun morning(): DutyType = TestData.dutyTypes.first()

    private fun leave(member: Member) {
        team().removeMember(member)
        em.flush()
        em.clear()
    }

    private fun shiftMembers(member: Member, date: LocalDate): Map<Long?, List<Long?>> {
        val login = loginMember(memberRepository.findById(member.id!!).orElseThrow())
        return service.loadShift(login, date).associate { shift -> shift.dutyType.id to shift.members.map { it.id } }
    }

    private fun allMemberIds(member: Member, date: LocalDate): List<Long?> = shiftMembers(member, date).values.flatten()
}
