import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { nextTick, reactive } from 'vue'
import { findHostNode, mountHost, triggerHost } from '@/test/hostRenderer'

const notificationStore = reactive({
  hasUnread: true,
  unreadCountDisplay: '1',
  recentNotifications: [{ id: 'a', isRead: false }],
  fetchRecentNotifications: vi.fn(async () => true),
  markAllAsRead: vi.fn(async () => {}),
  startPolling: vi.fn(),
  stopPolling: vi.fn(),
})
const authStore = reactive({ isLoggedIn: true, isImpersonating: false })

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
  authStore.isImpersonating = false
})
afterEach(() => { apps.splice(0).forEach(app => app.unmount()) })

describe('NotificationBell close policy', () => {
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
