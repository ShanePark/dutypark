package com.tistory.shanepark.dutypark.admin.repository

import com.tistory.shanepark.dutypark.admin.domain.dto.AdminMemberSearch
import com.tistory.shanepark.dutypark.admin.domain.enums.AdminLoginMethod
import com.tistory.shanepark.dutypark.admin.domain.enums.AdminMemberSort
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.domain.entity.MemberSocialAccount
import com.tistory.shanepark.dutypark.team.domain.entity.Team
import jakarta.persistence.criteria.CriteriaBuilder
import jakarta.persistence.criteria.CriteriaQuery
import jakarta.persistence.criteria.Expression
import jakarta.persistence.criteria.JoinType
import jakarta.persistence.criteria.Order
import jakarta.persistence.criteria.Predicate
import jakarta.persistence.criteria.Root
import org.springframework.data.domain.Sort
import org.springframework.data.jpa.domain.Specification
import java.time.LocalDateTime

/**
 * Builds the admin member list query. The list specification also fetches the team and applies the
 * ordering, so callers must pass an unsorted pageable and use [count] for the count query.
 */
class AdminMemberSpecifications(
    private val search: AdminMemberSearch,
    private val activeSince: LocalDateTime?,
    private val joinedSince: LocalDateTime?,
) {

    fun list(): Specification<Member> = Specification { root, query, cb ->
        root.fetch<Member, Team>("team", JoinType.LEFT)
        query!!.orderBy(orders(root, cb))
        where(root, query, cb)
    }

    fun count(): Specification<Member> = Specification { root, query, cb -> where(root, query!!, cb) }

    private fun where(root: Root<Member>, query: CriteriaQuery<*>, cb: CriteriaBuilder): Predicate {
        val predicates = mutableListOf<Predicate>()

        search.q?.trim()?.takeIf { it.isNotEmpty() }?.let { keyword ->
            val pattern = "%${escapeLike(keyword.lowercase())}%"
            val matches = mutableListOf(
                cb.like(cb.lower(root.get("name")), pattern, ESCAPE),
                cb.like(cb.lower(root.get("email")), pattern, ESCAPE),
            )
            keyword.toLongOrNull()?.let { matches += cb.equal(root.get<Long>("id"), it) }
            predicates += cb.or(*matches.toTypedArray())
        }
        search.status?.let { predicates += cb.equal(root.get<Any>("status"), it) }
        search.hasTeam?.let { hasTeam ->
            val team = root.get<Team>("team")
            predicates += if (hasTeam) cb.isNotNull(team) else cb.isNull(team)
        }
        activeSince?.let { predicates += cb.greaterThanOrEqualTo(root.get("lastActiveAt"), it) }
        joinedSince?.let { predicates += cb.greaterThanOrEqualTo(root.get("createdDate"), it) }
        search.loginMethod?.let { method ->
            predicates += when (val provider = method.ssoType) {
                null -> cb.and(cb.isNotNull(root.get<String>("email")), cb.isNotNull(root.get<String>("password")))
                else -> {
                    val subquery = query.subquery(Long::class.java)
                    val account = subquery.from(MemberSocialAccount::class.java)
                    subquery.select(cb.literal(1L)).where(
                        cb.equal(account.get<Member>("member"), root),
                        cb.equal(account.get<Any>("provider"), provider),
                    )
                    cb.exists(subquery)
                }
            }
        }
        return cb.and(*predicates.toTypedArray())
    }

    private fun orders(root: Root<Member>, cb: CriteriaBuilder): List<Order> {
        val ascending = search.resolvedDirection == Sort.Direction.ASC
        fun order(expression: Expression<*>) = if (ascending) cb.asc(expression) else cb.desc(expression)
        val id = root.get<Long>("id")
        return when (search.sort) {
            AdminMemberSort.LAST_ACTIVE -> {
                val lastActiveAt = root.get<LocalDateTime>("lastActiveAt")
                val nullsLast = cb.selectCase<Int>().`when`(cb.isNull(lastActiveAt), 1).otherwise(0)
                listOf(cb.asc(nullsLast), order(lastActiveAt), cb.desc(id))
            }
            AdminMemberSort.JOINED -> listOf(order(id))
            AdminMemberSort.NAME -> listOf(order(root.get<String>("name")), cb.desc(id))
        }
    }

    private fun escapeLike(value: String): String =
        value.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")

    private companion object {
        const val ESCAPE = '\\'
    }
}
