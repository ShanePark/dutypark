import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick, reactive } from 'vue'
import { createHostWrapper, findHostNode, findHostNodes, hostText, mountHostWithBody, triggerHost, type HostNode } from '@/test/hostRenderer'

const mocks = vi.hoisted(() => ({ escape: null as null | (() => void) }))
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key: string, params?: Record<string, unknown>) => params
      ? `${key}(${Object.entries(params).map(([name, value]) => `${name}=${value}`).join(',')})`
      : key,
  }),
}))
vi.mock('@/composables/useEscapeKey', () => ({
  useEscapeKey: (_active: unknown, close: () => void) => { mocks.escape = close },
}))
vi.mock('@lucide/vue', () => {
  const icon = defineComponent({ setup: () => () => h('span') })
  return { X: icon, Crown: icon }
})
vi.mock('@/components/common/ProfileAvatar.vue', () => ({
  default: defineComponent({
    props: ['memberId', 'name', 'size'],
    setup: props => () => h('profile-avatar', { memberId: props.memberId, name: props.name, size: props.size }),
  }),
}))

const { default: TodoParticipantsSheet } = await import('./TodoParticipantsSheet.vue')

const participants = [
  { key: 'p-9', id: 9, name: 'Owner', hasProfilePhoto: false, profilePhotoVersion: 0, isAuthor: true },
  { key: 'p-1', id: 1, name: 'Me', hasProfilePhoto: false, profilePhotoVersion: 0, isAuthor: false },
  { key: 'p-4', id: 4, name: 'Park', hasProfilePhoto: false, profilePhotoVersion: 0, isAuthor: false },
]

const apps: Array<{ unmount: () => void }> = []
afterEach(() => { apps.splice(0).forEach(app => app.unmount()) })
beforeEach(() => { mocks.escape = null })

async function settle() {
  for (let i = 0; i < 5; i++) await Promise.resolve()
  await nextTick()
}

async function mountSheet() {
  const state = reactive({ open: false, closes: 0 })
  const mounted = mountHostWithBody(createHostWrapper(() => h(TodoParticipantsSheet, {
    open: state.open,
    participants,
    assigneeIds: [9, 4],
    onClose: () => { state.closes += 1 },
  })))
  apps.push(mounted.app)
  state.open = true
  await settle()
  return { body: mounted.body, state }
}

function rows(body: HostNode) {
  return findHostNodes(body, node => node.type === 'li')
}
function classes(node: HostNode) {
  return String(node.props.class ?? '').split(/\s+/)
}
function hasCrown(row: HostNode) {
  return findHostNode(row, node => classes(node).includes('todo-author-crown')) != null
}
function authorLabels(row: HostNode) {
  return findHostNodes(row, node => node.children.some(child => child.type === '#text' && child.text === 'duty.todo.labels.authorBadge'))
}

describe('TodoParticipantsSheet', () => {
  it('lists every participant under a counted title, crowning the author and pilling the assignees', async () => {
    const { body } = await mountSheet()
    const dialog = findHostNode(body, node => node.props.role === 'dialog')!
    expect(hostText(dialog)).toContain('duty.todo.labels.participantsCount(count=3)')
    expect(rows(body).map(row => findHostNode(row, node => node.type === 'profile-avatar')!.props.memberId)).toEqual([9, 1, 4])
    expect(rows(body).map(row => [
      hasCrown(row),
      hostText(row).includes('duty.todo.labels.assignedBadge'),
    ])).toEqual([[true, true], [false, false], [false, true]])
    expect(rows(body).map(row => findHostNode(row, node => node.type === 'profile-avatar')!.props.size)).toEqual(['md', 'md', 'md'])
  })

  it('announces the author only to screen readers instead of a visible pill', async () => {
    const { body } = await mountSheet()
    expect(rows(body).map(row => authorLabels(row).map(label => classes(label).includes('sr-only')))).toEqual([[true], [], []])
  })

  it('closes from the close button, Escape and an outside click', async () => {
    const { body, state } = await mountSheet()
    triggerHost(findHostNode(body, node => node.type === 'button' && node.props['aria-label'] === 'common.actions.close')!, 'onClick')
    mocks.escape?.()
    triggerHost(findHostNode(body, node => String(node.props.class ?? '').includes('todo-participants-sheet-overlay'))!, 'onClick', { stopPropagation: () => {} })
    expect(state.closes).toBe(3)
  })
})
