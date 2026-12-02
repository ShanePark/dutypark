import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick, reactive } from 'vue'
import { createHostWrapper, findHostNode, findHostNodes, hostFocusedNode, hostText, mountHostWithBody, triggerHost, type HostNode } from '@/test/hostRenderer'

const mocks = vi.hoisted(() => ({
  escape: null as null | (() => void),
  alert: null as null | { toast: boolean },
}))
vi.mock('sweetalert2', () => ({
  default: {
    isVisible: () => mocks.alert != null,
    getPopup: () => mocks.alert ? { classList: { contains: (name: string) => name === 'swal2-toast' && mocks.alert!.toast } } : null,
  },
}))
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key: string, params?: Record<string, unknown>) => params
      ? `${key}(${Object.entries(params).map(([name, value]) => `${name}=${value}`).join(',')})`
      : key,
  }),
}))
vi.mock('@/composables/useEscapeKey', () => ({
  useEscapeKey: (_active: unknown, cancel: () => void) => { mocks.escape = cancel },
}))
vi.mock('@lucide/vue', () => {
  const icon = defineComponent({ setup: () => () => h('span') })
  return { Check: icon, Crown: icon }
})
vi.mock('@/components/common/ProfileAvatar.vue', () => ({
  default: defineComponent({
    props: ['memberId', 'name', 'size'],
    setup: props => () => h('profile-avatar', { memberId: props.memberId, name: props.name, size: props.size }),
  }),
}))

const { default: TodoAssigneeEditor } = await import('./TodoAssigneeEditor.vue')

const participants = [
  { key: 'p-1', id: 1, name: 'Me', hasProfilePhoto: false, profilePhotoVersion: 0, isAuthor: true },
  { key: 'p-7', id: 7, name: 'Kim', hasProfilePhoto: false, profilePhotoVersion: 0, isAuthor: false },
  { key: 'p-3', id: 3, name: 'Lee', hasProfilePhoto: false, profilePhotoVersion: 0, isAuthor: false },
]

const apps: Array<{ unmount: () => void }> = []
afterEach(() => { apps.splice(0).forEach(app => app.unmount()) })
beforeEach(() => {
  mocks.escape = null
  mocks.alert = null
})

async function settle() {
  for (let i = 0; i < 5; i++) await Promise.resolve()
  await nextTick()
}

async function mountEditor(selectedIds = [7]) {
  const state = reactive({
    saving: false,
    saves: [] as number[][],
    cancels: 0,
  })
  // With a body, anything teleported out of the editor would show up there.
  const mounted = mountHostWithBody(createHostWrapper(() => h(TodoAssigneeEditor, {
    participants,
    selectedIds,
    saving: state.saving,
    onSave: (ids: number[]) => { state.saves.push(ids) },
    onCancel: () => { state.cancels += 1 },
  })))
  apps.push(mounted.app)
  await settle()
  return { root: mounted.root, body: mounted.body, state }
}

