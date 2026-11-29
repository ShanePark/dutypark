package com.tistory.shanepark.dutypark.report.domain.dto

import com.tistory.shanepark.dutypark.report.domain.entity.ContentReport
import com.tistory.shanepark.dutypark.report.domain.enums.ReportReason
import com.tistory.shanepark.dutypark.report.domain.enums.ReportStatus
import com.tistory.shanepark.dutypark.report.domain.enums.ReportTargetType
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import java.time.LocalDateTime

class AdminReportSummaryDtoTest {

    private val createdAt = LocalDateTime.of(2026, 11, 28, 9, 0)

    @Test
    fun `open reports count elapsed minutes up to now`() {
        val report = report()

        assertThat(AdminReportSummaryDto.elapsedMinutes(report, createdAt.plusMinutes(1530))).isEqualTo(1530)
    }

    @Test
    fun `closed reports stop counting when they were closed`() {
        val report = report().apply {
            status = ReportStatus.RESOLVED
            resolvedAt = createdAt.plusMinutes(45)
        }

        assertThat(AdminReportSummaryDto.elapsedMinutes(report, createdAt.plusDays(3))).isEqualTo(45)
        assertThat(AdminReportSummaryDto.of(report, createdAt.plusDays(3)).elapsedMinutes).isEqualTo(45)
    }

    @Test
    fun `elapsed minutes never go negative`() {
        assertThat(AdminReportSummaryDto.elapsedMinutes(report(), createdAt.minusMinutes(5))).isZero()
    }

    private fun report() = ContentReport(
        reporter = null,
        reportedMember = null,
        targetType = ReportTargetType.MEMBER,
        targetId = "1",
        reason = ReportReason.SPAM,
        contentSnapshot = "이름: 회원",
        reporterName = "신고자",
        reportedMemberName = "회원",
    ).apply { createdDate = createdAt }
}
