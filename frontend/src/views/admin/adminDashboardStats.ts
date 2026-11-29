import type { AdminMemberSummary } from '@/types/adminMembers'
import {
  clearMemberListFilters,
  type AdminMemberListState,
} from '@/components/admin/adminMemberListQuery'

export type AdminMemberStatKey =
  | 'total'
  | 'newThisWeek'
  | 'active7Days'
  | 'active30Days'
  | 'suspended'
  | 'deletionPending'

export const MEMBER_STAT_KEYS: readonly AdminMemberStatKey[] = [
  'total',
  'newThisWeek',
  'active7Days',
  'active30Days',
  'suspended',
  'deletionPending',
]

export function memberStatValue(summary: AdminMemberSummary, key: AdminMemberStatKey): number {
  switch (key) {
    case 'total': return summary.totalMembers
    case 'newThisWeek': return summary.newThisWeek
    case 'active7Days': return summary.active7Days
    case 'active30Days': return summary.active30Days
    case 'suspended': return summary.suspended
    case 'deletionPending': return summary.deletionPending
  }
}

/** A stat replaces the search and every filter, so the list total matches the stat. */
export function applyMemberStat(
  state: AdminMemberListState,
  key: AdminMemberStatKey,
  summary: AdminMemberSummary,
): AdminMemberListState {
  const cleared = clearMemberListFilters(state)
  switch (key) {
    case 'total': return cleared
    case 'newThisWeek': return { ...cleared, joinedSince: summary.newThisWeekSince }
    case 'active7Days': return { ...cleared, activeWithinDays: 7 }
    case 'active30Days': return { ...cleared, activeWithinDays: 30 }
    case 'suspended': return { ...cleared, status: 'SUSPENDED' }
    case 'deletionPending': return { ...cleared, status: 'DELETION_PENDING' }
  }
}

export function isMemberStatActive(
  state: AdminMemberListState,
  key: AdminMemberStatKey,
  summary: AdminMemberSummary,
): boolean {
  const expected = applyMemberStat(state, key, summary)
  return state.q.trim() === expected.q
    && state.status === expected.status
    && state.loginMethod === expected.loginMethod
    && state.hasTeam === expected.hasTeam
    && state.activeWithinDays === expected.activeWithinDays
    && state.joinedSince === expected.joinedSince
}
