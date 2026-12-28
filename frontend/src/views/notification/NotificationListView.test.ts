import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick, reactive, ref } from 'vue'
import { findHostNode, findHostNodes, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'
import source from './NotificationListView.vue?raw'

const mocks = vi.hoisted(() => ({
  getNotifications: vi.fn(),
  confirmAction: vi.fn(),
  showInfo: vi.fn(),
  toastError: vi.fn(),
  deleteAllRead: vi.fn(),
}))
const store = reactive({ unreadCount: 0, fetchUnreadCount: vi.fn() })

vi.mock('vue-i18n', async original => ({
  ...await original<typeof import('vue-i18n')>(),
  useI18n: () => ({ locale: ref('ko'), t: (key: string) => `t:${key}` }),
}))
vi.mock('vue-router', () => ({
  useRoute: () => ({ query: {} }),
  useRouter: () => ({ replace: vi.fn() }),
}))
vi.mock('@/api/notification', () => ({
  notificationApi: {
    getNotifications: mocks.getNotifications,
    markAsRead: vi.fn(),
    markAllAsRead: vi.fn(),
    deleteAllRead: mocks.deleteAllRead,
    deleteNotification: vi.fn(),
  },
}))
vi.mock('@/stores/notification', () => ({ useNotificationStore: () => store }))
vi.mock('@/composables/useNotificationNavigation', () => ({
  useNotificationNavigation: () => ({ navigateToNotification: vi.fn() }),
}))
vi.mock('@/composables/useSwal', () => ({
  useSwal: () => ({
    confirmAction: mocks.confirmAction,
    showInfo: mocks.showInfo,
    toastError: mocks.toastError,
    toastSuccess: vi.fn(),
  }),
}))
vi.mock('@/utils/notificationFormatter', () => ({
  formatNotificationMessage: () => 'message',
  getNotificationActor: () => null,
}))
vi.mock('@/utils/date', async original => ({
  ...await original<typeof import('@/utils/date')>(),
  formatDisplayDateTime: (value: string | Date) => `display:${value instanceof Date ? value.toISOString() : value}`,
}))
vi.mock('@/components/common/PageHeader.vue', () => ({
  default: defineComponent({ setup: (_props, { slots }) => () => h('page-header', slots.default?.()) }),
}))
vi.mock('@/components/common/ProfileAvatar.vue', () => ({
  default: defineComponent({ setup: () => () => null }),
}))
vi.mock('@/components/team/TeamInviteActions.vue', () => ({
  default: defineComponent({
    props: { notification: { type: Object, required: true } },
    emits: ['resolved'],
    setup: (props, { emit }) => () => h('button', {
      'data-invite-actions': (props.notification as { id: string }).id,
      onClick: () => emit('resolved', (props.notification as { id: string }).id),
    }, 'invite-actions'),
  }),
}))

import NotificationListView from './NotificationListView.vue'

function notification(id: string, isRead: boolean) {
  return { id, type: 'FRIEND_REQUEST', actorId: 1, payload: {}, isRead, createdAt: '2026-11-29T10:00:00' }
}

function page(content: unknown[]) {
  return { content, number: 0, totalPages: 1 }
}

const apps: ReturnType<typeof mountHost>['app'][] = []

async function settle() {
  for (let index = 0; index < 5; index++) {
    await Promise.resolve()
    await nextTick()
  }
}

async function mount() {
  const mounted = mountHost(NotificationListView)
  apps.push(mounted.app)
  await settle()
  return mounted.root
}

function buttonsWith(root: HostNode, key: string) {
  return findHostNodes(root, node => node.type === 'button' && hostText(node).includes(key))
}

beforeEach(() => {
  vi.clearAllMocks()
  store.unreadCount = 0
})
afterEach(() => { apps.splice(0).forEach(app => app.unmount()) })

describe('notification list bulk actions', () => {
  it('disables both bulk actions when there is nothing to act on', async () => {
    mocks.getNotifications.mockResolvedValue(page([]))
    const root = await mount()
    const markAll = buttonsWith(root, 't:notifications.list.markAllAsReadShort')
    const deleteRead = buttonsWith(root, 't:notifications.list.deleteReadShort')
    expect(markAll.length).toBeGreaterThan(0)
    expect(deleteRead.length).toBeGreaterThan(0)
    for (const button of [...markAll, ...deleteRead]) expect(button.props.disabled).toBe(true)
  })

  it('enables only the action that has something to act on', async () => {
    mocks.getNotifications.mockResolvedValue(page([notification('a', true)]))
    const root = await mount()
    for (const button of buttonsWith(root, 't:notifications.list.markAllAsReadShort')) expect(button.props.disabled).toBe(true)
    for (const button of buttonsWith(root, 't:notifications.list.deleteReadShort')) expect(button.props.disabled).toBe(false)

    store.unreadCount = 3
    await settle()
    for (const button of buttonsWith(root, 't:notifications.list.markAllAsReadShort')) expect(button.props.disabled).toBe(false)
  })

  it('places the phone bulk actions in the retention notice row', () => {
    const row = source.slice(source.indexOf('notification-phone-actions'))
    expect(source).toMatch(/class="[^"]*notification-phone-actions[^"]*m-only/)
    expect(row.indexOf('retentionNotice')).toBeGreaterThan(-1)
    expect(source).toMatch(/notification-action-btn m-hidden/)
    expect(source).toMatch(/notification-delete-btn m-hidden/)
  })

  it('wraps titles at word boundaries in up to three lines on phones only', () => {
    expect(source).toContain(": 'line-clamp-2 max-sm:line-clamp-3 max-sm:break-words max-sm:break-keep'")
  })
})

describe('notification list states and dates', () => {
  it('shows a retryable error instead of an empty list when loading fails', async () => {
    vi.spyOn(console, 'error').mockImplementation(() => {})
    mocks.getNotifications.mockRejectedValueOnce(new Error('offline'))
    const root = await mount()
    const alert = findHostNode(root, node => node.props.role === 'alert')
    expect(alert).not.toBeNull()
    expect(hostText(root)).not.toContain('t:notifications.common.empty')

    mocks.getNotifications.mockResolvedValueOnce(page([notification('a', false)]))
    const retry = findHostNodes(alert!, node => node.type === 'button')[0]!
    triggerHost(retry, 'onClick')
    await settle()
    expect(mocks.getNotifications).toHaveBeenCalledTimes(2)
    expect(findHostNode(root, node => node.props.role === 'alert')).toBeNull()
  })

  it('keeps both timestamps at full secondary text contrast', () => {
    expect(source).toMatch(/\.notification-list-item-time,\s*\.notification-list-item-date\s*\{\s*color: var\(--dp-text-secondary\);\s*\}/)
  })

  it('exposes a full-size delete target without requiring hover on touch screens', () => {
    const touch = source.match(/@media \(hover: none\), \(pointer: coarse\)\s*\{\s*\.notification-delete-icon-btn\s*\{([^}]+)/)?.[1]
    expect(touch).toContain('opacity: 1')
    expect(touch).toContain('width: 44px')
    expect(touch).toContain('height: 44px')
  })

  it('formats the absolute date with the shared display format', async () => {
    mocks.getNotifications.mockResolvedValue(page([notification('a', false)]))
    const root = await mount()
    expect(hostText(root)).toContain('display:2026-11-29T01:00:00.000Z')
  })

  it('reads offsetless times as Asia/Seoul wall time outside Seoul', async () => {
    const originalTimezone = process.env.TZ
    process.env.TZ = 'America/Los_Angeles'
    vi.useFakeTimers({ toFake: ['Date'] })
    vi.setSystemTime(new Date('2026-11-29T03:00:00Z'))
    try {
      mocks.getNotifications.mockResolvedValue(page([notification('a', false)]))
      const root = await mount()
      const time = findHostNode(root, node => String(node.props.class ?? '').includes('notification-list-item-time'))!
      expect(hostText(time).trim()).toBe('2시간 전')
    } finally {
      vi.useRealTimers()
      if (originalTimezone === undefined) delete process.env.TZ
      else process.env.TZ = originalTimezone
    }
  })
})

describe('notification list row semantics', () => {
  it('never nests interactive buttons inside another button', async () => {
    mocks.getNotifications.mockResolvedValue(page([
      { ...notification('invite', false), type: 'TEAM_INVITE_RECEIVED' },
      notification('other', true),
    ]))
    const root = await mount()

    const buttons = findHostNodes(root, node => node.type === 'button')
    for (const button of buttons) {
      expect(findHostNodes(button, node => node !== button && node.type === 'button')).toHaveLength(0)
    }
    expect(buttons.some(node => node.props['aria-label'] === 't:common.actions.delete')).toBe(true)
    expect(findHostNode(root, node => node.props['data-invite-actions'] === 'invite')).not.toBeNull()
  })

  it('keeps the hover-revealed delete button visible on keyboard focus', () => {
    expect(source).toMatch(/\.notification-delete-icon-btn:focus-visible[^{]*\{[^}]*opacity:\s*1/)
  })
})

describe('notification list team invitations', () => {
  it('offers invitation actions on read and unread team invitations only', async () => {
    mocks.getNotifications.mockResolvedValue(page([
      { ...notification('invite-read', true), type: 'TEAM_INVITE_RECEIVED' },
      { ...notification('invite-unread', false), type: 'TEAM_INVITE_RECEIVED' },
      notification('other', false),
    ]))
    const root = await mount()

    const actions = findHostNodes(root, node => node.props['data-invite-actions'] !== undefined)
    expect(actions.map(node => node.props['data-invite-actions'])).toEqual(['invite-read', 'invite-unread'])
  })

  it('removes an invitation from the list once it is resolved', async () => {
    mocks.getNotifications.mockResolvedValue(page([
      { ...notification('invite', false), type: 'TEAM_INVITE_RECEIVED' },
      notification('other', false),
    ]))
    const root = await mount()

    triggerHost(findHostNode(root, node => node.props['data-invite-actions'] === 'invite')!, 'onClick')
    await settle()

    expect(findHostNode(root, node => node.props['data-invite-actions'] === 'invite')).toBeNull()
    const items = findHostNodes(root, node => String(node.props.class ?? '').split(/\s+/).includes('notification-list-item'))
    expect(items).toHaveLength(1)
  })

  it('keeps a read invitation in the list after deleting read notifications', async () => {
    mocks.getNotifications.mockResolvedValue(page([
      { ...notification('invite', true), type: 'TEAM_INVITE_RECEIVED' },
      notification('read', true),
      notification('unread', false),
    ]))
    mocks.confirmAction.mockResolvedValue(true)
    mocks.deleteAllRead.mockResolvedValue({ count: 1 })
    const root = await mount()

    triggerHost(buttonsWith(root, 't:notifications.list.deleteReadShort')[0]!, 'onClick')
    await settle()

    // The server keeps a pending invitation, so the list must not hide it until the next reload.
    expect(mocks.deleteAllRead).toHaveBeenCalledOnce()
    expect(findHostNodes(root, node => node.props['data-invite-actions'] !== undefined)
      .map(node => node.props['data-invite-actions'])).toEqual(['invite'])
    const items = findHostNodes(root, node => String(node.props.class ?? '').split(/\s+/).includes('notification-list-item'))
    expect(items).toHaveLength(2)
  })
})
