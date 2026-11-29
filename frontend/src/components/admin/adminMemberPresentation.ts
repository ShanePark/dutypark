import type {
  AdminActionLog,
  AdminActionType,
  AdminDeletionJobStatus,
  AdminLoginMethod,
  AdminMemberDetail,
  AdminMemberListItem,
} from '@/types/adminMembers'
import { formatDisplayDate } from '@/utils/date'
import { extractApiError, resolveApiErrorMessage } from '@/utils/resolveApiError'

type Translate = (key: string, params?: Record<string, unknown>) => string

export const LOGIN_METHOD_LABEL_KEYS: Record<AdminLoginMethod, string> = {
  EMAIL: 'admin.dashboard.loginMethods.email',
  KAKAO: 'admin.dashboard.loginMethods.kakao',
  NAVER: 'admin.dashboard.loginMethods.naver',
  APPLE: 'admin.dashboard.loginMethods.apple',
}

export function memberLoginMethodLabelKeys(
  member: Pick<AdminMemberListItem, 'loginMethods' | 'auxiliaryAccount'>,
): string[] {
  if (member.loginMethods.length) return member.loginMethods.map(method => LOGIN_METHOD_LABEL_KEYS[method])
  return [member.auxiliaryAccount ? 'admin.dashboard.loginMethods.auxiliary' : 'admin.dashboard.loginMethods.none']
}

/** Members created before signup dates were recorded carry the migration timestamp instead. */
export function memberJoinedLabel(
  member: Pick<AdminMemberListItem, 'createdDate' | 'joinedBeforeSignupTracking'>,
  t: Translate,
  locale: string,
): string {
  if (member.joinedBeforeSignupTracking) return t('admin.dashboard.values.joinedBeforeTracking')
  return formatDisplayDate(member.createdDate, locale)
}

const MINUTE = 60_000
const HOUR = 60 * MINUTE
const DAY = 24 * HOUR

/** Recent activity reads relatively ("3시간 전"); a month or more reads as a date. */
export function formatMemberActivity(
  value: string | null,
  t: Translate,
  locale: string,
  now: Date = new Date(),
): string {
  if (!value) return t('admin.dashboard.values.noRecord')
  const date = new Date(value)
  if (Number.isNaN(date.getTime())) return t('admin.dashboard.values.noRecord')

  const elapsed = Math.max(0, now.getTime() - date.getTime())
  const relative = new Intl.RelativeTimeFormat(locale, { numeric: 'auto' })
  if (elapsed < MINUTE) return t('common.relativeTime.justNow')
  if (elapsed < HOUR) return relative.format(-Math.floor(elapsed / MINUTE), 'minute')
  if (elapsed < DAY) return relative.format(-Math.floor(elapsed / HOUR), 'hour')
  if (elapsed < 30 * DAY) return relative.format(-Math.floor(elapsed / DAY), 'day')
  return formatDisplayDate(date, locale)
}

export interface MemberActionAvailability {
  showSuspend: boolean
  /** Set when the suspend control is shown but cannot be used. */
  suspendBlockedKey: string | null
  showUnsuspend: boolean
  showChangePassword: boolean
}

/** The server refuses to suspend the acting admin or another admin, so the control is hidden too. */
export function memberActionAvailability(
  member: Pick<AdminMemberDetail, 'id' | 'status' | 'serviceAdmin' | 'canChangePassword'>,
  currentAdminId: number | null | undefined,
): MemberActionAvailability {
  const protectedAccount = member.serviceAdmin || member.id === currentAdminId
  const suspended = member.status === 'SUSPENDED'
  return {
    showSuspend: !suspended && !protectedAccount,
    suspendBlockedKey: member.status === 'DELETION_PENDING' ? 'admin.memberDetail.suspendBlocked.deletionPending' : null,
    showUnsuspend: suspended,
    showChangePassword: member.canChangePassword,
  }
}

export const ACTION_LABEL_KEYS: Record<AdminActionType, string> = {
  SUSPEND_MEMBER: 'admin.memberDetail.history.actions.suspendMember',
  UNSUSPEND_MEMBER: 'admin.memberDetail.history.actions.unsuspendMember',
  END_SESSION: 'admin.memberDetail.history.actions.endSession',
  END_ALL_SESSIONS: 'admin.memberDetail.history.actions.endAllSessions',
  CHANGE_PASSWORD: 'admin.memberDetail.history.actions.changePassword',
  REMOVE_PROFILE_PHOTO: 'admin.memberDetail.history.actions.removeProfilePhoto',
  RESET_NAME: 'admin.memberDetail.history.actions.resetName',
  CLOSE_REPORT: 'admin.memberDetail.history.actions.closeReport',
  CHANGE_REPORT_DECISION: 'admin.memberDetail.history.actions.changeReportDecision',
}

/** An unknown action from a newer server still renders, as its raw value. */
export function actionLabel(action: string, t: Translate): string {
  const key = ACTION_LABEL_KEYS[action as AdminActionType]
  return key ? t(key) : action
}

/** One line from `details` where it adds something; clients ignore unknown keys. */
export function actionLogDetail(log: AdminActionLog, t: Translate): string | null {
  const details = log.details ?? {}
  if (log.action === 'END_ALL_SESSIONS' && typeof details.deletedCount === 'number') {
    return t('admin.memberDetail.history.details.deletedCount', { count: details.deletedCount })
  }
  if (log.action === 'RESET_NAME' && typeof details.previousName === 'string' && typeof details.newName === 'string') {
    return t('admin.memberDetail.history.details.nameChange', { from: details.previousName, to: details.newName })
  }
  return null
}

export const DELETION_JOB_STATUS_LABEL_KEYS: Record<AdminDeletionJobStatus, string> = {
  PENDING: 'admin.memberDetail.deletionJob.pending',
  PROCESSING: 'admin.memberDetail.deletionJob.processing',
  RETRY_WAIT: 'admin.memberDetail.deletionJob.retryWait',
  COMPLETED: 'admin.memberDetail.deletionJob.completed',
  FAILED: 'admin.memberDetail.deletionJob.failed',
}

/** The report list filter for links from member management. */
export function memberReportsLocation(memberId: number) {
  return { path: '/admin/reports', query: { reportedMemberId: String(memberId) } }
}

/** Codes only the admin member endpoints return; the shared `apiErrors` copy has no entry for them. */
const MEMBER_ACTION_ERROR_KEYS: Record<string, string> = {
  'admin.session.current': 'admin.memberDetail.errors.sessionCurrent',
  'admin.suspend.self': 'admin.memberDetail.errors.suspendSelf',
  'admin.suspend.admin': 'admin.memberDetail.errors.suspendAdmin',
  'admin.suspend.reasonRequired': 'admin.memberDetail.suspendDialog.reasonRequired',
  'admin.suspend.reasonTooLong': 'admin.memberDetail.suspendDialog.reasonTooLong',
}

export function memberActionErrorMessage(error: unknown, fallbackKey: string, t: Translate): string {
  const code = extractApiError(error)?.code
  const key = typeof code === 'string' ? MEMBER_ACTION_ERROR_KEYS[code] : undefined
  return key ? t(key) : resolveApiErrorMessage(error, { fallbackKey }, t)
}