function rows(root: HostNode) {
  return findHostNodes(root, node => node.type === 'button' && node.props.role === 'checkbox')
}
function checkedNames(root: HostNode) {
  return rows(root).filter(row => row.props['aria-checked'] === true).map(row => hostText(row).replace('duty.todo.labels.authorBadge', '').trim())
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
function buttonWithText(root: HostNode, text: string) {
  return findHostNode(root, node => node.type === 'button' && hostText(node).trim() === text)
}

describe('TodoAssigneeEditor', () => {
  it('renders in place: no dialog, overlay or teleported layer', async () => {
    const { root, body } = await mountEditor()
    expect(body.children).toHaveLength(0)
    expect(findHostNode(root, node => node.props.role === 'dialog' || node.props['aria-modal'] != null)).toBeNull()
    expect(findHostNode(root, node => /overlay|popover|sheet/.test(String(node.props.class ?? '')))).toBeNull()
    expect(hostText(root)).not.toContain('duty.todo.assigneePicker.title')
    expect(hostText(root)).not.toContain('duty.todo.assigneePicker.hint')
  })

  it('lists every participant in order, marks the author and pre-checks the assignees', async () => {
    const { root } = await mountEditor([7])
    expect(rows(root).map(row => findHostNode(row, node => node.type === 'profile-avatar')!.props.memberId)).toEqual([1, 7, 3])
    expect(rows(root).map(hasCrown)).toEqual([true, false, false])
    // The author is announced, not shown as a pill.
    expect(rows(root).map(row => authorLabels(row).map(label => classes(label).includes('sr-only')))).toEqual([[true], [], []])
    expect(checkedNames(root)).toEqual(['Kim'])
    expect(hostText(root)).toContain('duty.todo.assigneePicker.selectedCount(count=1)')
  })

  it('moves focus to the first checkbox when it appears', async () => {
    const { root } = await mountEditor()
    expect(hostFocusedNode()).toBe(rows(root)[0])
  })

  it('toggles locally and saves the whole list once, in participant order', async () => {
    const { root, state } = await mountEditor([7])
    triggerHost(rows(root)[2]!, 'onClick')
    triggerHost(rows(root)[0]!, 'onClick')
    await settle()
    expect(checkedNames(root)).toEqual(['Me', 'Kim', 'Lee'])
    expect(state.saves).toEqual([])
    expect(hostText(root)).toContain('duty.todo.assigneePicker.selectedCount(count=3)')

    triggerHost(buttonWithText(root, 'common.actions.done')!, 'onClick')
    await settle()
    expect(state.saves).toEqual([[1, 7, 3]])
  })

  it('allows unchecking everyone', async () => {
    const { root, state } = await mountEditor([7])
    triggerHost(rows(root)[1]!, 'onClick')
    triggerHost(buttonWithText(root, 'common.actions.done')!, 'onClick')
    await settle()
    expect(state.saves).toEqual([[]])
  })

  it('discards through cancel and Escape', async () => {
    const { root, state } = await mountEditor([7])
    triggerHost(rows(root)[2]!, 'onClick')
    triggerHost(buttonWithText(root, 'common.actions.cancel')!, 'onClick')
    mocks.escape?.()
    await settle()
    expect(state.cancels).toBe(2)
    expect(state.saves).toEqual([])
  })

  it('disables every control while saving and keeps the selection after a failed save', async () => {
    const { root, state } = await mountEditor([7])
    triggerHost(rows(root)[2]!, 'onClick')
    triggerHost(buttonWithText(root, 'common.actions.done')!, 'onClick')
    state.saving = true
    await settle()
    for (const row of rows(root)) expect(row.props.disabled).toBe(true)
    expect(buttonWithText(root, 'common.actions.done')!.props.disabled).toBe(true)
    expect(buttonWithText(root, 'common.actions.cancel')!.props.disabled).toBe(true)
    triggerHost(rows(root)[0]!, 'onClick')
    mocks.escape?.()
    expect(state.cancels).toBe(0)

    state.saving = false
    await settle()
    expect(checkedNames(root)).toEqual(['Kim', 'Lee'])
    expect(rows(root)[0]!.props.disabled).toBe(false)
  })

  it('keeps focus inside the editor while saving disables its controls', async () => {
    const { root, state } = await mountEditor([7])
    state.saving = true
    await settle()
    const editor = byEditorClass(root)
    expect(hostFocusedNode()).toBe(editor)
    expect(editor.props['aria-busy']).toBe('true')
  })

  it('ignores Escape while an alert dialog is open, so dismissing it keeps the selection', async () => {
    const { root, state } = await mountEditor([7])
    triggerHost(rows(root)[2]!, 'onClick')
    mocks.alert = { toast: false }
    mocks.escape?.()
    expect(state.cancels).toBe(0)

    mocks.alert = { toast: true }
    mocks.escape?.()
    expect(state.cancels).toBe(1)
  })

  it('keeps the rows and the footer buttons 44px touch targets on phones', async () => {
    const { root } = await mountEditor()
    for (const row of rows(root)) expect(String(row.props.class)).toContain('min-h-11')
    for (const label of ['common.actions.cancel', 'common.actions.done']) {
      expect(String(buttonWithText(root, label)!.props.class)).toContain('max-sm:min-h-11')
    }
  })
})

function byEditorClass(root: HostNode) {
  return findHostNode(root, node => String(node.props.class ?? '').split(/\s+/).includes('todo-assignee-editor'))!
}
