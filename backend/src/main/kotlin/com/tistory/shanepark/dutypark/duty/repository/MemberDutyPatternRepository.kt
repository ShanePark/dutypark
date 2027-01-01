package com.tistory.shanepark.dutypark.duty.repository

import com.tistory.shanepark.dutypark.duty.domain.entity.MemberDutyPattern
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.team.domain.entity.Team
import org.springframework.data.jpa.repository.EntityGraph
import org.springframework.data.jpa.repository.JpaRepository
import org.springframework.data.jpa.repository.Query
import java.time.LocalDate

interface MemberDutyPatternRepository : JpaRepository<MemberDutyPattern, Long> {
    @EntityGraph(attributePaths = ["days", "days.dutyType"])
    fun findFirstByMemberAndEffectiveUntilExclusiveIsNullOrderByIdDesc(member: Member): MemberDutyPattern?

    @EntityGraph(attributePaths = ["days", "days.dutyType"])
    fun findAllByMemberOrderByEffectiveFromDescIdDesc(member: Member): List<MemberDutyPattern>

    @EntityGraph(attributePaths = ["days", "days.dutyType"])
    fun findAllByMemberInOrderByEffectiveFromDescIdDesc(members: Collection<Member>): List<MemberDutyPattern>

    fun deleteAllByTeam(team: Team)

    @Query(
        "select distinct p.member from MemberDutyPattern p where p.team = :team " +
            "and p.effectiveFrom <= :date and p.effectiveUntilExclusive > :date"
    )
    fun findMembersWithClosedPatternOn(team: Team, date: LocalDate): List<Member>
}
