import { extractApiError } from '@/utils/resolveApiError'
import type {
  AdminReportDetailDto,
  ChangeReportDecisionRequest,
  DismissReportRequest,
  ReportAction,
  ReportDismissReason,
  ReportResolutionStatus,
  ReportStatus,
  ResolveReportRequest,
} from '@/types/adminModeration'

export const REPORT_MEMO_MAX_LENGTH = 1000
export const DECISION_REASON_MAX_LENGTH = 500
/** The reporter is promised a review within 24 hours. */
export const REPORT_OVERDUE_MINUTES = 24 * 60

export type ReportActionDisabledReason = 'targetGone' | 'noPhoto' | 'alreadySuspended' | 'deletionPending'

export interface ReportActionOption {
  action: ReportAction
  destructive: boolean
  disabledReason: ReportActionDisabledReason | null
}

type ReportActionTarget = Pick<AdminReportDetailDto, 'targetType' | 'targetExists' | 'reportedMember'>

/** The actions that fit this report, record-only first and the destructive ones after it. */
export function reportActionOptions(report: ReportActionTarget): ReportActionOption[] {
  const member = report.reportedMember
  const options: ReportActionOption[] = [{ action: 'RECORD_ONLY', destructive: false, disabledReason: null }]

  if (report.targetType === 'MEMBER') {
    if (member) {
      options.push(
        { action: 'REMOVE_PROFILE_PHOTO', destructive: true, disabledReason: member.hasProfilePhoto ? null : 'noPhoto' },
        { action: 'RESET_NAME', destructive: true, disabledReason: null },
      )
    }
  } else {
    options.push({ action: 'DELETE_CONTENT', destructive: true, disabledReason: report.targetExists ? null : 'targetGone' })
  }

  if (member) {
    let disabledReason: ReportActionDisabledReason | null = null
    if (member.status === 'SUSPENDED') disabledReason = 'alreadySuspended'
    else if (member.status === 'DELETION_PENDING') disabledReason = 'deletionPending'
    options.push({ action: 'SUSPEND_MEMBER', destructive: true, disabledReason })
  }

  return options
}

export function hasDestructiveAction(actions: readonly ReportAction[]): boolean {
  return actions.some((action) => action !== 'RECORD_ONLY')
}

/** The server rejects record-only combined with anything else, so picking one clears the other kind. */
export function toggleReportAction(selected: readonly ReportAction[], action: ReportAction): ReportAction[] {
  if (selected.includes(action)) return selected.filter((value) => value !== action)
  if (action === 'RECORD_ONLY') return ['RECORD_ONLY']
  return [...selected.filter((value) => value !== 'RECORD_ONLY'), action]
}

function memoField(memo: string): { memo?: string } {
  const trimmed = memo.trim()
  return trimmed ? { memo: trimmed } : {}
}

export function buildResolveRequest(
  report: Pick<AdminReportDetailDto, 'targetType' | 'scheduleVersion' | 'currentScheduleVersion'>,
  input: { actions: readonly ReportAction[]; memo: string; includeSameTargetOpen: boolean },
): ResolveReportRequest | null {
  if (input.actions.length === 0) return null

  const request: ResolveReportRequest = {
    actions: [...input.actions],
    ...memoField(input.memo),
    includeSameTargetOpen: input.includeSameTargetOpen,
  }
  // Pin the deletion to the version on screen: the current one when it was edited after the report.
  const shownVersion = report.currentScheduleVersion ?? report.scheduleVersion
  if (report.targetType === 'SCHEDULE' && input.actions.includes('DELETE_CONTENT') && shownVersion != null) {
    request.expectedScheduleVersion = shownVersion
  }
  return request
}

export function buildDismissRequest(input: {
  reason: ReportDismissReason | null
  memo: string
  includeSameTargetOpen: boolean
}): DismissReportRequest | null {
  if (!input.reason) return null
  return { reason: input.reason, ...memoField(input.memo), includeSameTargetOpen: input.includeSameTargetOpen }
}

/** 결정 변경 flips a closed decision to the other outcome; open and withdrawn reports have none. */
export function decisionTargetStatus(status: ReportStatus): ReportResolutionStatus | null {
  if (status === 'RESOLVED') return 'DISMISSED'
  if (status === 'DISMISSED') return 'RESOLVED'
  return null
}

export function buildDecisionRequest(
  currentStatus: ReportStatus,
  dismissReason: ReportDismissReason | null,
  reason: string,
): ChangeReportDecisionRequest | null {
  const status = decisionTargetStatus(currentStatus)
  const trimmed = reason.trim()
  if (!status || !trimmed || trimmed.length > DECISION_REASON_MAX_LENGTH) return null
  if (status === 'DISMISSED' && !dismissReason) return null
  return { status, dismissReason: status === 'DISMISSED' ? dismissReason : null, reason: trimmed }
}

type Translate = (key: string, params?: Record<string, unknown>) => string

export function formatElapsedMinutes(minutes: number, t: Translate): string {
  const total = Math.max(0, Math.floor(minutes))
  if (total < 1) return t('admin.reports.elapsed.justNow')
  if (total < 60) return t('admin.reports.elapsed.minutes', { minutes: total })
  const hoursTotal = Math.floor(total / 60)
  if (hoursTotal < 24) return t('admin.reports.elapsed.hours', { hours: hoursTotal })
  const days = Math.floor(hoursTotal / 24)
  const hours = hoursTotal % 24
  return hours === 0
    ? t('admin.reports.elapsed.days', { days })
    : t('admin.reports.elapsed.daysHours', { days, hours })
}

export function isReportOverdue(report: { status: ReportStatus; elapsedMinutes: number }): boolean {
  return report.status === 'OPEN' && report.elapsedMinutes >= REPORT_OVERDUE_MINUTES
}

const REPORT_ACTION_ERROR_KEYS: Record<string, string> = {
  'report.canceled': 'admin.reports.errors.canceled',
  'report.alreadyClosed': 'admin.reports.errors.alreadyClosed',
  'report.notClosed': 'admin.reports.errors.notClosed',
  'report.decision.unchanged': 'admin.reports.errors.decisionUnchanged',
  'report.decision.dismissReasonRequired': 'admin.reports.errors.dismissReasonRequired',
  'report.decision.reasonRequired': 'admin.reports.errors.decisionReasonRequired',
  'report.actions.required': 'admin.reports.errors.actionsRequired',
  'report.actions.recordOnlyExclusive': 'admin.reports.errors.recordOnlyExclusive',
  'report.actions.notApplicable': 'admin.reports.errors.actionNotApplicable',
  'report.target.versionChanged': 'admin.reports.errors.versionChanged',
  'member.suspend.deletionPending': 'admin.reports.errors.suspendDeletionPending',
  'admin.suspend.admin': 'admin.reports.errors.suspendAdmin',
  'admin.suspend.self': 'admin.reports.errors.suspendSelf',
  'common.concurrentUpdate': 'admin.reports.errors.concurrentUpdate',
}

export function reportActionErrorKey(error: unknown): string | null {
  const code = extractApiError(error)?.code
  return typeof code === 'string' ? REPORT_ACTION_ERROR_KEYS[code] ?? null : null
}

/** Any 409 means the screen shows a state the server has moved past, so it must refresh. */
export function isReportConflict(error: unknown): boolean {
  const status = (error as { response?: { status?: number } } | null)?.response?.status
  return status === 409
}
