package com.tistory.shanepark.dutypark.member.service

import com.tistory.shanepark.dutypark.DutyparkIntegrationTest
import com.tistory.shanepark.dutypark.member.block.service.BlockService
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import org.assertj.core.api.Assertions.assertThat
import org.hibernate.SessionFactory
import org.hibernate.stat.Statistics
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.data.domain.PageRequest
import org.springframework.data.domain.Sort

class MemberServiceIntegrationTest : DutyparkIntegrationTest() {

    @Autowired
    lateinit var blockService: BlockService

    @Autowired
    lateinit var sessionFactory: SessionFactory

    @Test
    fun `Search member with sorting and filtering`() {
        val viewer = TestData.member
        // Given - create members without team assignment
        val member1 = memberRepository.save(Member("xshane", "xshane_email", "pass"))
        val member2 = memberRepository.save(Member("xjenny", "xjenny_email", "pass"))
        val member3 = memberRepository.save(Member("xjohn", "xjohn_email", "pass"))
        val member4 = memberRepository.save(Member("xjane", "xjane_email", "pass"))
        val member5 = memberRepository.save(Member("xjames", "xjames_email", "pass"))

        val sort = Sort.by("name").ascending()
        val page = PageRequest.of(0, 10, sort)

        // Then - verify search with 'xj' prefix (unique to our test data)
        val searchXj = memberService.searchMembersToInviteTeam(page, "xj", viewer.id!!)
        assertThat(searchXj.content).hasSize(4)
        assertThat(searchXj.content).isSortedAccordingTo { o1, o2 -> o1.name.compareTo(o2.name) }
        assertThat(searchXj.content).allSatisfy {
            assertThat(it.teamId).isNull()
        }

        // verify exact match
        val searchXjohn = memberService.searchMembersToInviteTeam(page, "xjohn", viewer.id!!)
        assertThat(searchXjohn.content.map { it.id }).containsExactly(member3.id)

        // verify partial match
        val searchHan = memberService.searchMembersToInviteTeam(page, "han", viewer.id!!)
        assertThat(searchHan.content.map { it.id }).containsExactly(member1.id)
    }

    @Test
    fun `invite candidate search must not include members I blocked`() {
        val viewer = TestData.member
        val target = memberRepository.save(Member("xblocked", "xblocked_email", "pass"))
        memberRepository.save(Member("xvisible", "xvisible_email", "pass"))
        blockService.block(viewer.id!!, target.id!!)
        em.flush()
        em.clear()

        val result = search(PageRequest.of(0, 10), "xblocked", viewer.id!!)

        assertThat(result.content).noneMatch { it.id == target.id }
        assertThat(result.totalElements).isEqualTo(0)
    }

    @Test
    fun `invite candidate search must not include members who blocked me`() {
        val viewer = TestData.member
        val target = memberRepository.save(Member("xblocker", "xblocker_email", "pass"))
        blockService.block(target.id!!, viewer.id!!)
        em.flush()
        em.clear()

        val result = search(PageRequest.of(0, 10), "xblocker", viewer.id!!)

        assertThat(result.content).noneMatch { it.id == target.id }
        assertThat(result.totalElements).isEqualTo(0)
    }

    @Test
    fun `invite candidate search count query excludes blocked members`() {
        val viewer = TestData.member
        val blocked = memberRepository.save(Member("xpage1", "xpage1_email", "pass"))
        val visible = memberRepository.save(Member("xpage2", "xpage2_email", "pass"))
        blockService.block(viewer.id!!, blocked.id!!)
        em.flush()
        em.clear()

        // Page size 1 forces a separate count query, so the totals reveal any unfiltered rows.
        val result = search(PageRequest.of(0, 1, Sort.by("name").ascending()), "xpage", viewer.id!!)

        assertThat(result.totalElements).isEqualTo(1)
        assertThat(result.totalPages).isEqualTo(1)
        assertThat(result.content.map { it.id }).containsExactly(visible.id)
    }

    @Test
    fun `invite candidate search requires at least two characters after trimming`() {
        val viewer = TestData.member
        memberRepository.save(Member("x", "xsingle_email", "pass"))
        memberRepository.save(Member("가", "hangul_single_email", "pass"))
        memberRepository.save(Member("😀", "emoji_email", "pass"))
        val page = PageRequest.of(0, 10)

        listOf("", "   ", " x ", "가", "😀").forEach { keyword ->
            val result = search(page, keyword, viewer.id!!)
            assertThat(result.content).describedAs("keyword '%s'", keyword).isEmpty()
            assertThat(result.totalElements).isZero()
        }
    }

