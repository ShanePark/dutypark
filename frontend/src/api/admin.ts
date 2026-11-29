import { adminApiClient as adminClient } from './client'
import type {
  PageResponse,
  SimpleTeam,
  TeamCreateDto,
  TeamDto,
  TeamNameCheckResult,
} from '@/types'
import type {
  AdminInquiryDto,
  AdminReportDetailDto,
  AdminReportSummaryDto,
  ChangeReportDecisionRequest,
  DismissReportRequest,
  InquiryStatusFilter,
  ReportStatusFilter,
  ResolveReportRequest,
  UpdateInquiryStatusRequest,
} from '@/types/adminModeration'

/** Also the base of `adminClient`; used for URLs loaded outside axios. */
const ADMIN_API_BASE = '/admin/api'

/**
 * Admin API Client
 */
export const adminApi = {
  // ========== Team Management ==========

  /**
   * Get all teams with pagination
   */
  getTeams(keyword: string = '', page: number = 0, size: number = 10) {
    return adminClient.get<PageResponse<SimpleTeam>>('/teams', {
      params: { keyword, page, size },
    })
  },

  /**
   * Create a new team
   */
  createTeam(dto: TeamCreateDto) {
    return adminClient.post<TeamDto>('/teams', dto)
  },

  /**
   * Check team name availability
   */
  checkTeamName(name: string) {
    return adminClient.post<TeamNameCheckResult>('/teams/check', { name })
  },

  /**
   * Delete a team
   */
  deleteTeam(teamId: number) {
    return adminClient.delete(`/teams/${teamId}`)
  },

  // ========== Report Management ==========

  /**
   * Get content reports with pagination. `ALL` drops the status filter. The server orders
   * every open report oldest first, then the closed ones newest first.
   */
  getReports(
    status: ReportStatusFilter = 'OPEN',
    page: number = 0,
    size: number = 10,
    reportedMemberId: number | null = null,
  ) {
    return adminClient.get<PageResponse<AdminReportSummaryDto>>('/reports', {
      params: {
        status: status === 'ALL' ? undefined : status,
        page,
        size,
        ...(reportedMemberId == null ? {} : { reportedMemberId }),
      },
    })
  },

  /**
   * Get a single report with its snapshot, same-target reports and history
   */
  getReport(reportId: string) {
    return adminClient.get<AdminReportDetailDto>(`/reports/${reportId}`)
  },

  /**
   * 조치 후 종결: run the actions and close the report (and, by default, the other open
   * reports on the same target) in one transaction.
   */
  resolveReport(reportId: string, request: ResolveReportRequest) {
    return adminClient.post<AdminReportDetailDto>(`/reports/${reportId}/resolve`, request)
  },

  /**
   * 조치 없이 종결
   */
  dismissReport(reportId: string, request: DismissReportRequest) {
    return adminClient.post<AdminReportDetailDto>(`/reports/${reportId}/dismiss`, request)
  },

  /**
   * 결정 변경 on a closed report. Records history only; nothing already done is undone.
   */
  changeReportDecision(reportId: string, request: ChangeReportDecisionRequest) {
    return adminClient.post<AdminReportDetailDto>(`/reports/${reportId}/decision`, request)
  },

  /**
   * Save only the internal memo. A blank memo clears it.
   */
  updateReportMemo(reportId: string, memo: string) {
    return adminClient.patch<AdminReportDetailDto>(`/reports/${reportId}/memo`, { memo })
  },

  /**
   * The profile photo copied when the report was created. Not cacheable; fetch it with credentials.
   */
  reportSnapshotPhotoUrl(reportId: string) {
    return `${ADMIN_API_BASE}/reports/${reportId}/snapshot-photo`
  },

  // ========== Inquiry Management ==========

  /**
   * Get inquiries with pagination. `ALL` drops the status filter.
   */
  getInquiries(status: InquiryStatusFilter = 'OPEN', page: number = 0, size: number = 10) {
    return adminClient.get<PageResponse<AdminInquiryDto>>('/inquiries', {
      params: { status: status === 'ALL' ? undefined : status, page, size },
    })
  },

  /**
   * Get a single inquiry
   */
  getInquiry(inquiryId: string) {
    return adminClient.get<AdminInquiryDto>(`/inquiries/${inquiryId}`)
  },

  /**
   * Change an inquiry status, optionally recording an admin memo.
   * An omitted memo keeps the one already recorded; an empty memo clears it.
   */
  updateInquiryStatus(inquiryId: string, request: UpdateInquiryStatusRequest) {
    return adminClient.patch<AdminInquiryDto>(`/inquiries/${inquiryId}/status`, request)
  },
}

export default adminApi
