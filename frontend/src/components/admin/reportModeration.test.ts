import { describe, expect, it } from 'vitest'
import { AxiosError, AxiosHeaders } from 'axios'
import type { AdminReportDetailDto, ReportPartyDto } from '@/types/adminModeration'
import {
  buildDecisionRequest,
  buildDismissRequest,
  buildResolveRequest,
  decisionTargetStatus,
  formatElapsedMinutes,
  formatReportElapsed,
  hasDestructiveAction,
  isReportConflict,
  isReportOverdue,
  parseReportSnapshot,
  reportSnapshotPreview,
  reportActionErrorKey,
  reportActionOptions,
  reportTargetRoute,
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

  it('words the wait of an open report and the handling time of a closed one', () => {
    expect(formatReportElapsed({ status: 'OPEN', elapsedMinutes: 45 }, t))
      .toBe('admin.reports.row.waiting:{"elapsed":"admin.reports.elapsed.minutes:{\\"minutes\\":45}"}')
    expect(formatReportElapsed({ status: 'DISMISSED', elapsedMinutes: 150 }, t))
      .toBe('admin.reports.row.handledIn:{"elapsed":"admin.reports.elapsed.hours:{\\"hours\\":2}"}')
  })

  it('has its own phrasing for less than a minute instead of "방금 대기"', () => {
    expect(formatReportElapsed({ status: 'OPEN', elapsedMinutes: 0 }, t)).toBe('admin.reports.row.waitingJustNow:{}')
    expect(formatReportElapsed({ status: 'RESOLVED', elapsedMinutes: 0.5 }, t)).toBe('admin.reports.row.handledJustNow:{}')
    expect(formatReportElapsed({ status: 'CANCELED', elapsedMinutes: 0 }, t)).toBe('admin.reports.row.handledJustNow:{}')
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

describe('parseReportSnapshot', () => {
  it('reads a member snapshot and drops the internal photo version', () => {
    expect(parseReportSnapshot('이름: 홍길동\n프로필 사진: 있음(version 3)')).toEqual([
      { field: 'name', value: '홍길동', valueKey: null },
      { field: 'profilePhoto', value: '있음', valueKey: 'present' },
    ])
    expect(parseReportSnapshot('이름: 홍길동\n프로필 사진: 없음(version 0)')).toEqual([
      { field: 'name', value: '홍길동', valueKey: null },
      { field: 'profilePhoto', value: '없음', valueKey: 'none' },
    ])
  })

  it('reads a member snapshot whose photo line has no version suffix', () => {
    expect(parseReportSnapshot('이름: 홍길동\n프로필 사진: 있음')).toEqual([
      { field: 'name', value: '홍길동', valueKey: null },
      { field: 'profilePhoto', value: '있음', valueKey: 'present' },
    ])
  })

  it('reads a schedule or todo snapshot with attachments', () => {
    expect(parseReportSnapshot('제목: 회의\n내용: 3시 회의실\n첨부: a.png, b.pdf')).toEqual([
      { field: 'title', value: '회의', valueKey: null },
      { field: 'content', value: '3시 회의실', valueKey: null },
      { field: 'attachments', value: 'a.png, b.pdf', valueKey: null },
    ])
  })

  it('localizes a missing attachment list', () => {
    expect(parseReportSnapshot('제목: 회의\n내용: 메모\n첨부: 없음')?.[2]).toEqual(
      { field: 'attachments', value: '없음', valueKey: 'none' },
    )
  })

  it('keeps empty content as an empty value', () => {
    expect(parseReportSnapshot('제목: 회의\n내용: \n첨부: 없음')?.[1]).toEqual(
      { field: 'content', value: '', valueKey: null },
    )
  })

  it('keeps colons inside values verbatim', () => {
    expect(parseReportSnapshot('제목: 회의: 2부\n내용: 시간: 3:30\n첨부: 없음')).toEqual([
      { field: 'title', value: '회의: 2부', valueKey: null },
      { field: 'content', value: '시간: 3:30', valueKey: null },
      { field: 'attachments', value: '없음', valueKey: 'none' },
    ])
  })

  it('keeps multi-line content, including lines that look like labels, inside the content', () => {
    const snapshot = '제목: 회의\n내용: 첫 줄\n제목: 가짜\n이름: 가짜\n첨부: 가짜.png\n\n마지막 줄\n첨부: real.png'
    expect(parseReportSnapshot(snapshot)).toEqual([
      { field: 'title', value: '회의', valueKey: null },
      { field: 'content', value: '첫 줄\n제목: 가짜\n이름: 가짜\n첨부: 가짜.png\n\n마지막 줄', valueKey: null },
      { field: 'attachments', value: 'real.png', valueKey: null },
    ])
  })

  it('keeps an unrecognised photo value verbatim', () => {
    expect(parseReportSnapshot('이름: 홍길동\n프로필 사진: 알 수 없음')?.[1]).toEqual(
      { field: 'profilePhoto', value: '알 수 없음', valueKey: null },
    )
  })

  it.each([
    [''],
    ['자유 형식 텍스트'],
    ['제목: 회의\n첨부: 없음'],
    ['내용: 메모\n첨부: 없음'],
    ['이름: 홍길동'],
    ['이름: 홍길동\n프로필 사진: 있음\n기타: 값'],
    ['Name: Hong\nProfile photo: yes'],
  ])('returns null for text it cannot parse: %j', (snapshot) => {
    expect(parseReportSnapshot(snapshot)).toBeNull()
  })

  it('returns null for a missing snapshot', () => {
    expect(parseReportSnapshot(null)).toBeNull()
    expect(parseReportSnapshot(undefined)).toBeNull()
  })
})

describe('reportSnapshotPreview', () => {
  it('shows only the value of the first-line preview the list receives', () => {
    expect(reportSnapshotPreview('이름: 이동현')).toBe('이동현')
    expect(reportSnapshotPreview('제목: 휴가')).toBe('휴가')
    expect(reportSnapshotPreview('제목: 회의: 2부')).toBe('회의: 2부')
  })

  it('shows the name of a full member snapshot', () => {
    expect(reportSnapshotPreview('이름: 홍길동\n프로필 사진: 있음(version 3)')).toBe('홍길동')
  })

  it('shows the title and a short first-line excerpt of a full content snapshot', () => {
    expect(reportSnapshotPreview('제목: 회의\n내용: 3시 회의실\n둘째 줄\n첨부: 없음')).toBe('회의 · 3시 회의실')
    expect(reportSnapshotPreview(`제목: 회의\n내용: ${'가'.repeat(60)}\n첨부: 없음`)).toBe(`회의 · ${'가'.repeat(40)}…`)
  })

  it('shows only the title when the content is empty', () => {
    expect(reportSnapshotPreview('제목: 휴가\n내용: \n첨부: 없음')).toBe('휴가')
  })

  it.each([
    [''],
    ['자유 형식 텍스트'],
    ['이름: '],
    ['제목:'],
    ['내용: 메모'],
  ])('falls back to the raw text for %j', (preview) => {
    expect(reportSnapshotPreview(preview)).toBe(preview)
  })
})

describe('reportTargetRoute', () => {
  it('opens a member target in member management', () => {
    expect(reportTargetRoute(report({ targetType: 'MEMBER' }))).toEqual({ name: 'admin', query: { member: '42' } })
  })

  it('opens a schedule target on the member calendar', () => {
    expect(reportTargetRoute(report({ targetType: 'SCHEDULE' }))).toEqual({ name: 'duty', params: { id: '42' } })
  })

  it('offers no link for a to-do, which only its owner\'s board and calendar show', () => {
    expect(reportTargetRoute(report({ targetType: 'TODO' }))).toBeNull()
  })

  it('offers no link once the member is gone', () => {
    expect(reportTargetRoute(report({ targetType: 'SCHEDULE', reportedMember: null }))).toBeNull()
  })
})