    @Test
    fun `invite candidate search trims the keyword`() {
        val viewer = TestData.member
        val target = memberRepository.save(Member("xtrimmed", "xtrimmed_email", "pass"))

        val result = search(PageRequest.of(0, 10), "  xtrim  ", viewer.id!!)

        assertThat(result.content.map { it.id }).containsExactly(target.id)
    }

    @Test
    fun `invite candidate search matches wildcard characters literally`() {
        val viewer = TestData.member
        val percent = memberRepository.save(Member("q%pct", "q_pct_email", "pass"))
        val underscore = memberRepository.save(Member("q_und", "q_und_email", "pass"))
        val bang = memberRepository.save(Member("q!bang", "q_bang_email", "pass"))
        memberRepository.save(Member("qaund", "qaund_email", "pass"))
        memberRepository.save(Member("qzzpct", "qzzpct_email", "pass"))
        val page = PageRequest.of(0, 10)

        assertThat(search(page, "%%", viewer.id!!).content).isEmpty()
        assertThat(search(page, "__", viewer.id!!).content).isEmpty()
        assertThat(search(page, "q%", viewer.id!!).content.map { it.id }).containsExactly(percent.id)
        assertThat(search(page, "q_", viewer.id!!).content.map { it.id }).containsExactly(underscore.id)
        assertThat(search(page, "q!", viewer.id!!).content.map { it.id }).containsExactly(bang.id)
    }

    @Test
    fun `invite candidate search matches names only, not emails`() {
        val viewer = TestData.member
        memberRepository.save(Member("xnamed", "zzemailonly@duty.park", "pass"))

        val result = search(PageRequest.of(0, 10), "zzemailonly", viewer.id!!)

        assertThat(result.content).isEmpty()
    }

    @Test
    fun `invite candidate search excludes members of the same team`() {
        val viewer = TestData.member
        val teammate = Member("xteammate", "xteammate_email", "pass")
        teamRepository.findById(TestData.team.id!!).orElseThrow().addMember(teammate)
        memberRepository.save(teammate)
        val outsider = memberRepository.save(Member("xteamless", "xteamless_email", "pass"))
        em.flush()
        em.clear()

        val result = search(PageRequest.of(0, 10), "xteam", viewer.id!!)

        assertThat(result.content.map { it.id }).containsExactly(outsider.id)
    }

    @Test
    fun `managed members load with their teams without a query per member`() {
        val manager = TestData.member
        val managedMembers = createMembersAcrossTeams("xmanaged")
        managedMembers.forEach { makeManagerRelation(manager = manager, managed = it) }
        em.flush()
        em.clear()

        val statistics = startCountingStatements()
        val result = memberService.findManagedMembers(loginMember(manager))

        assertThat(result.map { it.id to it.team }).containsExactlyInAnyOrderElementsOf(
            managedMembers.map { it.id to it.team?.name }
        )
        assertThat(statistics.prepareStatementCount)
            .describedAs("manager lookup + one managed-relation query with members and teams")
            .isLessThanOrEqualTo(2)
    }

    @Test
    fun `managers load with their teams without a query per manager`() {
        val managed = TestData.member
        val managers = createMembersAcrossTeams("xmanager")
        managers.forEach { makeManagerRelation(manager = it, managed = managed) }
        em.flush()
        em.clear()

        val statistics = startCountingStatements()
        val result = memberService.findAllManagers(loginMember(managed))

        assertThat(result.map { it.id to it.team }).containsExactlyInAnyOrderElementsOf(
            managers.map { it.id to it.team?.name }
        )
        assertThat(statistics.prepareStatementCount)
            .describedAs("member lookup + one manager-relation query with members and teams")
            .isLessThanOrEqualTo(2)
    }

    @Test
    fun `my info loads the member together with the team`() {
        val member = TestData.member

        val statistics = startCountingStatements()
        val result = memberService.findById(member.id!!)

        assertThat(result.team).isEqualTo(TestData.team.name)
        assertThat(statistics.prepareStatementCount)
            .describedAs("member with team + social accounts")
            .isLessThanOrEqualTo(2)
    }

    private fun createMembersAcrossTeams(prefix: String): List<Member> {
        val teams = listOf(TestData.team, TestData.team2, TestData.team, TestData.team2, null)
        return teams.mapIndexed { index, team ->
            val member = Member("$prefix$index", "$prefix${index}_email", "pass")
            team?.let { teamRepository.findById(it.id!!).orElseThrow().addMember(member) }
            memberRepository.save(member)
        }
    }

    private fun startCountingStatements(): Statistics {
        val statistics = sessionFactory.statistics
        statistics.isStatisticsEnabled = true
        statistics.clear()
        return statistics
    }

    private fun search(page: PageRequest, name: String, viewerId: Long) =
        memberService.searchMembersToInviteTeam(page, name, viewerId)
}
