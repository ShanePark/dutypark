import type { LocationQuery } from 'vue-router'
import type { ReportStatusFilter } from '@/types/adminModeration'

export function createLatestRequestTracker() {
  let latestRequestId = 0

  return {
    start(): number {
      latestRequestId += 1
      return latestRequestId
    },
    isLatest(requestId: number): boolean {
      return requestId === latestRequestId
    },
  }
}

export function lastValidPage(requestedPage: number, totalPages: number): number {
  return Math.min(requestedPage, Math.max(totalPages - 1, 0))
}

const REPORT_STATUS_FILTERS: readonly ReportStatusFilter[] = ['OPEN', 'RESOLVED', 'DISMISSED', 'CANCELED', 'ALL']

export interface ReportListState {
  status: ReportStatusFilter
  /** 0-based, like the API; the URL shows it 1-based. */
  page: number
  reportedMemberId: number | null
}

type QueryValue = LocationQuery[string] | undefined

function firstValue(value: QueryValue): string | null {
  const first = Array.isArray(value) ? value[0] : value
  return typeof first === 'string' ? first : null
}

function positiveInteger(value: QueryValue): number | null {
  const text = firstValue(value)
  if (!text || !/^\d+$/.test(text)) return null
  const parsed = Number(text)
  return parsed > 0 ? parsed : null
}

// A member filter comes from member management, which asks for every report on that member.
function defaultReportStatus(reportedMemberId: number | null): ReportStatusFilter {
  return reportedMemberId == null ? 'OPEN' : 'ALL'
}

export function parseReportListQuery(query: LocationQuery): ReportListState {
  const reportedMemberId = positiveInteger(query.reportedMemberId)
  const status = firstValue(query.status)
  const page = positiveInteger(query.page)
  return {
    status: REPORT_STATUS_FILTERS.find((value) => value === status) ?? defaultReportStatus(reportedMemberId),
    page: page == null ? 0 : page - 1,
    reportedMemberId,
  }
}

export function reportListQuery(state: ReportListState): Record<string, string> {
  const query: Record<string, string> = {}
  if (state.status !== defaultReportStatus(state.reportedMemberId)) query.status = state.status
  if (state.page > 0) query.page = String(state.page + 1)
  if (state.reportedMemberId != null) query.reportedMemberId = String(state.reportedMemberId)
  return query
}
