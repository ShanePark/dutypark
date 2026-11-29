import { adminApiClient as adminClient } from './client'
import type { PageResponse } from '@/types'
import type {
  AdminActionLog,
  AdminMemberDetail,
  AdminMemberListItem,
  AdminMemberListParams,
  AdminMemberSession,
  AdminMemberSummary,
} from '@/types/adminMembers'


function listParams(params: AdminMemberListParams): Record<string, unknown> {
  const { q, ...rest } = params
  const query: Record<string, unknown> = {}
  const keyword = q?.trim()
  if (keyword) query.q = keyword
  for (const [key, value] of Object.entries(rest)) {
    if (value !== undefined && value !== null && value !== '') query[key] = value
  }
  return query
}

/** Admin member management (`/admin/api/members`). */
export const adminMembersApi = {
  getMembers(params: AdminMemberListParams, signal?: AbortSignal) {
    return adminClient.get<PageResponse<AdminMemberListItem>>('/members', {
      params: listParams(params),
      signal,
    })
  },

  getSummary() {
    return adminClient.get<AdminMemberSummary>('/members/summary')
  },

  getMember(memberId: number) {
    return adminClient.get<AdminMemberDetail>(`/members/${memberId}`)
  },

  getSessions(memberId: number, page = 0, size = 5) {
    return adminClient.get<PageResponse<AdminMemberSession>>(`/members/${memberId}/sessions`, {
      params: { page, size },
    })
  },

  endSession(memberId: number, sessionId: number) {
    return adminClient.delete(`/members/${memberId}/sessions/${sessionId}`)
  },

  endAllSessions(memberId: number) {
    return adminClient.delete<{ deletedCount: number }>(`/members/${memberId}/sessions`)
  },

  /** Sign-in is refused and every session ends. The reason is required and logged. */
  suspend(memberId: number, reason: string) {
    return adminClient.post(`/members/${memberId}/suspension`, { reason })
  },

  unsuspend(memberId: number) {
    return adminClient.delete(`/members/${memberId}/suspension`)
  },

  getActions(memberId: number, page = 0, size = 20) {
    return adminClient.get<PageResponse<AdminActionLog>>(`/members/${memberId}/actions`, {
      params: { page, size },
    })
  },
}

export default adminMembersApi
