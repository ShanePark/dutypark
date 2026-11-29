import { beforeEach, describe, expect, it, vi } from 'vitest'

const { get, post, patch, remove } = vi.hoisted(() => ({
  get: vi.fn(),
  post: vi.fn(),
  patch: vi.fn(),
  remove: vi.fn(),
}))

vi.mock('./client', () => ({ adminApiClient: { get, post, patch, delete: remove } }))

import { adminApi } from './admin'

beforeEach(() => {
  get.mockReset()
  post.mockReset()
  patch.mockReset()
  remove.mockReset()
})

describe('adminApi report management', () => {
  it('defaults the report list to the open queue', () => {
    adminApi.getReports()

    expect(get).toHaveBeenCalledWith('/reports', {
      params: { status: 'OPEN', page: 0, size: 10 },
    })
  })

  it('drops the status parameter for the ALL filter', () => {
    adminApi.getReports('ALL', 2, 20)

    expect(get).toHaveBeenCalledWith('/reports', {
      params: { status: undefined, page: 2, size: 20 },
    })
  })

  it('filters the report list by the reported member', () => {
    adminApi.getReports('ALL', 0, 10, 42)

    expect(get).toHaveBeenCalledWith('/reports', {
      params: { status: undefined, page: 0, size: 10, reportedMemberId: 42 },
    })
  })

  it('closes a report with actions through the resolve endpoint', () => {
    adminApi.resolveReport('report-id', {
      actions: ['DELETE_CONTENT'],
      memo: 'deleted the schedule',
      includeSameTargetOpen: true,
      expectedScheduleVersion: 5,
    })

    expect(post).toHaveBeenCalledWith('/reports/report-id/resolve', {
      actions: ['DELETE_CONTENT'],
      memo: 'deleted the schedule',
      includeSameTargetOpen: true,
      expectedScheduleVersion: 5,
    })
  })

  it('closes a report without action through the dismiss endpoint', () => {
    adminApi.dismissReport('report-id', { reason: 'DUPLICATE', includeSameTargetOpen: false })

    expect(post).toHaveBeenCalledWith('/reports/report-id/dismiss', {
      reason: 'DUPLICATE',
      includeSameTargetOpen: false,
    })
  })

  it('changes a closed decision through the decision endpoint', () => {
    adminApi.changeReportDecision('report-id', { status: 'DISMISSED', dismissReason: 'NOT_VIOLATION', reason: 'misread' })

    expect(post).toHaveBeenCalledWith('/reports/report-id/decision', {
      status: 'DISMISSED',
      dismissReason: 'NOT_VIOLATION',
      reason: 'misread',
    })
  })

  it('saves only the internal memo', () => {
    adminApi.updateReportMemo('report-id', '')

    expect(patch).toHaveBeenCalledWith('/reports/report-id/memo', { memo: '' })
  })

  it('loads the snapshot photo as a blob through the admin client, which refreshes an expired session', () => {
    adminApi.getReportSnapshotPhoto('report-id')

    expect(get).toHaveBeenCalledWith('/reports/report-id/snapshot-photo', { responseType: 'blob' })
  })

  it('no longer exposes the removed status and target endpoints', () => {
    expect('updateReportStatus' in adminApi).toBe(false)
    expect('deleteReportTarget' in adminApi).toBe(false)
  })
})

describe('adminApi inquiry management', () => {
  it('defaults the inquiry list to the open queue', () => {
    adminApi.getInquiries()

    expect(get).toHaveBeenCalledWith('/inquiries', {
      params: { status: 'OPEN', page: 0, size: 10 },
    })
  })

  it('drops the status parameter for the ALL filter', () => {
    adminApi.getInquiries('ALL', 1, 5)

    expect(get).toHaveBeenCalledWith('/inquiries', {
      params: { status: undefined, page: 1, size: 5 },
    })
  })

  it('patches the inquiry status', () => {
    adminApi.updateInquiryStatus('inquiry-id', { status: 'CLOSED' })

    expect(patch).toHaveBeenCalledWith('/inquiries/inquiry-id/status', { status: 'CLOSED' })
  })
})

describe('adminApi member management', () => {
  it('leaves member management to the admin members client', () => {
    for (const name of ['getMembers', 'getMemberDetail', 'getAllRefreshTokens', 'suspendMember', 'unsuspendMember']) {
      expect(adminApi).not.toHaveProperty(name)
    }
  })
})
