import type { RouteLocationRaw } from 'vue-router'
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

/** Where the target link goes, or null when no page can show the target to an admin. */
export function reportTargetRoute(report: Pick<AdminReportDetailDto, 'targetType' | 'reportedMember'>): RouteLocationRaw | null {
  const memberId = report.reportedMember?.id
  if (memberId == null) return null
  switch (report.targetType) {
    case 'MEMBER':
      return { name: 'admin', query: { member: String(memberId) } }
    case 'SCHEDULE':
      return { name: 'duty', params: { id: String(memberId) } }
    case 'TODO':
      // A member's to-dos show only on their own board and calendar.
      return null
  }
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

export type ReportSnapshotField = 'name' | 'profilePhoto' | 'title' | 'content' | 'attachments'

export interface ReportSnapshotEntry {
  field: ReportSnapshotField
  /** The stored text, verbatim. */
  value: string
  /** Set when the value is one of the backend's fixed Korean words, so it can be shown localized. */
  valueKey: 'present' | 'none' | null
}

// The backend stores these fixed Korean formats (ReportService): the name and title are single lines, the
// attachment list is the last line, and the content in between may span lines and contain label-like text.
const MEMBER_SNAPSHOT = /^이름: ?([^\n]*)\n프로필 사진: ?([^\n]*)$/
const CONTENT_SNAPSHOT = /^제목: ?([^\n]*)\n내용: ?([\s\S]*)\n첨부: ?([^\n]*)$/
// The photo version is internal and not useful to an admin.
const PROFILE_PHOTO_VALUE = /^(있음|없음)(?:\(version \d+\))?$/

function snapshotEntry(field: ReportSnapshotField, value: string): ReportSnapshotEntry {
  return { field, value, valueKey: null }
}

/** Splits a stored report snapshot into labelled fields, or returns null when it is not a known format. */
export function parseReportSnapshot(snapshot: string | null | undefined): ReportSnapshotEntry[] | null {
  if (!snapshot) return null

  const member = MEMBER_SNAPSHOT.exec(snapshot)
  if (member) {
    const photo = PROFILE_PHOTO_VALUE.exec(member[2]!)
    return [
      snapshotEntry('name', member[1]!),
      photo
        ? { field: 'profilePhoto', value: photo[1]!, valueKey: photo[1] === '있음' ? 'present' : 'none' }
        : snapshotEntry('profilePhoto', member[2]!),
    ]
  }

  const content = CONTENT_SNAPSHOT.exec(snapshot)
  if (content) {
    const attachments = content[3]!
    return [
      snapshotEntry('title', content[1]!),
      snapshotEntry('content', content[2]!),
      attachments === '없음'
        ? { field: 'attachments', value: attachments, valueKey: 'none' }
        : snapshotEntry('attachments', attachments),
    ]
  }

  return null
}

const PREVIEW_EXCERPT_LENGTH = 40
// The list API sends only the snapshot's first line, so the preview may be a lone label line.
const PREVIEW_FIRST_LINE = /^(?:이름|제목): ?(.+)$/

/** A one-line, label-free preview: the member's name, or the title plus a short content excerpt. */
export function reportSnapshotPreview(snapshot: string): string {
  const entries = parseReportSnapshot(snapshot)
  if (entries) {
    const value = (field: ReportSnapshotField) => entries.find((entry) => entry.field === field)?.value.trim() ?? ''
    const firstContentLine = value('content').split('\n')[0]!.trim()
    const excerpt = firstContentLine.length > PREVIEW_EXCERPT_LENGTH
      ? `${firstContentLine.slice(0, PREVIEW_EXCERPT_LENGTH)}…`
      : firstContentLine
    const preview = [value('name'), value('title'), excerpt].filter(Boolean).join(' · ')
    return preview || snapshot
  }
  return PREVIEW_FIRST_LINE.exec(snapshot)?.[1]?.trim() || snapshot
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

/** "N 대기" while open, "N 만에 종결" once closed; under a minute gets its own phrase, as "방금 대기" reads wrong. */
export function formatReportElapsed(report: { status: ReportStatus; elapsedMinutes: number }, t: Translate): string {
  const open = report.status === 'OPEN'
  if (report.elapsedMinutes < 1) return t(open ? 'admin.reports.row.waitingJustNow' : 'admin.reports.row.handledJustNow')
  const elapsed = formatElapsedMinutes(report.elapsedMinutes, t)
  return open ? t('admin.reports.row.waiting', { elapsed }) : t('admin.reports.row.handledIn', { elapsed })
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
