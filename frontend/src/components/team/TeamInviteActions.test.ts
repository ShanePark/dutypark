import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { h, nextTick, ref } from 'vue'
import { createHostWrapper, findHostNodes, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'
import type { NotificationDto } from '@/types'

const mocks = vi.hoisted(() => ({
  acceptInvitation: vi.fn(),
  rejectInvitation: vi.fn(),
  checkAuth: vi.fn(),
  removeResolvedNotification: vi.fn(),
  triggerTeamRefresh: vi.fn(),
  toastSuccess: vi.fn(),
  showError: vi.fn(),
}))

vi.mock('vue-i18n', async original => ({
  ...await original<typeof import('vue-i18n')>(),
  useI18n: () => ({ locale: ref('ko'), t: (key: string) => `t:${key}` }),
}))
vi.mock('@/api/team', () => ({
  teamApi: { acceptInvitation: mocks.acceptInvitation, rejectInvitation: mocks.rejectInvitation },
}))
vi.mock('@/stores/auth', () => ({ useAuthStore: () => ({ checkAuth: mocks.checkAuth }) }))
vi.mock('@/stores/notification', () => ({
  useNotificationStore: () => ({
    removeResolvedNotification: mocks.removeResolvedNotification,
    triggerTeamRefresh: mocks.triggerTeamRefresh,
  }),
}))
vi.mock('@/composables/useSwal', () => ({
  useSwal: () => ({ toastSuccess: mocks.toastSuccess, showError: mocks.showError }),
}))

import TeamInviteActions from './TeamInviteActions.vue'

const invitation = {
  id: 'invite-uuid',
  type: 'TEAM_INVITE_RECEIVED',
  referenceType: 'TEAM',
  referenceId: '3',
  actorId: 9,
  payload: {
    version: 1,
    actor: { name: 'Shane', hasProfilePhoto: false, profilePhotoVersion: 0 },
    teamName: '응급실',
  },
  isRead: true,
  createdAt: '2026-12-13T09:00:00',
} as NotificationDto

const apps: ReturnType<typeof mountHost>['app'][] = []
const resolved: string[] = []

async function settle() {
  for (let index = 0; index < 6; index++) {
    await Promise.resolve()
    await nextTick()
  }
}

function mount() {
  const mounted = mountHost(createHostWrapper(() => h(TeamInviteActions, {
    notification: invitation,
    onResolved: (id: string) => resolved.push(id),
  })))
  apps.push(mounted.app)
  return mounted.root
}

function button(root: HostNode, key: string) {
  return findHostNodes(root, node => node.type === 'button' && hostText(node).includes(key))[0]!
}

function click(node: HostNode) {
  const event = { stopPropagation: vi.fn() }
  triggerHost(node, 'onClick', event)
  return event
}

beforeEach(() => {
  vi.clearAllMocks()
  resolved.splice(0)
  mocks.removeResolvedNotification.mockResolvedValue(undefined)
  mocks.checkAuth.mockResolvedValue(undefined)
})
afterEach(() => { apps.splice(0).forEach(app => app.unmount()) })

describe('team invitation actions', () => {
  it('explains what joining shares and offers both decisions even after the notification was read', () => {
    const root = mount()

    expect(hostText(root)).toContain('t:team.invite.disclosure')
    expect(button(root, 't:team.invite.accept').props.disabled).toBe(false)
    expect(button(root, 't:team.invite.reject').props.disabled).toBe(false)
  })

  it('joins the team, refreshes membership, and removes the invitation without opening the notification', async () => {
    mocks.acceptInvitation.mockResolvedValue({ data: '' })
    const root = mount()

    const event = click(button(root, 't:team.invite.accept'))
    await settle()

    expect(event.stopPropagation).toHaveBeenCalled()
    expect(mocks.acceptInvitation).toHaveBeenCalledExactlyOnceWith('invite-uuid')
    expect(mocks.rejectInvitation).not.toHaveBeenCalled()
    expect(mocks.checkAuth).toHaveBeenCalledTimes(1)
    expect(mocks.triggerTeamRefresh).toHaveBeenCalledTimes(1)
    expect(mocks.removeResolvedNotification).toHaveBeenCalledExactlyOnceWith('invite-uuid')
    expect(mocks.toastSuccess).toHaveBeenCalledExactlyOnceWith('t:team.invite.joined')
    expect(resolved).toEqual(['invite-uuid'])
  })

  it('rejects the invitation without touching membership', async () => {
    mocks.rejectInvitation.mockResolvedValue({ data: '' })
    const root = mount()

    click(button(root, 't:team.invite.reject'))
    await settle()

    expect(mocks.rejectInvitation).toHaveBeenCalledExactlyOnceWith('invite-uuid')
    expect(mocks.checkAuth).not.toHaveBeenCalled()
    expect(mocks.triggerTeamRefresh).not.toHaveBeenCalled()
    expect(mocks.removeResolvedNotification).toHaveBeenCalledExactlyOnceWith('invite-uuid')
    expect(mocks.toastSuccess).toHaveBeenCalledExactlyOnceWith('t:team.invite.rejected')
    expect(resolved).toEqual(['invite-uuid'])
  })

  it('keeps the invitation and reports a generic failure when the decision fails', async () => {
    vi.spyOn(console, 'error').mockImplementation(() => {})
    mocks.acceptInvitation.mockRejectedValue(new Error('offline'))
    const root = mount()

    click(button(root, 't:team.invite.accept'))
    await settle()

    expect(mocks.showError).toHaveBeenCalledExactlyOnceWith('t:team.invite.failed')
    expect(mocks.toastSuccess).not.toHaveBeenCalled()
    expect(mocks.removeResolvedNotification).not.toHaveBeenCalled()
    expect(resolved).toEqual([])
    expect(button(root, 't:team.invite.accept').props.disabled).toBe(false)
  })

  it('ignores a second decision while the first is pending', async () => {
    mocks.acceptInvitation.mockReturnValue(new Promise(() => {}))
    const root = mount()

    click(button(root, 't:team.invite.accept'))
    await settle()
    click(button(root, 't:team.invite.reject'))
    await settle()

    expect(button(root, 't:team.invite.accept').props.disabled).toBe(true)
    expect(button(root, 't:team.invite.reject').props.disabled).toBe(true)
    expect(mocks.rejectInvitation).not.toHaveBeenCalled()
  })
})
