import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { createPinia, setActivePinia } from 'pinia'
import { authApi } from '@/api/auth'
import type { LoginMember } from '@/types'

const mocks = vi.hoisted(() => ({
  onAuthFailure: null as (() => void) | null,
  onImpersonationExpired: null as (() => void) | null,
  onResponse: null as ((response: unknown) => unknown) | null,
  memberApi: { getMyInfo: vi.fn() },
  friendApi: { getFriends: vi.fn() },
  ddayApi: { getMyDDays: vi.fn() },
  todoApi: { getBoard: vi.fn() },
  scheduleApi: { getSchedules: vi.fn() },
  dutyApi: { getTeam: vi.fn(), getCalendar: vi.fn(), getDuties: vi.fn(), getHolidays: vi.fn() },
}))

vi.mock('@/api/auth', () => ({
  authApi: { logout: vi.fn(), getStatus: vi.fn(), impersonate: vi.fn(), restore: vi.fn() },
}))
vi.mock('@/api/client', () => ({
  default: { interceptors: { response: { use: (handler: (response: unknown) => unknown) => { mocks.onResponse = handler } } } },
  setAuthFailureHandler: (handler: () => void) => { mocks.onAuthFailure = handler },
  setImpersonationHandlers: (_checker: () => boolean, handler: () => void) => { mocks.onImpersonationExpired = handler },
  setSessionChecker: vi.fn(),
  resetRefreshState: vi.fn(),
}))
vi.mock('@/router', () => ({ default: { push: vi.fn(), currentRoute: { value: { fullPath: '/' } } } }))
vi.mock('@/api/member', () => ({ memberApi: mocks.memberApi, friendApi: mocks.friendApi, ddayApi: mocks.ddayApi }))
vi.mock('@/api/todo', () => ({ todoApi: mocks.todoApi }))
vi.mock('@/api/schedule', () => ({ scheduleApi: mocks.scheduleApi }))
vi.mock('@/api/duty', () => ({ dutyApi: mocks.dutyApi }))

const { useAuthStore } = await import('./auth')
const { useMyCalendarStore } = await import('./myCalendar')

const requests = [
  mocks.memberApi.getMyInfo, mocks.friendApi.getFriends, mocks.ddayApi.getMyDDays, mocks.todoApi.getBoard,
  mocks.scheduleApi.getSchedules, mocks.dutyApi.getCalendar, mocks.dutyApi.getDuties, mocks.dutyApi.getHolidays,
]

function makeMember(overrides: Partial<LoginMember> = {}): LoginMember {
  return {
    id: 1, email: null, name: 'Member', teamId: 5, team: null, isAdmin: false,
    isImpersonating: false, originalMemberId: null, ...overrides,
  } as LoginMember
}

function signIn(overrides: Partial<LoginMember> = {}) {
  const auth = useAuthStore()
  auth.setUser(makeMember(overrides))
  auth.isInitialized = true
  return auth
}

function deferred<T>() {
  let resolve!: (value: T) => void
  const promise = new Promise<T>(done => { resolve = done })
  return { promise, resolve }
}

beforeEach(() => {
  vi.useFakeTimers({ toFake: ['Date'], now: new Date(2026, 11, 15, 12) })
  vi.clearAllMocks()
  const values = new Map<string, string>()
  vi.stubGlobal('localStorage', {
    getItem: (key: string) => values.get(key) ?? null,
    setItem: (key: string, value: string) => values.set(key, value),
    removeItem: (key: string) => values.delete(key),
  })
  vi.stubGlobal('document', { cookie: '' })
  setActivePinia(createPinia())
  mocks.memberApi.getMyInfo.mockResolvedValue({ data: { id: 1, name: 'Member', teamId: 5 } })
  mocks.friendApi.getFriends.mockResolvedValue({ data: [{ id: 2, name: 'Friend' }] })
  mocks.ddayApi.getMyDDays.mockResolvedValue({ data: [{ id: 3, title: 'D-Day' }] })
  mocks.todoApi.getBoard.mockResolvedValue({ todo: [{ id: 'a' }], inProgress: [{ id: 'b' }], done: [{ id: 'c' }] })
  mocks.scheduleApi.getSchedules.mockResolvedValue([[{ id: 's' }]])
  mocks.dutyApi.getTeam.mockResolvedValue({ id: 5, name: 'Team', dutyTypes: [] })
  mocks.dutyApi.getCalendar.mockResolvedValue([{ year: 2026, month: 12, day: 1 }])
  mocks.dutyApi.getDuties.mockResolvedValue([{ day: 1, dutyType: 'Day' }])
  mocks.dutyApi.getHolidays.mockResolvedValue([[]])
})

