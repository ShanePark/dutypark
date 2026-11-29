import type { CalendarVisibility, MemberStatus, RefreshTokenDto } from '@/types'

// Admin member management types (docs/design/admin-moderation-api.md, "Members").

export type AdminMemberSort = 'LAST_ACTIVE' | 'JOINED' | 'NAME'

export type AdminSortDirection = 'ASC' | 'DESC'

export type AdminLoginMethod = 'EMAIL' | 'KAKAO' | 'NAVER' | 'APPLE'

/** Query parameters of `GET /admin/api/members`. Omitted values mean "no filter". */
export interface AdminMemberListParams {
  q?: string
  sort?: AdminMemberSort
  direction?: AdminSortDirection
  status?: MemberStatus
  loginMethod?: AdminLoginMethod
  hasTeam?: boolean
  activeWithinDays?: number
  joinedSince?: string
  page: number
  size: number
}

export interface AdminMemberListItem {
  id: number
  name: string
  email: string | null
  status: MemberStatus
  teamId: number | null
  teamName: string | null
  hasProfilePhoto: boolean
  profilePhotoVersion: number
  loginMethods: AdminLoginMethod[]
  auxiliaryAccount: boolean
  serviceAdmin: boolean
  createdDate: string
  /** The signup date is the backfilled migration timestamp, so it is not the real date. */
  joinedBeforeSignupTracking: boolean
  lastLoginAt: string | null
  lastActiveAt: string | null
  activeSessionCount: number
}

export interface AdminMemberSummary {
  totalMembers: number
  newThisWeek: number
  /** Monday of the current week (Asia/Seoul) as `yyyy-MM-dd`. */
  newThisWeekSince: string
  active7Days: number
  active30Days: number
  suspended: number
  deletionPending: number
}

export interface AdminMemberRef {
  id: number
  name: string
}

export type AdminDeletionJobStatus = 'PENDING' | 'PROCESSING' | 'RETRY_WAIT' | 'COMPLETED' | 'FAILED'

export interface AdminDeletionJob {
  id: number
  status: AdminDeletionJobStatus
  attemptCount: number
  /** UTC instant. */
  createdAt: string
  completedAt: string | null
}

export interface AdminMemberDetail {
  id: number
  name: string
  email: string | null
  teamId: number | null
  teamName: string | null
  status: MemberStatus
  calendarVisibility: CalendarVisibility
  hasProfilePhoto: boolean
  profilePhotoVersion: number
  serviceAdmin: boolean
  teamAdmin: boolean
  teamManager: boolean
  auxiliaryAccount: boolean
  hasPassword: boolean
  authProviders: string[]
  loginMethods: AdminLoginMethod[]
  canChangePassword: boolean
  createdDate: string
  joinedBeforeSignupTracking: boolean
  lastLoginAt: string | null
  lastActiveAt: string | null
  activeSessionCount: number
  pushEnabledSessionCount: number
  totalScheduleCount: number
  totalTodoCount: number
  friendCount: number
  familyCount: number
  deletionRequestedAt: string | null
  deletionJob: AdminDeletionJob | null
  reportsAgainst: { totalCount: number; openCount: number }
  managers: AdminMemberRef[]
  managedMembers: AdminMemberRef[]
}

export type AdminActionType =
  | 'SUSPEND_MEMBER'
  | 'UNSUSPEND_MEMBER'
  | 'END_SESSION'
  | 'END_ALL_SESSIONS'
  | 'CHANGE_PASSWORD'
  | 'REMOVE_PROFILE_PHOTO'
  | 'RESET_NAME'
  | 'CLOSE_REPORT'
  | 'CHANGE_REPORT_DECISION'

export interface AdminActionLogParty {
  /** null once that member has been deleted; `name` is the snapshot at action time. */
  id: number | null
  name: string
}

export interface AdminActionLog {
  id: number
  action: AdminActionType
  actor: AdminActionLogParty
  targetMember: AdminActionLogParty | null
  reportId: string | null
  reason: string | null
  /** Free-form JSON; unknown keys are ignored. */
  details: Record<string, unknown> | null
  createdAt: string
}

export type AdminMemberSession = RefreshTokenDto
