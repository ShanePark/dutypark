import { describe, expect, it } from 'vitest'
import { AxiosError, AxiosHeaders } from 'axios'
import type { AdminReportDetailDto, ReportPartyDto } from '@/types/adminModeration'
import {
  buildDecisionRequest,
  buildDismissRequest,
  buildResolveRequest,
  decisionTargetStatus,
  formatElapsedMinutes,
  hasDestructiveAction,
  isReportConflict,
  isReportOverdue,
  reportActionErrorKey,
  reportActionOptions,
  toggleReportAction,
} from './reportModeration'

function member(overrides: Partial<ReportPartyDto> = {}): ReportPartyDto {
  return { id: 42, name: '홍길동', status: 'ACTIVE', hasProfilePhoto: true, profilePhotoVersion: 3, ...overrides }
}

function report(overrides: Partial<AdminReportDetailDto> = {}): AdminReportDetailDto {
  return {
    id: 'r1',
    targetType: 'SCHEDULE',
    targetId: 's1',
    reason: 'SPAM',
    status: 'OPEN',
    createdAt: '2026-11-29T10:00:00',
    resolvedAt: null,
    elapsedMinutes: 10,
    reporter: member({ id: 7 }),
    reportedMember: member(),
    reporterName: '신고자',
    reportedMemberName: '홍길동',
    snapshotPreview: '',
    actions: [],
    dismissReason: null,
    detail: null,
    contentSnapshot: '',
    targetExists: true,
    adminMemo: null,
    resolvedByName: null,
    resolvedById: null,
    snapshotPhotoAvailable: false,
    snapshotPhotoPurgedAt: null,
    sameTargetReports: [],
    sameTargetOpenCount: 0,
    history: [],
    ...overrides,
  }
}

const options = (r: AdminReportDetailDto) =>
  reportActionOptions(r).map(({ action, disabledReason }) => [action, disabledReason])

describe('reportActionOptions', () => {
  it('offers content deletion and suspension for content targets', () => {
    expect(options(report())).toEqual([
      ['RECORD_ONLY', null],
      ['DELETE_CONTENT', null],
      ['SUSPEND_MEMBER', null],
    ])
  })

  it('offers photo removal, name reset and suspension for member targets', () => {
    expect(options(report({ targetType: 'MEMBER' }))).toEqual([
      ['RECORD_ONLY', null],
      ['REMOVE_PROFILE_PHOTO', null],
      ['RESET_NAME', null],
      ['SUSPEND_MEMBER', null],
    ])
  })

  it('leaves only record-only when the reported member is gone', () => {
    expect(options(report({ targetType: 'MEMBER', reportedMember: null }))).toEqual([['RECORD_ONLY', null]])
    expect(options(report({ targetType: 'TODO', reportedMember: null }))).toEqual([
      ['RECORD_ONLY', null],
      ['DELETE_CONTENT', null],
    ])
  })

  it('explains why an action cannot run', () => {
    expect(options(report({ targetExists: false }))[1]).toEqual(['DELETE_CONTENT', 'targetGone'])
    expect(options(report({ targetType: 'MEMBER', reportedMember: member({ hasProfilePhoto: false }) }))[1])
      .toEqual(['REMOVE_PROFILE_PHOTO', 'noPhoto'])
    expect(options(report({ reportedMember: member({ status: 'SUSPENDED' }) }))[2])
      .toEqual(['SUSPEND_MEMBER', 'alreadySuspended'])
    expect(options(report({ reportedMember: member({ status: 'DELETION_PENDING' }) }))[2])
      .toEqual(['SUSPEND_MEMBER', 'deletionPending'])
  })

  it('marks every action except record-only as destructive', () => {
    const destructive = reportActionOptions(report({ targetType: 'MEMBER' }))
      .filter((option) => option.destructive)
      .map((option) => option.action)
    expect(destructive).toEqual(['REMOVE_PROFILE_PHOTO', 'RESET_NAME', 'SUSPEND_MEMBER'])
    expect(hasDestructiveAction(['RECORD_ONLY'])).toBe(false)
    expect(hasDestructiveAction(['RESET_NAME'])).toBe(true)
  })
})

describe('toggleReportAction', () => {
  it('adds and removes an action', () => {
    expect(toggleReportAction([], 'DELETE_CONTENT')).toEqual(['DELETE_CONTENT'])
    expect(toggleReportAction(['DELETE_CONTENT', 'SUSPEND_MEMBER'], 'DELETE_CONTENT')).toEqual(['SUSPEND_MEMBER'])
  })

  it('keeps record-only exclusive', () => {
    expect(toggleReportAction(['DELETE_CONTENT', 'SUSPEND_MEMBER'], 'RECORD_ONLY')).toEqual(['RECORD_ONLY'])
    expect(toggleReportAction(['RECORD_ONLY'], 'RESET_NAME')).toEqual(['RESET_NAME'])
  })
})

