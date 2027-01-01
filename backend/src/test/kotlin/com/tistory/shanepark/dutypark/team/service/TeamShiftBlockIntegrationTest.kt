package com.tistory.shanepark.dutypark.team.service

import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.member.block.domain.entity.MemberBlock
import com.tistory.shanepark.dutypark.member.block.repository.MemberBlockRepository
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import java.time.LocalDate

class TeamShiftBlockIntegrationTest : DutyparkIntegrationTest() {

    @Autowired
    private lateinit var service: TeamService

    @Autowired
    private lateinit var memberBlockRepository: MemberBlockRepository

    private val date = LocalDate.of(2026, 12, 13)

    @Test
    fun `findBlockedEitherWayMemberIds returns counterparts in both directions only`() {
        val other = memberRepository.save(Member(name = "other", email = "shift-block-other@duty.park"))
        memberBlockRepository.save(MemberBlock(blocker = TestData.member, blocked = TestData.member2))
        memberBlockRepository.save(MemberBlock(blocker = TestData.admin, blocked = TestData.member))
        memberBlockRepository.save(MemberBlock(blocker = TestData.member2, blocked = other))

        val ids = memberBlockRepository.findBlockedEitherWayMemberIds(TestData.member.id!!)

        assertThat(ids).containsExactlyInAnyOrder(TestData.member2.id, TestData.admin.id)
    }

    @Test
    fun `member does not see a teammate they blocked in team shift`() {
        memberBlockRepository.save(MemberBlock(blocker = TestData.member, blocked = TestData.member2))

        assertThat(shiftMemberIds(TestData.member)).containsExactly(TestData.member.id)
    }

    @Test
    fun `member does not see a teammate who blocked them in team shift`() {
        memberBlockRepository.save(MemberBlock(blocker = TestData.member2, blocked = TestData.member))

        assertThat(shiftMemberIds(TestData.member)).containsExactly(TestData.member.id)
    }

    @Test
    fun `team manager still sees blocked teammates in team shift`() {
        val team = teamRepository.findById(TestData.team.id!!).orElseThrow()
        team.changeAdmin(memberRepository.findById(TestData.member.id!!).orElseThrow())
        val manager = memberRepository.save(Member(name = "manager", email = "shift-block-manager@duty.park"))
        team.addMember(manager)
        team.addManager(manager)
        memberBlockRepository.save(MemberBlock(blocker = TestData.member, blocked = TestData.member2))
        memberBlockRepository.save(MemberBlock(blocker = TestData.member2, blocked = manager))
        em.flush()
        em.clear()

        assertThat(shiftMemberIds(TestData.member))
            .containsExactlyInAnyOrder(TestData.member.id, TestData.member2.id, manager.id)
        assertThat(shiftMemberIds(manager))
            .containsExactlyInAnyOrder(TestData.member.id, TestData.member2.id, manager.id)
    }

    @Test
    fun `unblocked teammates remain visible in team shift`() {
        assertThat(shiftMemberIds(TestData.member))
            .containsExactlyInAnyOrder(TestData.member.id, TestData.member2.id)
    }

    private fun shiftMemberIds(member: Member): List<Long?> {
        return service.loadShift(loginMember(member), date).flatMap { shift -> shift.members.map { it.id } }
    }
}
