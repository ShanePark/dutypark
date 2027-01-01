package com.tistory.shanepark.dutypark.member.repository

import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.team.domain.entity.Team
import jakarta.persistence.QueryHint
import org.springframework.data.domain.Page
import org.springframework.data.domain.Pageable
import org.springframework.data.jpa.repository.EntityGraph
import org.springframework.data.jpa.repository.JpaRepository
import org.springframework.data.jpa.repository.JpaSpecificationExecutor
import org.springframework.data.jpa.repository.Lock
import org.springframework.data.jpa.repository.Modifying
import org.springframework.data.jpa.repository.Query
import org.springframework.data.jpa.repository.QueryHints
import jakarta.persistence.LockModeType
import com.tistory.shanepark.dutypark.member.domain.enums.MemberStatus
import java.time.LocalDateTime
import java.util.*

interface MemberRepository : JpaRepository<Member, Long>, JpaSpecificationExecutor<Member> {

    /*
     * The activity columns are written with column updates instead of entity changes: Member has no
     * version column, so flushing a whole stale row here could undo a concurrent suspension.
     */
    @Modifying
    @Query("UPDATE Member m SET m.lastLoginAt = :at, m.lastActiveAt = :at WHERE m.id = :memberId")
    fun recordLogin(memberId: Long, at: LocalDateTime): Int

    /** Writes only when the stored value is older than [staleBefore], so refreshes touch the row at most hourly. */
    @Modifying
    @Query(
        """
        UPDATE Member m SET m.lastActiveAt = :at
        WHERE m.id = :memberId AND (m.lastActiveAt IS NULL OR m.lastActiveAt < :staleBefore)
        """
    )
    fun recordActivity(memberId: Long, at: LocalDateTime, staleBefore: LocalDateTime): Int

    fun countByStatus(status: MemberStatus): Long

    fun countByCreatedDateGreaterThanEqual(since: LocalDateTime): Long

    fun countByLastActiveAtGreaterThanEqual(since: LocalDateTime): Long

    @EntityGraph(attributePaths = ["team"])
    override fun findAll(): MutableList<Member>

    @EntityGraph(attributePaths = ["team"])
    fun findByEmail(email: String?): Optional<Member>

    @EntityGraph(attributePaths = ["team"])
    @Query(
        """
        SELECT m FROM Member m
        WHERE LOWER(m.name) LIKE LOWER(CONCAT('%', :escapedKeyword, '%')) ESCAPE '!'
        AND m.team IS NULL
        AND m.id NOT IN (SELECT b.blocked.id FROM MemberBlock b WHERE b.blocker.id = :memberId)
        AND m.id NOT IN (SELECT b.blocker.id FROM MemberBlock b WHERE b.blocked.id = :memberId)
        """,
        countQuery = """
        SELECT COUNT(m) FROM Member m
        WHERE LOWER(m.name) LIKE LOWER(CONCAT('%', :escapedKeyword, '%')) ESCAPE '!'
        AND m.team IS NULL
        AND m.id NOT IN (SELECT b.blocked.id FROM MemberBlock b WHERE b.blocker.id = :memberId)
        AND m.id NOT IN (SELECT b.blocker.id FROM MemberBlock b WHERE b.blocked.id = :memberId)
        """
    )
    /** [escapedKeyword] must escape `!`, `%` and `_` with `!` so they match literally. */
    fun searchMembersToInviteTeam(escapedKeyword: String, memberId: Long, pageable: Pageable): Page<Member>

    @Query("select m from Member m left join fetch m.team d  where m.id = :memberId")
    fun findMemberWithTeam(memberId: Long): Optional<Member>

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @QueryHints(QueryHint(name = "jakarta.persistence.lock.timeout", value = "5000"))
    @Query("select m from Member m where m.id = :memberId")
    fun findMemberWithTeamForUpdate(memberId: Long): Optional<Member>

    fun findMembersByTeam(team: Team): List<Member>

    @EntityGraph(attributePaths = ["team"])
    @Query(
        """
        SELECT m FROM Member m
        WHERE LOWER(m.name) LIKE LOWER(CONCAT('%', :keyword, '%'))
        AND m.id != :memberId
        AND m.id NOT IN (SELECT fr.friend.id FROM FriendRelation fr WHERE fr.member.id = :memberId)
        AND m.id NOT IN (SELECT req.toMember.id FROM FriendRequest req WHERE req.fromMember.id = :memberId AND req.status = 'PENDING')
        AND m.id NOT IN (SELECT b.blocked.id FROM MemberBlock b WHERE b.blocker.id = :memberId)
        AND m.id NOT IN (SELECT b.blocker.id FROM MemberBlock b WHERE b.blocked.id = :memberId)
        """,
        countQuery = """
        SELECT COUNT(m) FROM Member m
        WHERE LOWER(m.name) LIKE LOWER(CONCAT('%', :keyword, '%'))
        AND m.id != :memberId
        AND m.id NOT IN (SELECT fr.friend.id FROM FriendRelation fr WHERE fr.member.id = :memberId)
        AND m.id NOT IN (SELECT req.toMember.id FROM FriendRequest req WHERE req.fromMember.id = :memberId AND req.status = 'PENDING')
        AND m.id NOT IN (SELECT b.blocked.id FROM MemberBlock b WHERE b.blocker.id = :memberId)
        AND m.id NOT IN (SELECT b.blocker.id FROM MemberBlock b WHERE b.blocked.id = :memberId)
        """
    )
    fun searchPossibleFriends(keyword: String, memberId: Long, pageable: Pageable): Page<Member>
}
