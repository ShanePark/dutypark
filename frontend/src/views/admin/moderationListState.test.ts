import { describe, expect, it } from 'vitest'
import {
  createLatestRequestTracker,
  lastValidPage,
  parseReportListQuery,
  reportListQuery,
} from './moderationListState'

describe('moderation list request state', () => {
  it('accepts only the most recently started request', () => {
    const tracker = createLatestRequestTracker()
    const first = tracker.start()
    const second = tracker.start()

    expect(tracker.isLatest(first)).toBe(false)
    expect(tracker.isLatest(second)).toBe(true)
  })

  it('moves a removed last page back to the final page that still exists', () => {
    expect(lastValidPage(1, 1)).toBe(0)
    expect(lastValidPage(3, 2)).toBe(1)
    expect(lastValidPage(1, 0)).toBe(0)
    expect(lastValidPage(1, 3)).toBe(1)
  })
})

describe('report list URL state', () => {
  it('opens on the waiting queue with no query', () => {
    expect(parseReportListQuery({})).toEqual({ status: 'OPEN', page: 0, reportedMemberId: null })
  })

  it('reads the status, a 1-based page and the reported member filter', () => {
    expect(parseReportListQuery({ status: 'DISMISSED', page: '3', reportedMemberId: '42' }))
      .toEqual({ status: 'DISMISSED', page: 2, reportedMemberId: 42 })
  })

  // A link from member management asks "every report on this member", not just the waiting ones.
  it('shows every status when only a reported member is given', () => {
    expect(parseReportListQuery({ reportedMemberId: '42' }))
      .toEqual({ status: 'ALL', page: 0, reportedMemberId: 42 })
  })

  it('ignores values it cannot use', () => {
    expect(parseReportListQuery({ status: 'BOGUS', page: '-1', reportedMemberId: 'abc' }))
      .toEqual({ status: 'OPEN', page: 0, reportedMemberId: null })
    expect(parseReportListQuery({ status: ['RESOLVED', 'OPEN'], page: '1.5', reportedMemberId: '0' }))
      .toEqual({ status: 'RESOLVED', page: 0, reportedMemberId: null })
  })

  it('writes only the values that differ from the defaults, so the plain URL stays clean', () => {
    expect(reportListQuery({ status: 'OPEN', page: 0, reportedMemberId: null })).toEqual({})
    expect(reportListQuery({ status: 'ALL', page: 1, reportedMemberId: null })).toEqual({ status: 'ALL', page: '2' })
    expect(reportListQuery({ status: 'ALL', page: 0, reportedMemberId: 42 })).toEqual({ reportedMemberId: '42' })
    expect(reportListQuery({ status: 'OPEN', page: 0, reportedMemberId: 42 }))
      .toEqual({ status: 'OPEN', reportedMemberId: '42' })
  })

  it('round-trips through the query', () => {
    const state = { status: 'CANCELED' as const, page: 4, reportedMemberId: 9 }
    expect(parseReportListQuery(reportListQuery(state))).toEqual(state)
  })
})
