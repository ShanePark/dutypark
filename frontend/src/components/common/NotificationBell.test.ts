import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { nextTick, reactive } from 'vue'
import { findHostNode, hostFocusedNode, mountHost, triggerHost } from '@/test/hostRenderer'

const notificationStore = reactive({
  hasUnread: true,
  unreadCountDisplay: '1',
  recentNotifications: [{ id: 'a', isRead: false }],
  fetchRecentNotifications: vi.fn(async () => true),
  markAllAsRead: vi.fn(async () => {}),
  startPolling: vi.fn(),
  stopPolling: vi.fn(),
})
const authStore = reactive({ isInitialized: true, isLoggedIn: true, isImpersonating: false })

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => key }) }))
vi.mock('@/stores/notification', () => ({ useNotificationStore: () => notificationStore }))
vi.mock('@/stores/auth', () => ({ useAuthStore: () => authStore }))

const { default: NotificationBell } = await import('./NotificationBell.vue')

const apps: ReturnType<typeof mountHost>['app'][] = []

async function settle() {
  for (let index = 0; index < 5; index++) {
    await Promise.resolve()
    await nextTick()
  }
}

async function openThenClose() {
  const mounted = mountHost(NotificationBell)
  apps.push(mounted.app)
  const bell = findHostNode(mounted.root, node => node.type === 'button')!
  triggerHost(bell, 'onClick')
  await settle()
  triggerHost(bell, 'onClick')
  await settle()
}

beforeEach(() => {
  vi.clearAllMocks()
  authStore.isInitialized = true
  authStore.isLoggedIn = true
  authStore.isImpersonating = false
})
afterEach(() => { apps.splice(0).forEach(app => app.unmount()) })

describe('NotificationBell close policy', () => {
  it('reports the dialog state and restores focus to the bell on close', async () => {
    const { root, app } = mountHost(NotificationBell)
    apps.push(app)
    const bell = findHostNode(root, node => node.type === 'button')!
    expect(bell.props['aria-haspopup']).toBe('dialog')
    triggerHost(bell, 'onClick')
    await settle()
    expect(bell.props['aria-expanded']).toBe(true)
    triggerHost(bell, 'onClick')
    await settle()
    expect(bell.props['aria-expanded']).toBe(false)
    expect(hostFocusedNode()).toBe(bell)
  })

  it('marks every notification read on close in the member own session', async () => {
    await openThenClose()
    expect(notificationStore.markAllAsRead).toHaveBeenCalledTimes(1)
  })

  it('leaves notifications unread on close while acting as a managed account', async () => {
    authStore.isImpersonating = true
    await openThenClose()
    expect(notificationStore.fetchRecentNotifications).toHaveBeenCalledTimes(1)
    expect(notificationStore.markAllAsRead).not.toHaveBeenCalled()
  })
})

describe('NotificationBell polling', () => {
  function mountBell() {
    const { app } = mountHost(NotificationBell)
    apps.push(app)
    return app
  }

  it('waits for the session check before polling for a cached user', async () => {
    authStore.isInitialized = false
    mountBell()
    await settle()
    expect(notificationStore.startPolling).not.toHaveBeenCalled()

    authStore.isInitialized = true
    await settle()
    expect(notificationStore.startPolling).toHaveBeenCalledTimes(1)
  })

  it('starts polling right away once the session is confirmed', () => {
    mountBell()
    expect(notificationStore.startPolling).toHaveBeenCalledTimes(1)
  })

  it('never polls when the session check ends in guest state', async () => {
    authStore.isInitialized = false
    mountBell()
    authStore.isLoggedIn = false
    authStore.isInitialized = true
    await settle()
    expect(notificationStore.startPolling).not.toHaveBeenCalled()
  })

  it('does not start polling when it unmounts before the session check completes', async () => {
    authStore.isInitialized = false
    const app = mountBell()
    app.unmount()
    apps.pop()
    authStore.isInitialized = true
    await settle()
    expect(notificationStore.startPolling).not.toHaveBeenCalled()
    expect(notificationStore.stopPolling).toHaveBeenCalledTimes(1)
  })
})
