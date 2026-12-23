import { beforeEach, describe, expect, it, vi } from 'vitest'
import { nextTick, reactive } from 'vue'
import { mountHost } from '@/test/hostRenderer'

const mocks = vi.hoisted(() => ({
  prefetch: vi.fn(() => Promise.resolve()),
  authStore: {} as { user: { id: number } | null; isLoggedIn: boolean },
  dashboardApi: { getMyDashboard: vi.fn(), getFriendsDashboard: vi.fn() },
}))

vi.mock('vue-router', () => ({ useRouter: () => ({ push: vi.fn() }) }))
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => key, locale: { value: 'ko' } }) }))
vi.mock('@/stores/auth', () => ({ useAuthStore: () => mocks.authStore }))
vi.mock('@/stores/myCalendar', () => ({ useMyCalendarStore: () => ({ prefetch: mocks.prefetch }) }))
vi.mock('@/api/dashboard', () => ({ dashboardApi: mocks.dashboardApi }))
vi.mock('@/api/member', () => ({ friendApi: {} }))
vi.mock('@/composables/useSwal', () => ({ useSwal: () => ({}) }))
vi.mock('@/utils/date', () => ({ formatDisplayDate: () => '', formatDisplayTime: () => '' }))
vi.mock('@/components/common/ProfileAvatar.vue', () => ({ default: { setup: () => () => null } }))
vi.mock('@/components/common/FittedMemberName.vue', () => ({ default: { setup: () => () => null } }))
vi.mock('@/components/common/FriendSearchModal.vue', () => ({ default: { setup: () => () => null } }))
vi.mock('@/components/intro/IntroSection.vue', () => ({ default: { setup: () => () => null } }))

const { default: DashboardView } = await import('./DashboardView.vue')

function deferred<T>() {
  let resolve!: (value: T) => void
  let reject!: (error: unknown) => void
  const promise = new Promise<T>((done, fail) => { resolve = done; reject = fail })
  return { promise, resolve, reject }
}

async function flush() {
  for (let index = 0; index < 6; index += 1) {
    await Promise.resolve()
    await nextTick()
  }
}

const myDashboard = { member: { id: 1, name: 'Me' }, duty: null, schedules: [] }
const friendsDashboard = { friends: [], pendingRequestsTo: [], pendingRequestsFrom: [] }

describe('own calendar preload', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    mocks.authStore = reactive({ user: { id: 1 }, isLoggedIn: true })
    vi.spyOn(console, 'error').mockImplementation(() => {})
  })

  it('starts after both dashboard requests settle, also when one fails', async () => {
    const mine = deferred<unknown>()
    const friends = deferred<unknown>()
    mocks.dashboardApi.getMyDashboard.mockReturnValue(mine.promise)
    mocks.dashboardApi.getFriendsDashboard.mockReturnValue(friends.promise)
    const { app } = mountHost(DashboardView)

    mine.resolve(myDashboard)
    await flush()
    expect(mocks.prefetch).not.toHaveBeenCalled()

    friends.reject(new Error('unavailable'))
    await flush()
    expect(mocks.prefetch).toHaveBeenCalledTimes(1)
    app.unmount()
  })

  it('does not start after the dashboard was left', async () => {
    const mine = deferred<unknown>()
    mocks.dashboardApi.getMyDashboard.mockReturnValue(mine.promise)
    mocks.dashboardApi.getFriendsDashboard.mockResolvedValue(friendsDashboard)
    const { app } = mountHost(DashboardView)

    app.unmount()
    mine.resolve(myDashboard)
    await flush()

    expect(mocks.prefetch).not.toHaveBeenCalled()
  })

  it('starts after a login on the intro page', async () => {
    mocks.authStore.isLoggedIn = false
    mocks.dashboardApi.getMyDashboard.mockResolvedValue(myDashboard)
    mocks.dashboardApi.getFriendsDashboard.mockResolvedValue(friendsDashboard)
    const { app } = mountHost(DashboardView)
    await flush()
    expect(mocks.prefetch).not.toHaveBeenCalled()

    mocks.authStore.isLoggedIn = true
    await flush()

    expect(mocks.prefetch).toHaveBeenCalledTimes(1)
    app.unmount()
  })
})
