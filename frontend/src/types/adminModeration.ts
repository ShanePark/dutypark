import type { MemberStatus } from '@/types'
import type { InquiryStatus } from './inquiry'

// Report moderation types (admin only)
export type ReportTargetType = 'MEMBER' | 'SCHEDULE' | 'TODO'

export type ReportReason =
  | 'SPAM'
  | 'HARASSMENT'
  | 'INAPPROPRIATE_CONTENT'
  | 'IMPERSONATION'
  | 'OTHER'

export type ReportStatus = 'OPEN' | 'RESOLVED' | 'DISMISSED' | 'CANCELED'

/** Status query value accepted by the admin report list API. `ALL` means "no status filter". */
export type ReportStatusFilter = ReportStatus | 'ALL'

/**
 * The closed outcomes an admin decides between. `OPEN` is the intake state only, and
 * `CANCELED` is the reporter's own withdrawal — never an admin decision.
 */
export type ReportResolutionStatus = Exclude<ReportStatus, 'OPEN' | 'CANCELED'>

/** Actions run together with "조치 후 종결". `RECORD_ONLY` cannot be combined with the others. */
export type ReportAction =
  | 'DELETE_CONTENT'
  | 'REMOVE_PROFILE_PHOTO'
  | 'RESET_NAME'
  | 'SUSPEND_MEMBER'
  | 'RECORD_ONLY'

/** Reasons for "조치 없이 종결". */
export type ReportDismissReason = 'NOT_VIOLATION' | 'DUPLICATE' | 'INSUFFICIENT_INFO' | 'OTHER'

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
  /** null once that member has been deleted; `name` is the snapshot taken at action time. */
  id: number | null
  name: string
}

export interface AdminActionLogDto {
  id: number
  /** Typed loosely so a value added on the server later still renders. */
  action: AdminActionType | string
  actor: AdminActionLogParty
  targetMember: AdminActionLogParty | null
  reportId: string | null
  reason: string | null
  /** Clients must ignore unknown keys. */
  details: Record<string, unknown> | null
  createdAt: string
}

export interface ReportPartyDto {
  id: number
  name: string
  status: MemberStatus
  /** The current photo, served by `/api/members/{id}/profile-photo`. */
  hasProfilePhoto: boolean
  profilePhotoVersion: number
}

export interface AdminReportSummaryDto {
  id: string
  targetType: ReportTargetType
  targetId: string
  reason: ReportReason
  status: ReportStatus
  createdAt: string
  resolvedAt: string | null
  /** OPEN: from `createdAt` to now. Closed: from `createdAt` to `resolvedAt`. */
  elapsedMinutes: number
  /** null when the member has been deleted; the snapshot name is kept for evidence. */
  reporter: ReportPartyDto | null
  reportedMember: ReportPartyDto | null
  reporterName: string
  /** The name at report time; compare with `reportedMember.name` for the current one. */
  reportedMemberName: string
  snapshotPreview: string
  /** Empty unless `RESOLVED`. */
  actions: ReportAction[]
  dismissReason: ReportDismissReason | null
}

export interface SameTargetReportDto {
  id: string
  status: ReportStatus
  reason: ReportReason
  reporterName: string
  createdAt: string
}

export interface AdminReportDetailDto extends AdminReportSummaryDto {
  detail: string | null
  contentSnapshot: string
  scheduleVersion?: number | null
  scheduleEvidence?: string | null
  /** Set only when the schedule changed after the report. */
  currentScheduleVersion?: number | null
  currentScheduleSnapshot?: { content: string; description: string; startDateTime: string; endDateTime: string; visibility: string; tags: Array<{id: number; name: string}>; attachments: Array<{id: string; originalFilename: string}> } | null
  targetVersionChanged?: boolean
  targetExists: boolean
  adminMemo: string | null
  resolvedByName: string | null
  resolvedById: number | null
  /** True only while the snapshot file exists; load it with `adminApi.getReportSnapshotPhoto`. */
  snapshotPhotoAvailable: boolean
  snapshotPhotoPurgedAt: string | null
  /** Other reports on the same target, newest first. */
  sameTargetReports: SameTargetReportDto[]
  sameTargetOpenCount: number
  /** Log rows for this report, oldest first. */
  history: AdminActionLogDto[]
}

export interface ResolveReportRequest {
  actions: ReportAction[]
  /** Blank or omitted keeps the stored memo. */
  memo?: string
  includeSameTargetOpen: boolean
  /** Schedule `DELETE_CONTENT` only: a mismatch fails with 409 instead of deleting unseen content. */
  expectedScheduleVersion?: number
}

export interface DismissReportRequest {
  reason: ReportDismissReason
  /** Blank or omitted keeps the stored memo. */
  memo?: string
  includeSameTargetOpen: boolean
}

export interface ChangeReportDecisionRequest {
  status: ReportResolutionStatus
  /** Required when `status` is `DISMISSED`; ignored otherwise. */
  dismissReason: ReportDismissReason | null
  reason: string
}

// Inquiry management types (admin only)
export type { InquiryStatus }

/** Status query value accepted by the admin inquiry list API. `ALL` means "no status filter". */
export type InquiryStatusFilter = InquiryStatus | 'ALL'

export interface AdminInquiryDto {
  id: string
  /** null when the inquiry was submitted without signing in. */
  memberId: number | null
  memberName: string | null
  /** null when a signed-in member sent the inquiry without an account e-mail to reply to. */
  email: string | null
  subject: string | null
  content: string
  status: InquiryStatus
  adminMemo: string | null
  createdAt: string
  closedAt: string | null
  /** Published to the member verbatim; null until an admin writes one. */
  answer: string | null
  answeredAt: string | null
  answeredBy: number | null
}

export interface UpdateInquiryStatusRequest {
  status: InquiryStatus
  /** Omitted keeps the memo already recorded; an empty string clears it. */
  memo?: string
  /** Blank or omitted keeps the current answer; answers are never cleared. */
  answer?: string
}
