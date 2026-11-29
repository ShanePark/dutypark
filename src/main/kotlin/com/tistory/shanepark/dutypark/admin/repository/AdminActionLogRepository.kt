package com.tistory.shanepark.dutypark.admin.repository

import com.tistory.shanepark.dutypark.admin.domain.entity.AdminActionLog
import org.springframework.data.domain.Page
import org.springframework.data.domain.Pageable
import org.springframework.data.jpa.repository.EntityGraph
import org.springframework.data.jpa.repository.JpaRepository
import java.util.UUID

interface AdminActionLogRepository : JpaRepository<AdminActionLog, Long> {

    @EntityGraph(attributePaths = ["actor", "targetMember"])
    fun findAllByTargetMemberIdOrderByCreatedAtDescIdDesc(targetMemberId: Long, pageable: Pageable): Page<AdminActionLog>

    @EntityGraph(attributePaths = ["actor", "targetMember"])
    fun findAllByReportIdOrderByCreatedAtAscIdAsc(reportId: UUID): List<AdminActionLog>
}