describe('buildResolveRequest', () => {
  it('requires at least one action', () => {
    expect(buildResolveRequest(report(), { actions: [], memo: '', includeSameTargetOpen: true })).toBeNull()
  })

  it('sends the memo only when it has text, since a blank memo keeps the stored one', () => {
    expect(buildResolveRequest(report(), { actions: ['RECORD_ONLY'], memo: '  ', includeSameTargetOpen: false }))
      .toEqual({ actions: ['RECORD_ONLY'], includeSameTargetOpen: false })
    expect(buildResolveRequest(report(), { actions: ['RECORD_ONLY'], memo: ' warned ', includeSameTargetOpen: true }))
      .toEqual({ actions: ['RECORD_ONLY'], memo: 'warned', includeSameTargetOpen: true })
  })

  it('pins a schedule deletion to the version the admin is looking at', () => {
    const reported = report({ scheduleVersion: 3 })
    expect(buildResolveRequest(reported, { actions: ['DELETE_CONTENT'], memo: '', includeSameTargetOpen: true })?.expectedScheduleVersion)
      .toBe(3)

    const edited = report({ scheduleVersion: 3, targetVersionChanged: true, currentScheduleVersion: 5 })
    expect(buildResolveRequest(edited, { actions: ['DELETE_CONTENT'], memo: '', includeSameTargetOpen: true })?.expectedScheduleVersion)
      .toBe(5)
  })

  it('does not pin a version when nothing is deleted or the target is not a schedule', () => {
    const reported = report({ scheduleVersion: 3 })
    expect(buildResolveRequest(reported, { actions: ['SUSPEND_MEMBER'], memo: '', includeSameTargetOpen: true }))
      .not.toHaveProperty('expectedScheduleVersion')
    expect(buildResolveRequest(report({ targetType: 'TODO' }), { actions: ['DELETE_CONTENT'], memo: '', includeSameTargetOpen: true }))
      .not.toHaveProperty('expectedScheduleVersion')
  })
})

describe('buildDismissRequest', () => {
  it('requires a reason code', () => {
    expect(buildDismissRequest({ reason: null, memo: '', includeSameTargetOpen: true })).toBeNull()
    expect(buildDismissRequest({ reason: 'DUPLICATE', memo: '', includeSameTargetOpen: true }))
      .toEqual({ reason: 'DUPLICATE', includeSameTargetOpen: true })
  })
})

describe('decision change', () => {
  it('flips between the two closed outcomes only', () => {
    expect(decisionTargetStatus('RESOLVED')).toBe('DISMISSED')
    expect(decisionTargetStatus('DISMISSED')).toBe('RESOLVED')
    expect(decisionTargetStatus('OPEN')).toBeNull()
    expect(decisionTargetStatus('CANCELED')).toBeNull()
  })

  it('requires a reason', () => {
    expect(buildDecisionRequest('DISMISSED', null, '  ')).toBeNull()
    // A DISMISSED report flips to RESOLVED, which needs no dismiss reason.
    expect(buildDecisionRequest('DISMISSED', null, ' confirmed ')).toEqual({
      status: 'RESOLVED',
      dismissReason: null,
      reason: 'confirmed',
    })
  })

  it('needs a dismiss reason when the new outcome is no action', () => {
    expect(buildDecisionRequest('RESOLVED', null, 'why')).toBeNull()
    expect(buildDecisionRequest('RESOLVED', 'NOT_VIOLATION', 'why')).toEqual({
      status: 'DISMISSED',
      dismissReason: 'NOT_VIOLATION',
      reason: 'why',
    })
  })

  it('drops a stale dismiss reason when the new outcome is action taken', () => {
    expect(buildDecisionRequest('DISMISSED', 'DUPLICATE', 'why')?.dismissReason).toBeNull()
  })

  it('rejects reasons over 500 characters and open or withdrawn reports', () => {
    expect(buildDecisionRequest('DISMISSED', null, 'a'.repeat(501))).toBeNull()
    expect(buildDecisionRequest('OPEN', null, 'why')).toBeNull()
    expect(buildDecisionRequest('CANCELED', null, 'why')).toBeNull()
  })
})

describe('elapsed time', () => {
  const t = (key: string, params?: Record<string, unknown>) => `${key}:${JSON.stringify(params ?? {})}`

  it('picks the coarsest readable unit', () => {
    expect(formatElapsedMinutes(0, t)).toBe('admin.reports.elapsed.justNow:{}')
    expect(formatElapsedMinutes(45, t)).toBe('admin.reports.elapsed.minutes:{"minutes":45}')
    expect(formatElapsedMinutes(150, t)).toBe('admin.reports.elapsed.hours:{"hours":2}')
    expect(formatElapsedMinutes(1530, t)).toBe('admin.reports.elapsed.daysHours:{"days":1,"hours":1}')
    expect(formatElapsedMinutes(2880, t)).toBe('admin.reports.elapsed.days:{"days":2}')
  })

  it('flags open reports past the 24-hour promise', () => {
    expect(isReportOverdue({ status: 'OPEN', elapsedMinutes: 1439 })).toBe(false)
    expect(isReportOverdue({ status: 'OPEN', elapsedMinutes: 1440 })).toBe(true)
    expect(isReportOverdue({ status: 'RESOLVED', elapsedMinutes: 5000 })).toBe(false)
  })
})

describe('report action errors', () => {
  function apiError(status: number, code: string) {
    return new AxiosError('failed', String(status), undefined, undefined, {
      status,
      statusText: '',
      headers: {},
      config: { headers: new AxiosHeaders() },
      data: { status, code },
    })
  }

  it('maps the moderation error codes to admin copy', () => {
    expect(reportActionErrorKey(apiError(409, 'report.alreadyClosed'))).toBe('admin.reports.errors.alreadyClosed')
    expect(reportActionErrorKey(apiError(409, 'report.target.versionChanged'))).toBe('admin.reports.errors.versionChanged')
    expect(reportActionErrorKey(apiError(403, 'admin.suspend.admin'))).toBe('admin.reports.errors.suspendAdmin')
    expect(reportActionErrorKey(apiError(400, 'something.else'))).toBeNull()
  })

  it('treats any 409 as a stale view that needs a refresh', () => {
    expect(isReportConflict(apiError(409, 'common.concurrentUpdate'))).toBe(true)
    expect(isReportConflict(apiError(400, 'report.actions.required'))).toBe(false)
    expect(isReportConflict(new Error('network'))).toBe(false)
  })
})
