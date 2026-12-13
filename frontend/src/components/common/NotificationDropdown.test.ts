import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick, reactive, ref } from 'vue'
import { findHostNode, findHostNodes, hostText, mountHostWithBody, triggerHost } from '@/test/hostRenderer'

const mocks = vi.hoisted(() => ({
  navigateToNotification: vi.fn(),
  markAsRead: vi.fn(),
  push: vi.fn(),
}))
const store = reactive({
  recentNotifications: [] as unknown[],
  isLoading: false,
  markAsRead: mocks.markAsRead,
  markAllAsRead: vi.fn(),
  triggerFriendsRefresh: vi.fn(),
})

vi.mock('vue-i18n', async original => ({
  ...await original<typeof import('vue-i18n')>(),
  useI18n: () => ({ locale: ref('ko'), t: (key: string) => `t:${key}` }),
}))
vi.mock('vue-router', () => ({ useRouter: () => ({ push: mocks.push }) }))
vi.mock('@/stores/notification', () => ({ useNotificationStore: () => store }))
vi.mock('@/stores/auth', () => ({ useAuthStore: () => ({ isImpersonating: false }) }))
vi.mock('@/composables/useNotificationNavigation', () => ({
  useNotificationNavigation: () => ({ navigateToNotification: mocks.navigateToNotification }),
}))
vi.mock('@/utils/notificationFormatter', () => ({ formatNotificationMessage: () => 'message' }))
vi.mock('@/components/common/NotificationAvatar.vue', () => ({
  default: defineComponent({ setup: () => () => null }),
}))
vi.mock('@/components/team/TeamInviteActions.vue', () => ({
  default: defineComponent({
    props: { notification: { type: Object, required: true } },
    setup: props => () => h('button', { 'data-invite-actions': (props.notification as { id: string }).id }, 'accept'),
  }),
}))

import NotificationDropdown from './NotificationDropdown.vue'

function notification(id: string, type = 'FRIEND_REQUEST') {
  return { id, type, actorId: 1, payload: {}, isRead: false, createdAt: '2026-11-29T10:00:00' }
}

const apps: ReturnType<typeof mountHostWithBody>['app'][] = []
const originalTimezone = process.env.TZ

async function mount() {
  const mounted = mountHostWithBody(NotificationDropdown, { visible: true })
  apps.push(mounted.app)
  await nextTick()
  return mounted.body
}

beforeEach(() => {
  vi.clearAllMocks()
  store.recentNotifications = [notification('invite', 'TEAM_INVITE_RECEIVED'), notification('other')]
})
afterEach(() => {
  apps.splice(0).forEach(app => app.unmount())
  vi.useRealTimers()
  if (originalTimezone === undefined) delete process.env.TZ
  else process.env.TZ = originalTimezone
})

describe('NotificationDropdown', () => {
  it('renders team invitation actions without nesting buttons inside a button', async () => {
    const body = await mount()

    const buttons = findHostNodes(body, node => node.type === 'button')
    for (const button of buttons) {
      expect(findHostNodes(button, node => node !== button && node.type === 'button')).toHaveLength(0)
    }
    expect(findHostNode(body, node => node.props['data-invite-actions'] === 'invite')).not.toBeNull()
  })

  it('still opens a notification from its row button', async () => {
    const body = await mount()
    const rows = findHostNodes(body, node => node.type === 'button' && hostText(node).includes('message'))
    expect(rows).toHaveLength(2)

    triggerHost(rows[1]!, 'onClick')
    await Promise.resolve()
    await Promise.resolve()

    expect(mocks.markAsRead).toHaveBeenCalledWith('other')
    expect(mocks.navigateToNotification).toHaveBeenCalledWith(store.recentNotifications[1], expect.any(Object))
  })

  it('reads offsetless times as Asia/Seoul wall time outside Seoul', async () => {
    process.env.TZ = 'America/Los_Angeles'
    vi.useFakeTimers({ toFake: ['Date'] })
    vi.setSystemTime(new Date('2026-11-29T03:00:00Z'))

    const body = await mount()
    const times = findHostNodes(body, node => String(node.props.class ?? '').includes('notification-item-time'))
    expect(times.map(node => hostText(node).trim())).toEqual(['2시간 전', '2시간 전'])
  })
})