afterEach(() => {
  vi.useRealTimers()
  vi.unstubAllGlobals()
})

describe('own calendar prefetch', () => {
  it('collects everything the calendar needs, and hands it over once', async () => {
    signIn()
    const store = useMyCalendarStore()

    await store.prefetch()

    expect(mocks.dutyApi.getDuties).toHaveBeenCalledWith(1, 2026, 12)
    expect(store.take()).toMatchObject({
      year: 2026,
      month: 12,
      member: { name: 'Member', teamId: 5 },
      team: { id: 5 },
      todos: [{ id: 'a' }, { id: 'b' }],
      dDays: [{ id: 3 }],
      friends: [{ id: 2 }],
      days: [{ day: 1 }],
      duties: [{ dutyType: 'Day' }],
      schedules: [[{ id: 's' }]],
      holidays: [[]],
    })
    expect(store.take()).toBeNull()
  })

  it('asks for no team without one', async () => {
    mocks.memberApi.getMyInfo.mockResolvedValue({ data: { id: 1, name: 'Member', teamId: null } })
    signIn({ teamId: null })
    const store = useMyCalendarStore()

    await store.prefetch()

    expect(mocks.dutyApi.getTeam).not.toHaveBeenCalled()
    expect(store.take()).toMatchObject({ team: null })
  })

  it('joins a running prefetch and does not repeat a finished one', async () => {
    signIn()
    const store = useMyCalendarStore()

    await Promise.all([store.prefetch(), store.prefetch(), store.pending()])
    await store.prefetch()

    for (const request of requests) expect(request).toHaveBeenCalledTimes(1)
  })

  it('waits for a confirmed session', async () => {
    const store = useMyCalendarStore()
    await store.prefetch()

    const auth = signIn()
    auth.isInitialized = false
    await store.prefetch()
    expect(mocks.dutyApi.getDuties).not.toHaveBeenCalled()

    auth.isInitialized = true
    await store.prefetch()
    expect(mocks.dutyApi.getDuties).toHaveBeenCalledTimes(1)
  })

  it('fails silently, keeps nothing partial and does not retry by itself', async () => {
    const consoleError = vi.spyOn(console, 'error').mockImplementation(() => {})
    mocks.dutyApi.getHolidays.mockRejectedValue(new Error('unavailable'))
    signIn()
    const store = useMyCalendarStore()

    await expect(store.prefetch()).resolves.toBeUndefined()

    expect(store.take()).toBeNull()
    expect(consoleError).not.toHaveBeenCalled()
    expect(mocks.dutyApi.getHolidays).toHaveBeenCalledTimes(1)

    mocks.dutyApi.getHolidays.mockResolvedValue([[]])
    await store.prefetch()
    expect(store.take()).not.toBeNull()
    consoleError.mockRestore()
  })

  it('never hands over last month as the current one', async () => {
    signIn()
    const store = useMyCalendarStore()
    await store.prefetch()

    vi.setSystemTime(new Date(2027, 0, 1, 0, 1))
    await store.prefetch()

    expect(mocks.dutyApi.getDuties).toHaveBeenLastCalledWith(1, 2027, 1)
    expect(store.take()).toMatchObject({ year: 2027, month: 1 })

    await store.prefetch()
    vi.setSystemTime(new Date(2027, 1, 1, 0, 1))
    expect(store.take()).toBeNull()
  })

  it('drops an answer that belongs to another account', async () => {
    mocks.memberApi.getMyInfo.mockResolvedValue({ data: { id: 9, name: 'Other', teamId: null } })
    signIn()
    const store = useMyCalendarStore()

    await store.prefetch()

    expect(store.take()).toBeNull()
  })
})

