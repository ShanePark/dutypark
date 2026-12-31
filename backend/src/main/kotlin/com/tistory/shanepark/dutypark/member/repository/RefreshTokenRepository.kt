package com.tistory.shanepark.dutypark.member.repository

import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.security.domain.entity.RefreshToken
import org.springframework.data.domain.Page
import org.springframework.data.domain.Pageable
import org.springframework.data.jpa.repository.EntityGraph
import org.springframework.data.jpa.repository.JpaRepository
import org.springframework.data.jpa.repository.Query
import java.time.LocalDateTime

interface RefreshTokenRepository : JpaRepository<RefreshToken, Long> {

    @EntityGraph(attributePaths = ["member", "member.team"])
    fun findByToken(token: String): RefreshToken?

    @Query("select r from RefreshToken r join fetch r.member order by r.lastUsed desc")
    fun findAllWithMemberOrderByLastUsedDesc(): List<RefreshToken>

    @EntityGraph(attributePaths = ["member"])
    fun findAllByMemberIdOrderByLastUsedDesc(id: Long): List<RefreshToken>

    fun findAllByMember(member: Member): List<RefreshToken>

    fun findAllByValidUntilIsBefore(now: LocalDateTime): List<RefreshToken>

    fun findAllByMemberIdIn(memberIds: List<Long>): List<RefreshToken>

    fun findAllByMemberIdAndPushEndpointIsNotNullAndValidUntilAfter(memberId: Long, now: LocalDateTime): List<RefreshToken>

    fun findByPushEndpoint(pushEndpoint: String): RefreshToken?

    @EntityGraph(attributePaths = ["member"])
    @Query(
        value = """
            select r from RefreshToken r
            where r.member.id = :memberId and r.validUntil > :now
            order by r.lastUsed desc nulls last, r.id desc
        """,
        countQuery = "select count(r) from RefreshToken r where r.member.id = :memberId and r.validUntil > :now",
    )
    fun findValidByMemberId(memberId: Long, now: LocalDateTime, pageable: Pageable): Page<RefreshToken>

    @Query(
        """
            select r.member.id as memberId, count(r) as sessionCount from RefreshToken r
            where r.member.id in :memberIds and r.validUntil > :now
            group by r.member.id
        """
    )
    fun countValidByMemberIds(memberIds: Collection<Long>, now: LocalDateTime): List<MemberSessionCount>

    fun findByIdAndMemberId(id: Long, memberId: Long): RefreshToken?

    fun existsByIdAndMemberIdAndValidUntilAfter(id: Long, memberId: Long, now: LocalDateTime): Boolean

}

interface MemberSessionCount {
    val memberId: Long
    val sessionCount: Long
}
