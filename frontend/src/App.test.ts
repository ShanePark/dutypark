import { beforeEach, describe, expect, it, vi } from 'vitest'
import { nextTick, reactive } from 'vue'
import { mountHost } from '@/test/hostRenderer'

const mocks = vi.hoisted(() => ({
  prefetch: vi.fn(() => Promise.resolve()),
  authStore: {} as { user: { id: number } | null; isLoggedIn: boolean; isInitialized: boolean; initialize: () => Promise<void> },
  route: {} as { name?: string; path: string; params: { id?: string } },
}))

vi.mock('vue-router', () => ({ useRoute: () => mocks.route }))
vi.mock('@/stores/auth', () => ({ useAuthStore: () => mocks.authStore }))
vi.mock('@/stores/contentFilter', () => ({ useContentFilterStore: () => ({ load: vi.fn() }) }))
vi.mock('@/stores/myCalendar', () => ({ useMyCalendarStore: () => ({ prefetch: mocks.prefetch }) }))
vi.mock('@/composables/usePushNotification', () => ({
  usePushNotification: () => ({
    prepareServiceWorker: vi.fn(), checkSupport: vi.fn(), isSupported: { value: false },
  }),
}))
vi.mock('@/components/layout/AppLayout.vue', () => ({ default: { setup: () => () => null } }))

const { default: App } = await import('./App.vue')

function go(name: string, path: string, params: { id?: string } = {}) {
  Object.assign(mocks.route, { name, path, params })
}

describe('own calendar preload', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    mocks.route = reactive({ name: undefined, path: '/', params: {} })
    mocks.authStore = reactive({
      user: { id: 1 }, isLoggedIn: true, isInitialized: false, initialize: () => Promise.resolve(),
    })
  })

  it('starts on the landing page once the session is confirmed', async () => {
    const { app } = mountHost(App)
    expect(mocks.prefetch).not.toHaveBeenCalled()

    mocks.authStore.isInitialized = true
    go('todo', '/todo')
    await nextTick()

    expect(mocks.prefetch).toHaveBeenCalledTimes(1)
    app.unmount()
  })

  it.each([
    ['the dashboard, which starts it after its own requests', 'dashboard', '/', {}],
    ['the own calendar, which loads itself', 'duty', '/duty/1', { id: '1' }],
  ])('leaves it to %s', async (_name, name, path, params) => {
    mocks.authStore.isInitialized = true
    const { app } = mountHost(App)

    go(name, path, params)
    await nextTick()
    expect(mocks.prefetch).not.toHaveBeenCalled()

    // Leaving the calendar without a complete snapshot needs a new one.
    go('todo', '/todo')
    await nextTick()
    expect(mocks.prefetch).toHaveBeenCalledTimes(1)
    app.unmount()
  })

  it('starts on another member\'s calendar', async () => {
    mocks.authStore.isInitialized = true
    const { app } = mountHost(App)

    go('duty', '/duty/2', { id: '2' })
    await nextTick()

    expect(mocks.prefetch).toHaveBeenCalledTimes(1)
    app.unmount()
  })
})