describe('own calendar freshness', () => {
  it('is fresh for five seconds after it completed', async () => {
    signIn()
    const store = useMyCalendarStore()
    await store.prefetch()
    const snapshot = store.take()!

    vi.advanceTimersByTime(4_999)
    expect(store.isFresh(snapshot)).toBe(true)
    vi.advanceTimersByTime(1)
    expect(store.isFresh(snapshot)).toBe(false)
  })

  it('is outdated by an edit on any screen, but not by a read', async () => {
    signIn()
    const store = useMyCalendarStore()
    await store.prefetch()
    const snapshot = store.take()!
    vi.advanceTimersByTime(10)

    mocks.onResponse?.({ config: { method: 'get' } })
    expect(store.isFresh(snapshot)).toBe(true)
    mocks.onResponse?.({ config: { method: 'patch' } })
    expect(store.isFresh(snapshot)).toBe(false)
  })
})

describe('own calendar and account changes', () => {
  const changes: Array<[string, () => unknown]> = [
    ['logout', () => useAuthStore().logout()],
    ['clearAuth', () => useAuthStore().clearAuth()],
    ['an auth failure', () => mocks.onAuthFailure?.()],
    ['account deletion', () => useAuthStore().completeAccountDeletion()],
    ['another member', () => useAuthStore().setUser(makeMember({ id: 2 }))],
    ['impersonation', () => {
      vi.mocked(authApi.impersonate).mockResolvedValue({ expiresIn: 60 } as never)
      vi.mocked(authApi.getStatus).mockResolvedValue(makeMember({ id: 2, isImpersonating: true, originalMemberId: 1 }))
      return useAuthStore().impersonate(2)
    }],
  ]

  it.each(changes)('forgets the calendar on %s', async (_name, change) => {
    signIn()
    const store = useMyCalendarStore()
    await store.prefetch()
    const session = store.session()

    await change()

    expect(store.take()).toBeNull()
    expect(store.session()).not.toBe(session)
  })

  it.each(changes)('drops a late answer after %s', async (_name, change) => {
    signIn()
    const duties = deferred<unknown[]>()
    mocks.dutyApi.getDuties.mockReturnValueOnce(duties.promise)
    const store = useMyCalendarStore()
    const prefetching = store.prefetch()

    await change()
    duties.resolve([])
    await prefetching

    expect(store.take()).toBeNull()
  })

  it.each([
    ['restore', () => {
      vi.mocked(authApi.restore).mockResolvedValue(undefined as never)
      vi.mocked(authApi.getStatus).mockResolvedValue(makeMember({ id: 1 }))
      return useAuthStore().restore()
    }],
    ['an expired impersonation', () => mocks.onImpersonationExpired?.()],
  ])('forgets the impersonated calendar on %s', async (_name, change) => {
    signIn({ id: 2, isImpersonating: true, originalMemberId: 1 })
    mocks.memberApi.getMyInfo.mockResolvedValue({ data: { id: 2, name: 'Impersonated', teamId: null } })
    const store = useMyCalendarStore()
    await store.prefetch()

    await change()

    expect(store.take()).toBeNull()
  })

  it('does not accept a calendar that was open under the previous account', async () => {
    signIn()
    const store = useMyCalendarStore()
    await store.prefetch()
    const session = store.session()
    const snapshot = store.take()!

    store.save(session, snapshot)
    expect(store.take()).toEqual(snapshot)

    useAuthStore().setUser(makeMember({ id: 2 }))
    store.save(session, snapshot)
    expect(store.take()).toBeNull()
  })

  it('keeps the calendar when the same member is confirmed again', async () => {
    signIn()
    const store = useMyCalendarStore()
    await store.prefetch()

    useAuthStore().setUser(makeMember({ name: 'Renamed' }))

    expect(store.take()).not.toBeNull()
  })
})
