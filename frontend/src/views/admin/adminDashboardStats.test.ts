import { describe, expect, it } from 'vitest'
import type { AdminMemberSummary } from '@/types/adminMembers'
import { DEFAULT_MEMBER_LIST_STATE, parseMemberListQuery } from '@/components/admin/adminMemberListQuery'
import { MEMBER_STAT_KEYS, applyMemberStat, isMemberStatActive, memberStatValue } from './adminDashboardStats'

const summary: AdminMemberSummary = {
  totalMembers: 120,
  newThisWeek: 4,
  newThisWeekSince: '2026-11-23',
  active7Days: 50,
  active30Days: 80,
  suspended: 1,
  deletionPending: 2,
}

describe('admin member summary stats', () => {
  it('shows the six server aggregates in order', () => {
    expect(MEMBER_STAT_KEYS).toEqual(['total', 'newThisWeek', 'active7Days', 'active30Days', 'suspended', 'deletionPending'])
    expect(MEMBER_STAT_KEYS.map(key => memberStatValue(summary, key))).toEqual([120, 4, 50, 80, 1, 2])
  })

  it('maps each stat to the list filter the contract names', () => {
    const base = { ...DEFAULT_MEMBER_LIST_STATE }
    expect(applyMemberStat(base, 'newThisWeek', summary)).toMatchObject({ joinedSince: '2026-11-23' })
    expect(applyMemberStat(base, 'active7Days', summary)).toMatchObject({ activeWithinDays: 7 })
    expect(applyMemberStat(base, 'active30Days', summary)).toMatchObject({ activeWithinDays: 30 })
    expect(applyMemberStat(base, 'suspended', summary)).toMatchObject({ status: 'SUSPENDED' })
    expect(applyMemberStat(base, 'deletionPending', summary)).toMatchObject({ status: 'DELETION_PENDING' })
  })

  it('replaces the search and other filters so the list count matches the stat', () => {
    const narrowed = parseMemberListQuery({ q: 'kim', team: 'no', login: 'KAKAO', page: '3', sort: 'NAME', size: '50' })
    expect(applyMemberStat(narrowed, 'suspended', summary)).toEqual({
      ...DEFAULT_MEMBER_LIST_STATE,
      sort: 'NAME',
      size: 50,
      status: 'SUSPENDED',
    })
    expect(applyMemberStat(narrowed, 'total', summary)).toEqual({ ...DEFAULT_MEMBER_LIST_STATE, sort: 'NAME', size: 50 })
  })

  it('marks the stat whose filter is the one applied', () => {
    const suspended = applyMemberStat(DEFAULT_MEMBER_LIST_STATE, 'suspended', summary)
    expect(isMemberStatActive(suspended, 'suspended', summary)).toBe(true)
    expect(isMemberStatActive(suspended, 'total', summary)).toBe(false)
    expect(isMemberStatActive(DEFAULT_MEMBER_LIST_STATE, 'total', summary)).toBe(true)
    expect(isMemberStatActive({ ...suspended, q: 'kim' }, 'suspended', summary)).toBe(false)
  })
})
