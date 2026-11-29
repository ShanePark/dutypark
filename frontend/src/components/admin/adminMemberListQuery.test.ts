import { describe, expect, it } from 'vitest'
import {
  DEFAULT_MEMBER_LIST_STATE,
  clearMemberListFilters,
  effectiveSortDirection,
  hasMemberListFilters,
  memberPageWindow,
  parseMemberListQuery,
  parseOpenMemberId,
  toMemberListParams,
  toMemberListQuery,
  toggleMemberSort,
} from './adminMemberListQuery'

describe('admin member list URL state', () => {
  it('opens on the most recently active members, 20 per page', () => {
    expect(parseMemberListQuery({})).toEqual(DEFAULT_MEMBER_LIST_STATE)
    expect(DEFAULT_MEMBER_LIST_STATE).toMatchObject({ sort: 'LAST_ACTIVE', page: 0, size: 20, q: '' })
    expect(toMemberListQuery(DEFAULT_MEMBER_LIST_STATE)).toEqual({})
  })

  it('round-trips search, sort, filters, page and page size', () => {
    const query = {
      q: 'kim',
      sort: 'NAME',
      dir: 'DESC',
      status: 'SUSPENDED',
      login: 'APPLE',
      team: 'no',
      active: '30',
      joined: '2026-11-23',
      page: '3',
      size: '50',
    }
    const state = parseMemberListQuery(query)

    expect(state).toEqual({
      q: 'kim',
      sort: 'NAME',
      direction: 'DESC',
      status: 'SUSPENDED',
      loginMethod: 'APPLE',
      hasTeam: false,
      activeWithinDays: 30,
      joinedSince: '2026-11-23',
      page: 2,
      size: 50,
    })
    expect(toMemberListQuery(state)).toEqual(query)
  })

  it('ignores values the API would reject', () => {
    expect(parseMemberListQuery({
      sort: 'EMAIL',
      dir: 'sideways',
      status: 'BANNED',
      login: 'GOOGLE',
      team: 'maybe',
      active: '999',
      joined: '23/11/2026',
      page: '-1',
      size: '7',
    })).toEqual(DEFAULT_MEMBER_LIST_STATE)
  })

  it('omits the default direction so the URL stays short', () => {
    const state = { ...DEFAULT_MEMBER_LIST_STATE, sort: 'NAME' as const, direction: 'ASC' as const }
    expect(toMemberListQuery(state)).toEqual({ sort: 'NAME' })
  })

  it('reads the open member id', () => {
    expect(parseOpenMemberId({ member: '42' })).toBe(42)
    expect(parseOpenMemberId({ member: 'x' })).toBeNull()
    expect(parseOpenMemberId({})).toBeNull()
  })
})

describe('admin member sort', () => {
  it('defaults to newest first for activity and signup, and A to Z for names', () => {
    expect(effectiveSortDirection({ sort: 'LAST_ACTIVE', direction: null })).toBe('DESC')
    expect(effectiveSortDirection({ sort: 'JOINED', direction: null })).toBe('DESC')
    expect(effectiveSortDirection({ sort: 'NAME', direction: null })).toBe('ASC')
  })

  it('flips the direction when the active column is chosen again', () => {
    const byName = toggleMemberSort({ ...DEFAULT_MEMBER_LIST_STATE, page: 4 }, 'NAME')
    expect(byName).toMatchObject({ sort: 'NAME', direction: null, page: 0 })
    expect(toggleMemberSort(byName, 'NAME')).toMatchObject({ sort: 'NAME', direction: 'DESC' })
    expect(toggleMemberSort(toggleMemberSort(byName, 'NAME'), 'NAME')).toMatchObject({ direction: 'ASC' })
  })
})

describe('admin member API params', () => {
  it('sends the sort, the direction and only the filters that are set', () => {
    expect(toMemberListParams(DEFAULT_MEMBER_LIST_STATE)).toEqual({
      q: undefined,
      sort: 'LAST_ACTIVE',
      direction: 'DESC',
      status: undefined,
      loginMethod: undefined,
      hasTeam: undefined,
      activeWithinDays: undefined,
      joinedSince: undefined,
      page: 0,
      size: 20,
    })
  })
})

describe('admin member filters', () => {
  it('knows when a search or a filter narrows the list', () => {
    expect(hasMemberListFilters(DEFAULT_MEMBER_LIST_STATE)).toBe(false)
    expect(hasMemberListFilters({ ...DEFAULT_MEMBER_LIST_STATE, q: ' ' })).toBe(false)
    expect(hasMemberListFilters({ ...DEFAULT_MEMBER_LIST_STATE, q: 'kim' })).toBe(true)
    expect(hasMemberListFilters({ ...DEFAULT_MEMBER_LIST_STATE, hasTeam: false })).toBe(true)
    expect(hasMemberListFilters({ ...DEFAULT_MEMBER_LIST_STATE, sort: 'NAME', page: 2 })).toBe(false)
  })

  it('clears every filter but keeps the sort and the page size', () => {
    const state = parseMemberListQuery({ q: 'kim', sort: 'NAME', status: 'SUSPENDED', team: 'yes', page: '3', size: '50' })
    expect(clearMemberListFilters(state)).toEqual({ ...DEFAULT_MEMBER_LIST_STATE, sort: 'NAME', size: 50 })
  })
})

describe('admin member page numbers', () => {
  it('lists every page when there are few', () => {
    expect(memberPageWindow(0, 1)).toEqual([0])
    expect(memberPageWindow(2, 5)).toEqual([0, 1, 2, 3, 4])
  })

  it('keeps the first, the last and the neighbours of the current page', () => {
    expect(memberPageWindow(0, 20)).toEqual([0, 1, 2, 'gap', 19])
    expect(memberPageWindow(9, 20)).toEqual([0, 'gap', 8, 9, 10, 'gap', 19])
    expect(memberPageWindow(19, 20)).toEqual([0, 'gap', 17, 18, 19])
  })

  it('shows nothing for an empty result', () => {
    expect(memberPageWindow(0, 0)).toEqual([])
  })
})
