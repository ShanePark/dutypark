import type { LocationQuery, LocationQueryValue } from 'vue-router'
import type { MemberStatus } from '@/types'
import type {
  AdminLoginMethod,
  AdminMemberListParams,
  AdminMemberSort,
  AdminSortDirection,
} from '@/types/adminMembers'

export const MEMBER_SORTS: readonly AdminMemberSort[] = ['LAST_ACTIVE', 'JOINED', 'NAME']
export const MEMBER_STATUSES: readonly MemberStatus[] = ['ACTIVE', 'SUSPENDED', 'DELETION_PENDING']
export const MEMBER_LOGIN_METHODS: readonly AdminLoginMethod[] = ['EMAIL', 'KAKAO', 'NAVER', 'APPLE']
export const MEMBER_PAGE_SIZES: readonly number[] = [20, 50, 100]

/** The list as the URL describes it. `page` is 0-based; `direction: null` is the sort's default. */
export interface AdminMemberListState {
  q: string
  sort: AdminMemberSort
  direction: AdminSortDirection | null
  status: MemberStatus | null
  loginMethod: AdminLoginMethod | null
  hasTeam: boolean | null
  activeWithinDays: number | null
  joinedSince: string | null
  page: number
  size: number
}

export const DEFAULT_MEMBER_LIST_STATE: Readonly<AdminMemberListState> = Object.freeze({
  q: '',
  sort: 'LAST_ACTIVE',
  direction: null,
  status: null,
  loginMethod: null,
  hasTeam: null,
  activeWithinDays: null,
  joinedSince: null,
  page: 0,
  size: 20,
})

const DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/

function first(value: LocationQueryValue | LocationQueryValue[] | undefined): string | null {
  const raw = Array.isArray(value) ? value[0] : value
  return typeof raw === 'string' ? raw : null
}

function oneOf<T extends string>(value: string | null, options: readonly T[]): T | null {
  return value !== null && (options as readonly string[]).includes(value) ? (value as T) : null
}

function positiveInt(value: string | null): number | null {
  if (value === null || !/^\d+$/.test(value)) return null
  const parsed = Number(value)
  return parsed > 0 ? parsed : null
}

export function parseMemberListQuery(query: LocationQuery): AdminMemberListState {
  const team = first(query.team)
  const active = positiveInt(first(query.active))
  const joined = first(query.joined)
  const size = positiveInt(first(query.size))
  const page = positiveInt(first(query.page))

  return {
    q: first(query.q) ?? '',
    sort: oneOf(first(query.sort), MEMBER_SORTS) ?? DEFAULT_MEMBER_LIST_STATE.sort,
    direction: oneOf(first(query.dir), ['ASC', 'DESC'] as const),
    status: oneOf(first(query.status), MEMBER_STATUSES),
    loginMethod: oneOf(first(query.login), MEMBER_LOGIN_METHODS),
    hasTeam: team === 'yes' ? true : team === 'no' ? false : null,
    activeWithinDays: active !== null && active <= 365 ? active : null,
    joinedSince: joined !== null && DATE_PATTERN.test(joined) ? joined : null,
    page: page === null ? 0 : page - 1,
    size: size !== null && MEMBER_PAGE_SIZES.includes(size) ? size : DEFAULT_MEMBER_LIST_STATE.size,
  }
}

export function defaultSortDirection(sort: AdminMemberSort): AdminSortDirection {
  return sort === 'NAME' ? 'ASC' : 'DESC'
}

export function effectiveSortDirection(state: Pick<AdminMemberListState, 'sort' | 'direction'>): AdminSortDirection {
  return state.direction ?? defaultSortDirection(state.sort)
}

/** Only non-default values go into the URL. The page is 1-based there. */
export function toMemberListQuery(state: AdminMemberListState): Record<string, string> {
  const query: Record<string, string> = {}
  const q = state.q.trim()
  if (q) query.q = q
  if (state.sort !== DEFAULT_MEMBER_LIST_STATE.sort) query.sort = state.sort
  if (state.direction && state.direction !== defaultSortDirection(state.sort)) query.dir = state.direction
  if (state.status) query.status = state.status
  if (state.loginMethod) query.login = state.loginMethod
  if (state.hasTeam !== null) query.team = state.hasTeam ? 'yes' : 'no'
  if (state.activeWithinDays !== null) query.active = String(state.activeWithinDays)
  if (state.joinedSince) query.joined = state.joinedSince
  if (state.page > 0) query.page = String(state.page + 1)
  if (state.size !== DEFAULT_MEMBER_LIST_STATE.size) query.size = String(state.size)
  return query
}

export function toMemberListParams(state: AdminMemberListState): AdminMemberListParams {
  return {
    q: state.q.trim() || undefined,
    sort: state.sort,
    direction: effectiveSortDirection(state),
    status: state.status ?? undefined,
    loginMethod: state.loginMethod ?? undefined,
    hasTeam: state.hasTeam ?? undefined,
    activeWithinDays: state.activeWithinDays ?? undefined,
    joinedSince: state.joinedSince ?? undefined,
    page: state.page,
    size: state.size,
  }
}

export function parseOpenMemberId(query: LocationQuery): number | null {
  return positiveInt(first(query.member))
}

/** A new column sorts in its default direction; the active column flips. */
export function toggleMemberSort(state: AdminMemberListState, sort: AdminMemberSort): AdminMemberListState {
  if (state.sort !== sort) return { ...state, sort, direction: null, page: 0 }
  const flipped: AdminSortDirection = effectiveSortDirection(state) === 'ASC' ? 'DESC' : 'ASC'
  return { ...state, direction: flipped, page: 0 }
}

export function hasMemberListFilters(state: AdminMemberListState): boolean {
  return Boolean(state.q.trim())
    || state.status !== null
    || state.loginMethod !== null
    || state.hasTeam !== null
    || state.activeWithinDays !== null
    || state.joinedSince !== null
}

export function clearMemberListFilters(state: AdminMemberListState): AdminMemberListState {
  return { ...DEFAULT_MEMBER_LIST_STATE, sort: state.sort, direction: state.direction, size: state.size }
}

/**
 * 0-based page indexes for numbered pagination: the first and last pages, the current page
 * and its neighbours, with `gap` where pages are skipped. A gap never hides a single page.
 */
export function memberPageWindow(current: number, totalPages: number): Array<number | 'gap'> {
  if (totalPages <= 0) return []
  if (totalPages <= 7) return Array.from({ length: totalPages }, (_, index) => index)

  const last = totalPages - 1
  const pages = new Set([0, last, current - 1, current, current + 1])
  if (current <= 1) pages.add(2)
  if (current >= last - 1) pages.add(last - 2)

  const sorted = [...pages].filter(page => page >= 0 && page <= last).sort((a, b) => a - b)
  const result: Array<number | 'gap'> = []
  sorted.forEach((page, index) => {
    const previous = sorted[index - 1]
    if (previous !== undefined && page - previous === 2) result.push(previous + 1)
    else if (previous !== undefined && page - previous > 2) result.push('gap')
    result.push(page)
  })
  return result
}
