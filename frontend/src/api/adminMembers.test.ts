import { beforeEach, describe, expect, it, vi } from 'vitest'

const { get, post, remove } = vi.hoisted(() => ({
  get: vi.fn(),
  post: vi.fn(),
  remove: vi.fn(),
}))

// The shared admin client (base path, cookies, session refresh) is covered in client.test.ts.
vi.mock('./client', () => ({ adminApiClient: { get, post, delete: remove } }))

import { adminMembersApi } from './adminMembers'

beforeEach(() => {
  get.mockReset()
  post.mockReset()
  remove.mockReset()
})

describe('adminMembersApi', () => {
  it('sends only the list filters that are set', () => {
    const signal = new AbortController().signal
    adminMembersApi.getMembers({ q: 'kim', sort: 'NAME', direction: 'ASC', hasTeam: false, page: 2, size: 50 }, signal)

    expect(get).toHaveBeenCalledWith('/members', {
      params: { q: 'kim', sort: 'NAME', direction: 'ASC', hasTeam: false, page: 2, size: 50 },
      signal,
    })
  })

  it('drops a blank search', () => {
    adminMembersApi.getMembers({ q: '  ', status: 'SUSPENDED', activeWithinDays: 7, joinedSince: '2026-11-23', loginMethod: 'APPLE', page: 0, size: 20 })

    expect(get).toHaveBeenCalledWith('/members', {
      params: { status: 'SUSPENDED', activeWithinDays: 7, joinedSince: '2026-11-23', loginMethod: 'APPLE', page: 0, size: 20 },
      signal: undefined,
    })
  })

  it('reads the server summary, the detail, the sessions and the action history', () => {
    adminMembersApi.getSummary()
    adminMembersApi.getMember(42)
    adminMembersApi.getSessions(42, 1, 20)
    adminMembersApi.getActions(42, 0)

    expect(get).toHaveBeenNthCalledWith(1, '/members/summary')
    expect(get).toHaveBeenNthCalledWith(2, '/members/42')
    expect(get).toHaveBeenNthCalledWith(3, '/members/42/sessions', { params: { page: 1, size: 20 } })
    expect(get).toHaveBeenNthCalledWith(4, '/members/42/actions', { params: { page: 0, size: 20 } })
  })

  it('defaults the session page to the five most recent', () => {
    adminMembersApi.getSessions(42)

    expect(get).toHaveBeenCalledWith('/members/42/sessions', { params: { page: 0, size: 5 } })
  })

  it('ends one session or all of them', () => {
    adminMembersApi.endSession(42, 12)
    adminMembersApi.endAllSessions(42)

    expect(remove).toHaveBeenNthCalledWith(1, '/members/42/sessions/12')
    expect(remove).toHaveBeenNthCalledWith(2, '/members/42/sessions')
  })

  it('suspends with a reason and lifts a suspension', () => {
    adminMembersApi.suspend(42, '반복적인 스팸')
    adminMembersApi.unsuspend(42)

    expect(post).toHaveBeenCalledWith('/members/42/suspension', { reason: '반복적인 스팸' })
    expect(remove).toHaveBeenCalledWith('/members/42/suspension')
  })
})
