import { afterEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h } from 'vue'
import { findHostNode, mountHost } from '@/test/hostRenderer'
import type { NotificationDto } from '@/types'

vi.mock('@/components/common/ProfileAvatar.vue', () => ({
  default: defineComponent({
    props: ['memberId', 'name', 'size'],
    setup: props => () => h('profile-avatar', { memberId: props.memberId, name: props.name, size: props.size }),
  }),
}))

const { default: NotificationAvatar } = await import('./NotificationAvatar.vue')

const apps: ReturnType<typeof mountHost>['app'][] = []
afterEach(() => { apps.splice(0).forEach(app => app.unmount()) })

function render(notification: NotificationDto, size: 'sm' | 'md') {
  const mounted = mountHost(NotificationAvatar, { notification, size })
  apps.push(mounted.app)
  return mounted.root
}

const reportReviewed = {
  id: 'r',
  type: 'REPORT_REVIEWED',
  referenceType: 'REPORT',
  referenceId: null,
  actorId: null,
  payload: { version: 1, outcome: 'RESOLVED' },
  isRead: false,
  createdAt: '2026-11-29T10:00:00',
} as NotificationDto

const friendAccepted = {
  id: 'f',
  type: 'FRIEND_REQUEST_ACCEPTED',
  referenceType: 'FRIEND_REQUEST',
  referenceId: null,
  actorId: 7,
  payload: { version: 1, actor: { name: '김철수', hasProfilePhoto: false, profilePhotoVersion: 0 } },
  isRead: false,
  createdAt: '2026-11-29T10:00:00',
} as NotificationDto

describe('NotificationAvatar', () => {
  it('shows a decorative tinted system icon at the avatar size for actorless notifications', () => {
    const root = render(reportReviewed, 'md')
    expect(findHostNode(root, node => node.type === 'profile-avatar')).toBeNull()
    const circle = findHostNode(root, node => String(node.props.class ?? '').includes('rounded-full'))!
    expect(circle.props['aria-hidden']).toBe('true')
    expect(String(circle.props.class)).toContain('w-9 h-9')
    expect(String(circle.props.class)).toContain('bg-dp-success-soft text-dp-success')
    expect(findHostNode(circle, node => node.type === 'svg')).not.toBeNull()
  })

  it('matches the small avatar size in the dropdown', () => {
    const root = render(reportReviewed, 'sm')
    const circle = findHostNode(root, node => String(node.props.class ?? '').includes('rounded-full'))!
    expect(String(circle.props.class)).toContain('w-6 h-6 sm:w-8 sm:h-8')
  })

  it('keeps the actor profile avatar for member-sent notifications', () => {
    const root = render(friendAccepted, 'sm')
    const avatar = findHostNode(root, node => node.type === 'profile-avatar')!
    expect(avatar.props).toMatchObject({ memberId: 7, name: '김철수', size: 'sm' })
  })
})
