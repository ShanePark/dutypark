import { describe, expect, it } from 'vitest'
import { AxiosError, AxiosHeaders } from 'axios'
import type { AdminActionLog, AdminMemberDetail } from '@/types/adminMembers'
import {
  ACTION_LABEL_KEYS,
  actionLogDetail,
  formatMemberActivity,
  memberActionAvailability,
  memberJoinedLabel,
  memberActionErrorMessage,
  memberLoginMethodLabelKeys,
  memberReportsLocation,
} from './adminMemberPresentation'

const t = (key: string, params?: Record<string, unknown>) => (params ? `${key}:${JSON.stringify(params)}` : key)

function detail(extra: Partial<AdminMemberDetail> = {}): Pick<AdminMemberDetail, 'id' | 'status' | 'serviceAdmin' | 'canChangePassword'> {
  return { id: 42, status: 'ACTIVE', serviceAdmin: false, canChangePassword: true, ...extra }
}

describe('member login methods', () => {
  it('lists the methods with a translated Apple label', () => {
    expect(memberLoginMethodLabelKeys({ loginMethods: ['EMAIL', 'APPLE'], auxiliaryAccount: false })).toEqual([
      'admin.dashboard.loginMethods.email',
      'admin.dashboard.loginMethods.apple',
    ])
  })

  it('names auxiliary accounts and members without a method', () => {
    expect(memberLoginMethodLabelKeys({ loginMethods: [], auxiliaryAccount: true })).toEqual(['admin.dashboard.loginMethods.auxiliary'])
    expect(memberLoginMethodLabelKeys({ loginMethods: [], auxiliaryAccount: false })).toEqual(['admin.dashboard.loginMethods.none'])
  })
})

describe('member signup date', () => {
  it('shows the signup date', () => {
    expect(memberJoinedLabel({ createdDate: '2026-04-08T09:00:00', joinedBeforeSignupTracking: false }, t, 'ko')).toBe('2026.04.08 (수)')
  })

  it('does not present the backfilled migration timestamp as a signup date', () => {
    expect(memberJoinedLabel({ createdDate: '2026-03-18T10:00:00', joinedBeforeSignupTracking: true }, t, 'ko'))
      .toBe('admin.dashboard.values.joinedBeforeTracking')
  })
})

describe('member activity time', () => {
  const now = new Date(2026, 10, 29, 12, 0)

  it('shows no record for a missing timestamp', () => {
    expect(formatMemberActivity(null, t, 'ko', now)).toBe('admin.dashboard.values.noRecord')
  })

  it('reads recent activity relatively and older activity as a date', () => {
    expect(formatMemberActivity('2026-11-29T11:59:40', t, 'ko', now)).toBe('common.relativeTime.justNow')
    expect(formatMemberActivity('2026-11-29T11:15:00', t, 'en', now)).toBe('45 minutes ago')
    expect(formatMemberActivity('2026-11-29T09:00:00', t, 'en', now)).toBe('3 hours ago')
    expect(formatMemberActivity('2026-11-26T12:00:00', t, 'en', now)).toBe('3 days ago')
    expect(formatMemberActivity('2026-09-01T12:00:00', t, 'ko', now)).toBe('2026.09.01 (화)')
  })
})

describe('member action availability', () => {
  it('lets an admin suspend an ordinary active member', () => {
    expect(memberActionAvailability(detail(), 1)).toEqual({
      showSuspend: true,
      suspendBlockedKey: null,
      showUnsuspend: false,
      showChangePassword: true,
    })
  })

  it('hides the suspend control for the admin themselves and for other admins', () => {
    expect(memberActionAvailability(detail(), 42).showSuspend).toBe(false)
    expect(memberActionAvailability(detail({ serviceAdmin: true }), 1).showSuspend).toBe(false)
  })

  it('explains why a member pending deletion cannot be suspended', () => {
    expect(memberActionAvailability(detail({ status: 'DELETION_PENDING' }), 1)).toMatchObject({
      showSuspend: true,
      suspendBlockedKey: 'admin.memberDetail.suspendBlocked.deletionPending',
    })
  })

  it('offers to lift a suspension instead', () => {
    expect(memberActionAvailability(detail({ status: 'SUSPENDED' }), 1)).toMatchObject({ showSuspend: false, showUnsuspend: true })
  })

  it('hides the password action for auxiliary and SSO-only accounts', () => {
    expect(memberActionAvailability(detail({ canChangePassword: false }), 1).showChangePassword).toBe(false)
  })
})

describe('admin action history', () => {
  function log(extra: Partial<AdminActionLog>): AdminActionLog {
    return {
      id: 1,
      action: 'SUSPEND_MEMBER',
      actor: { id: 1, name: '관리자' },
      targetMember: { id: 42, name: '홍길동' },
      reportId: null,
      reason: null,
      details: null,
      createdAt: '2026-11-29T14:03:12.123456',
      ...extra,
    }
  }

  it('labels every action type', () => {
    expect(Object.keys(ACTION_LABEL_KEYS).sort()).toEqual([
      'CHANGE_PASSWORD',
      'CHANGE_REPORT_DECISION',
      'CLOSE_REPORT',
      'END_ALL_SESSIONS',
      'END_SESSION',
      'REMOVE_PROFILE_PHOTO',
      'RESET_NAME',
      'SUSPEND_MEMBER',
      'UNSUSPEND_MEMBER',
    ])
  })

  it('summarises the details that matter and ignores unknown keys', () => {
    expect(actionLogDetail(log({ action: 'END_ALL_SESSIONS', details: { deletedCount: 3 } }), t))
      .toBe('admin.memberDetail.history.details.deletedCount:{"count":3}')
    expect(actionLogDetail(log({ action: 'RESET_NAME', details: { previousName: '욕설', newName: '회원42' } }), t))
      .toBe('admin.memberDetail.history.details.nameChange:{"from":"욕설","to":"회원42"}')
    expect(actionLogDetail(log({ action: 'SUSPEND_MEMBER', details: { previousStatus: 'ACTIVE', extra: 1 } }), t)).toBeNull()
    expect(actionLogDetail(log({ action: 'END_ALL_SESSIONS', details: null }), t)).toBeNull()
  })
})

describe('member action errors', () => {
  function apiError(code: string) {
    return new AxiosError('failed', undefined, undefined, undefined, {
      status: 409,
      statusText: 'Conflict',
      headers: {},
      config: { headers: new AxiosHeaders() },
      data: { status: 409, code, message: 'raw' },
    })
  }

  it('explains the admin-only refusals the server returns', () => {
    expect(memberActionErrorMessage(apiError('admin.session.current'), 'fallback', t)).toBe('admin.memberDetail.errors.sessionCurrent')
    expect(memberActionErrorMessage(apiError('admin.suspend.self'), 'fallback', t)).toBe('admin.memberDetail.errors.suspendSelf')
    expect(memberActionErrorMessage(apiError('admin.suspend.admin'), 'fallback', t)).toBe('admin.memberDetail.errors.suspendAdmin')
    expect(memberActionErrorMessage(apiError('admin.suspend.reasonRequired'), 'fallback', t))
      .toBe('admin.memberDetail.suspendDialog.reasonRequired')
    expect(memberActionErrorMessage(apiError('admin.suspend.reasonTooLong'), 'fallback', t))
      .toBe('admin.memberDetail.suspendDialog.reasonTooLong')
  })

  it('falls back to the shared API error copy', () => {
    expect(memberActionErrorMessage(new Error('offline'), 'admin.memberDetail.suspension.suspendFailed', t))
      .toBe('admin.memberDetail.suspension.suspendFailed')
  })
})

describe('member reports link', () => {
  it('opens the report list filtered to the member', () => {
    expect(memberReportsLocation(42)).toEqual({ path: '/admin/reports', query: { reportedMemberId: '42' } })
  })
})
