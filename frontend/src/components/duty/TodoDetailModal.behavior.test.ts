import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick, reactive } from 'vue'
import { createHostWrapper, findHostNode, findHostNodes, hostFocusedNode, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'
import type { TodoStatus } from '@/types'

const mocks = vi.hoisted(() => ({
  confirmAction: vi.fn(),
  showError: vi.fn(),
  listAttachments: vi.fn(),
  replaceAssignees: vi.fn(),
  isPhone: { value: false },
  // The active Escape handlers, most recent last, as useEscapeKey keeps them.
  escapeStack: [] as Array<() => void>,
}))
vi.mock('sweetalert2', () => ({ default: { isVisible: () => false, getPopup: () => null } }))
vi.mock('@/composables/useEscapeKey', async () => {
  const { onUnmounted, watch } = await import('vue')
  const remove = (handler: () => void) => {
    const index = mocks.escapeStack.indexOf(handler)
    if (index > -1) mocks.escapeStack.splice(index, 1)
  }
  return {
    useEscapeKey: (active: { value: boolean }, handler: () => void) => {
      watch(() => active.value, (on) => {
        remove(handler)
        if (on) mocks.escapeStack.push(handler)
      }, { immediate: true })
      onUnmounted(() => remove(handler))
    },
  }
})
function pressEscape() {
  mocks.escapeStack.at(-1)?.()
}
vi.mock('@/i18n', () => ({ translateGlobal: (key: string) => key, getCurrentLocale: () => 'ko' }))
// The key, then any parameters, so the tests can read what each message is given.
const translate = (key: string, params?: Record<string, unknown>) => params
  ? `${key}(${Object.entries(params).map(([name, value]) => `${name}=${value}`).join(',')})`
  : key
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: translate, locale: { value: 'ko' } }) }))
vi.mock('@/composables/useSwal', () => ({
  useSwal: () => ({ showWarning: vi.fn(), showError: mocks.showError, confirmAction: mocks.confirmAction }),
}))
vi.mock('@/composables/useIsPhone', async () => {
  const { ref } = await import('vue')
  return { useIsPhone: () => ref(mocks.isPhone.value) }
})
vi.mock('@/api/todo', () => ({ todoApi: { replaceAssignees: mocks.replaceAssignees } }))
vi.mock('@/composables/useSaveShortcut', () => ({ useSaveShortcut: () => {} }))
vi.mock('@/api/attachment', () => ({ attachmentApi: { listAttachments: mocks.listAttachments } }))
vi.mock('@lucide/vue', () => {
  const icon = defineComponent({ setup: () => () => h('span') })
  return {
    X: icon, MoreHorizontal: icon, Pencil: icon, Siren: icon, Trash2: icon, List: icon,
    Calendar: icon, Clock: icon, CheckCircle2: icon, ChevronLeft: icon, ChevronRight: icon, Plus: icon, Check: icon, Crown: icon,
  }
})
// Like the real modal, Escape closes it unless something opened later takes the key.
vi.mock('@/components/common/BaseModal.vue', async () => {
  const { toRef } = await import('vue')
  const { useEscapeKey } = await import('@/composables/useEscapeKey')
  return {
    default: defineComponent({
      props: ['isOpen'],
      emits: ['close'],
      setup: (props, { slots, emit }) => {
        useEscapeKey(toRef(props, 'isOpen'), () => emit('close'))
        return () => props.isOpen ? h('dialog', slots.default?.()) : null
      },
    }),
  }
})
for (const path of [
  '@/components/common/AttachmentGrid.vue',
  '@/components/common/CharacterCounter.vue',
  '@/components/common/SaveShortcutHint.vue',
  '@/components/common/CopyTextButton.vue',
]) {
  vi.doMock(path, () => ({ default: defineComponent({ setup: () => () => null }) }))
}
// These render their props onto a host node so the tests can read what the modal passes down.
for (const [path, tag] of [
  ['@/components/common/DatePickerField.vue', 'date-picker-field'],
  ['@/components/common/FriendTagSelector.vue', 'friend-tag-selector'],
  ['@/components/common/MemberTagChips.vue', 'member-tag-chips'],
  ['@/components/todo/TodoAssigneePicker.vue', 'todo-assignee-picker'],
  ['@/components/todo/TodoParticipantsSheet.vue', 'todo-participants-sheet'],
  ['@/components/common/ProfileAvatar.vue', 'profile-avatar'],
  ['@/components/todo/TodoStatusPicker.vue', 'todo-status-picker'],
  ['@/components/common/OverflowMenu.vue', 'overflow-menu'],
] as const) {
  vi.doMock(path, () => ({
    default: defineComponent({
      inheritAttrs: false,
      setup: (_props, { attrs }) => () => h(tag, Object.fromEntries(
        Object.entries(attrs).map(([key, value]) => [key.replace(/-(\w)/g, (_, c: string) => c.toUpperCase()), value]),
      )),
    }),
  }))
}

vi.doMock('@/components/common/FileUploader.vue', () => ({
  default: defineComponent({
    inheritAttrs: false,
    setup: (_props, { expose, attrs }) => {
      expose({ discardSession: async () => {}, cleanup: () => {} })
      return () => h('file-uploader', attrs)
    },
  }),
}))

const { default: TodoDetailModal } = await import('./TodoDetailModal.vue')

const todo = {
  id: 't1', title: 'Write report', content: '', status: 'TODO' as const, position: 0,
  createdDate: '2026-01-11T10:02:00', dueDate: '2026-04-08', completedDate: null,
  isOverdue: false, hasAttachments: false, isTagged: false, tags: [], owner: 'Me',
  assignees: [], isAssignedToMe: false,
}

type DetailTodo = Omit<typeof todo, 'tags' | 'assignees' | 'status'> & {
  status: TodoStatus
  tags: Array<{ id: number | null; name: string }>
  assignees: Array<{ id: number | null; name: string }>
  taggedByMember?: { id: number | null; name: string } | null
}

const apps: Array<ReturnType<typeof mountHost>['app']> = []
afterEach(() => { apps.splice(0).forEach(app => app.unmount()) })

async function settle() {
  for (let i = 0; i < 10; i++) await Promise.resolve()
  await nextTick()
}
async function mountDetail(startInEditMode = false, extraProps: Record<string, unknown> = {}) {
  const state = reactive({
    isOpen: false,
    closed: 0,
    updates: [] as Array<Record<string, unknown>>,
    assigneeUpdates: [] as Array<Record<string, unknown>>,
  })
  const mounted = mountHost(createHostWrapper(() => h(TodoDetailModal, {
    isOpen: state.isOpen,
    todo,
    startInEditMode,
    onClose: () => { state.closed += 1; state.isOpen = false },
    onUpdate: (data: Record<string, unknown>) => { state.updates.push(data) },
    onAssigneesUpdated: (data: Record<string, unknown>) => { state.assigneeUpdates.push(data) },
    ...extraProps,
  })))
  apps.push(mounted.app)
  state.isOpen = true
  await settle()
  return { root: mounted.root, state }
}
function byClass(root: HostNode, className: string) {
  return findHostNode(root, node => String(node.props.class ?? '').split(/\s+/).includes(className))
}
function buttonWithText(root: HostNode, text: string) {
  return findHostNode(root, node => node.type === 'button' && hostText(node).trim() === text)
}
function editButton(root: HostNode) {
  return buttonWithText(root, 'duty.todo.actions.edit')!
}
function titleInput(root: HostNode) {
  return findHostNode(root, node => node.type === 'input' && node.props.type === 'text')!
}
function closeButton(root: HostNode) {
  return findHostNode(root, node => node.type === 'button' && node.props['aria-label'] === 'common.actions.close')!
}

describe('TodoDetailModal editing from the detail view', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    mocks.listAttachments.mockResolvedValue([])
    mocks.confirmAction.mockResolvedValue(true)
  })

  it('saves a cleared due date as null without changing the title, participants or assignees', async () => {
    const tagged = { id: 7, name: 'Kim' }
    const { root, state } = await mountDetail(true, {
      todo: { ...todo, tags: [tagged], assignees: [tagged] },
      currentMemberId: 1,
    })
    const date = findHostNode(root, node => node.type === 'date-picker-field')!
    expect(date.props.clearLabel).toBe('duty.todo.fields.clearDueDate')
    expect(date.props.modelValue).toBe(todo.dueDate)
    triggerHost(date, 'onUpdate:modelValue', '')
    await settle()
    triggerHost(buttonWithText(root, 'duty.todo.actions.save')!, 'onClick')
    await settle()
    expect(state.updates[0]).toMatchObject({
      title: todo.title, dueDate: null, tagFriendIds: [7], assigneeIds: [7],
    })
  })

  it('shows dates in the shared display format', async () => {
    const { root } = await mountDetail()
    const text = hostText(root)
    expect(text).toContain('2026.01.11 (일) 10:02')
    expect(text).toContain('2026.04.08 (수)')
  })

  it('offers a back control that returns to the detail, while X closes everything', async () => {
    const { root, state } = await mountDetail()
    expect(byClass(root, 'modal-back-btn')).toBeNull()

    triggerHost(editButton(root), 'onClick')
    await settle()
    const back = byClass(root, 'modal-back-btn')!
    expect(back.props['aria-label']).toBe('common.navigation.back')
    triggerHost(back, 'onClick')
    await settle()
    expect(titleInput(root)).toBeNull()
    expect(state.closed).toBe(0)

    triggerHost(editButton(root), 'onClick')
    await settle()
    triggerHost(closeButton(root), 'onClick')
    await settle()
    expect(state.closed).toBe(1)
  })

  it('has no back control when the editor opened directly', async () => {
    const { root } = await mountDetail(true)
    expect(titleInput(root)).not.toBeNull()
    expect(byClass(root, 'modal-back-btn')).toBeNull()
  })

  it('pairs cancel with save in the edit footer', async () => {
    const { root } = await mountDetail()
    triggerHost(editButton(root), 'onClick')
    await settle()
    const cancel = buttonWithText(root, 'common.actions.cancel')
    expect(cancel).not.toBeNull()
    expect(String(cancel!.props.class)).toContain('m-btn m-btn-outline')
    expect(buttonWithText(root, 'common.actions.close')).toBeNull()
  })

  it('marks a cleared title invalid only after the field is touched', async () => {
    const { root } = await mountDetail()
    triggerHost(editButton(root), 'onClick')
    await settle()
    triggerHost(titleInput(root), 'onInput', { target: { value: '' } })
    await settle()
    expect(titleInput(root).props['aria-invalid']).toBe(false)

    triggerHost(titleInput(root), 'onBlur')
    await settle()
    expect(titleInput(root).props['aria-invalid']).toBe(true)
  })

  it('confirms discarding edits with the shared question and keeps editing when declined', async () => {
    mocks.confirmAction.mockResolvedValue(false)
    const { root, state } = await mountDetail()
    triggerHost(editButton(root), 'onClick')
    await settle()
    triggerHost(titleInput(root), 'onInput', { target: { value: 'Changed' } })
    await settle()

    triggerHost(closeButton(root), 'onClick')
    await settle()
    expect(mocks.confirmAction).toHaveBeenCalledWith(expect.objectContaining({
      title: 'common.unsavedChanges.title',
      message: 'common.unsavedChanges.message',
      confirmLabel: 'common.unsavedChanges.discard',
      destructive: true,
    }))
    expect(state.closed).toBe(0)
    expect(titleInput(root)).not.toBeNull()
  })
})

const friend = (id: number, name: string, displayOrder: number) => ({
  id, name, teamId: null, team: null, isFamily: false, displayOrder,
})
const ids = (members: unknown) => (members as Array<{ id: number | null }>).map(member => member.id)
const names = (members: unknown) => (members as Array<{ name: string }>).map(member => member.name)

describe('TodoDetailModal assignees', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    mocks.isPhone.value = false
    mocks.listAttachments.mockResolvedValue([])
    mocks.confirmAction.mockResolvedValue(true)
  })

  const ownedTodo: DetailTodo = {
    ...todo,
    tags: [{ id: 7, name: 'Kim' }, { id: 3, name: 'Lee' }],
    assignees: [{ id: 1, name: 'Me' }, { id: 7, name: 'Kim' }],
    isAssignedToMe: true,
  }
  const taggedTodo: DetailTodo = {
    ...todo,
    isTagged: true,
    owner: 'Owner',
    taggedByMember: { id: 9, name: 'Owner' },
    // A repeated id must still list the person once.
    tags: [{ id: 1, name: 'Me' }, { id: 4, name: 'Park' }, { id: 9, name: 'Owner' }],
    assignees: [{ id: 9, name: 'Owner' }, { id: 1, name: 'Me' }],
  }
  const listNames = (list: HostNode | null) => findHostNodes(list!, node => node.type === 'li')
    .map(item => hostText(item).trim())
  const listIds = (list: HostNode | null) => findHostNodes(list!, node => node.type === 'profile-avatar')
    .map(avatar => avatar.props.memberId)
  const hasCrown = (row: HostNode) => byClass(row, 'todo-author-crown') != null
  const listCrowns = (list: HostNode | null) => findHostNodes(list!, node => node.type === 'li').map(hasCrown)
  // The author label is screen-reader text only; no visible pill remains.
  const visibleAuthorLabels = (root: HostNode) => findHostNodes(root, node =>
    node.children.some(child => child.type === '#text' && child.text === 'duty.todo.labels.authorBadge')
    && !String(node.props.class ?? '').split(/\s+/).includes('sr-only'))
  const changeButton = (root: HostNode) => buttonWithText(root, 'common.actions.change')
  const assignButton = (root: HostNode) => buttonWithText(root, 'duty.todo.actions.assign')
  const editor = (root: HostNode) => byClass(root, 'todo-assignee-editor')
  const rows = (root: HostNode) => findHostNodes(editor(root)!, node => node.type === 'button' && node.props.role === 'checkbox')
  const rowIds = (root: HostNode) => rows(root).map(row => findHostNode(row, node => node.type === 'profile-avatar')!.props.memberId)
  const checkedIds = (root: HostNode) => rows(root)
    .filter(row => row.props['aria-checked'] === true)
    .map(row => findHostNode(row, node => node.type === 'profile-avatar')!.props.memberId)

  it('names the author and the creation time in the header, with no author row', async () => {
    const own = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1 })
    const ownText = hostText(own.root)
    expect(ownText).toContain('duty.todo.labels.createdBy(name=duty.todo.labels.authorSelf,dateTime=2026.01.11 (일) 10:02)')
    expect(ownText).not.toContain('duty.todo.labels.owner')
    expect(ownText).not.toContain('duty.todo.labels.taggedTodo')

    const tagged = await mountDetail(false, { todo: taggedTodo, currentMemberId: 1 })
    const taggedText = hostText(tagged.root)
    expect(taggedText).toContain('duty.todo.labels.createdBy(name=Owner,dateTime=2026.01.11 (일) 10:02)')
    expect(taggedText).not.toContain('duty.todo.labels.owner')
    expect(taggedText).not.toContain('duty.todo.labels.taggedTodo')
    expect(findHostNodes(tagged.root, node => node.type === 'member-tag-chips')).toHaveLength(0)
  })

  it('lists only the assignees, the viewer as Me, and every participant once with the author first', async () => {
    const { root } = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1, canChangeStatus: true })

    expect(findHostNode(root, node => node.type === 'todo-assignee-picker')).toBeNull()
    const assignees = byClass(root, 'todo-detail-assignees')
    expect(listIds(assignees)).toEqual([1, 7])
    expect(listNames(assignees)).toEqual(['duty.todo.labels.me', 'Kim'])

    const participants = byClass(root, 'todo-detail-participants')
    expect(listIds(participants)).toEqual([1, 7, 3])
    expect(listNames(participants)).toEqual(['duty.todo.labels.meduty.todo.labels.authorBadge', 'Kim', 'Lee'])
    expect(listCrowns(participants)).toEqual([true, false, false])
    expect(visibleAuthorLabels(root)).toEqual([])
    expect(findHostNodes(participants!, node => node.type === 'profile-avatar').map(avatar => avatar.props.size)).toEqual(['md', 'md', 'md'])
    // The assignee rows never crown anyone.
    expect(listCrowns(assignees)).toEqual([false, false])
    expect(hostText(root)).toContain('duty.todo.labels.participantsCount(count=3)')
    // Assignees stay plain participants on desktop.
    expect(hostText(participants!)).not.toContain('duty.todo.labels.assignedBadge')
  })

  it('shows the tagged viewer the author first, then the tags, each person once', async () => {
    const { root } = await mountDetail(false, { todo: taggedTodo, currentMemberId: 1 })

    expect(listNames(byClass(root, 'todo-detail-assignees'))).toEqual(['Owner', 'duty.todo.labels.me'])
    const participants = byClass(root, 'todo-detail-participants')
    expect(listIds(participants)).toEqual([9, 1, 4])
    expect(listNames(participants)).toEqual(['Ownerduty.todo.labels.authorBadge', 'duty.todo.labels.me', 'Park'])
    expect(listCrowns(participants)).toEqual([true, false, false])
    expect(hostText(root)).toContain('duty.todo.labels.participantsCount(count=3)')
  })

  it('offers only an assign button when nobody is assigned, which enters the same in-place editor', async () => {
    const { root } = await mountDetail(false, { todo: { ...ownedTodo, assignees: [], isAssignedToMe: false }, currentMemberId: 1 })

    expect(byClass(root, 'todo-detail-assignees')).toBeNull()
    expect(changeButton(root)).toBeNull()
    const assign = assignButton(root)!
    expect(String(assign.props.class)).toContain('border-dashed')
    expect(String(assign.props.class)).toContain('border-dp-accent-border')
    expect(String(assign.props.class)).toContain('bg-dp-accent-soft')
    expect(String(assign.props.class)).toContain('text-dp-accent')
    // It hides while editing, so it never reports an expanded state.
    expect(assign.props['aria-expanded']).toBeUndefined()

    triggerHost(assign, 'onClick')
    await settle()
    expect(editor(root)).not.toBeNull()
    expect(assignButton(root)).toBeNull()
    expect(rowIds(root)).toEqual([1, 7, 3])
    expect(checkedIds(root)).toEqual([])
    expect(hostFocusedNode()).toBe(rows(root)[0])

    triggerHost(buttonWithText(root, 'common.actions.cancel')!, 'onClick')
    await settle()
    expect(editor(root)).toBeNull()
    expect(hostFocusedNode()).toBe(assignButton(root))
  })

  for (const [viewer, detail] of [['the owner', ownedTodo], ['a tagged viewer', taggedTodo]] as const) {
    it(`edits in place from Change for ${viewer}, with every participant and the assignees checked`, async () => {
      const { root } = await mountDetail(false, { todo: detail, currentMemberId: 1 })
      const change = changeButton(root)!
      expect(change.props['aria-expanded']).toBeUndefined()
      expect(editor(root)).toBeNull()

      triggerHost(change, 'onClick')
      await settle()
      // The checklist replaces the assignee rows in the side column, and Change hides.
      expect(editor(findHostNode(root, node => node.type === 'aside')!)).not.toBeNull()
      expect(changeButton(root)).toBeNull()
      expect(byClass(root, 'todo-detail-assignees')).toBeNull()
      expect(rowIds(root)).toEqual(detail === ownedTodo ? [1, 7, 3] : [9, 1, 4])
      expect(rows(root).map(hasCrown)).toEqual([true, false, false])
      expect(visibleAuthorLabels(root)).toEqual([])
      expect(checkedIds(root)).toEqual(ids(detail.assignees))
      expect(hostFocusedNode()).toBe(rows(root)[0])
      expect(mocks.replaceAssignees).not.toHaveBeenCalled()
    })
  }

  it('hides the participants section while editing, since the checklist lists everyone', async () => {
    const { root } = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1 })
    expect(byClass(root, 'todo-detail-participants')).not.toBeNull()
    triggerHost(changeButton(root)!, 'onClick')
    await settle()
    expect(byClass(root, 'todo-detail-participants')).toBeNull()
    expect(hostText(root)).not.toContain('duty.todo.labels.participantsCount')

    triggerHost(buttonWithText(root, 'common.actions.cancel')!, 'onClick')
    await settle()
    expect(byClass(root, 'todo-detail-participants')).not.toBeNull()
  })

  it('opens nothing on top of the detail: no picker dialog, popover or overlay', async () => {
    const { root } = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1 })
    triggerHost(changeButton(root)!, 'onClick')
    await settle()
    expect(findHostNode(root, node => node.props.role === 'dialog' || node.props['aria-modal'] != null)).toBeNull()
    expect(findHostNode(root, node => /overlay|popover|chooser/.test(String(node.props.class ?? '')))).toBeNull()
  })

  it('toggles locally and leaves without a request when the selection is unchanged', async () => {
    const { root, state } = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1 })
    triggerHost(changeButton(root)!, 'onClick')
    await settle()
    // Checking and unchecking Lee is still the saved selection.
    triggerHost(rows(root)[2]!, 'onClick')
    await settle()
    expect(checkedIds(root)).toEqual([1, 7, 3])
    triggerHost(rows(root)[2]!, 'onClick')
    await settle()
    triggerHost(buttonWithText(root, 'common.actions.done')!, 'onClick')
    await settle()

    expect(editor(root)).toBeNull()
    expect(mocks.replaceAssignees).not.toHaveBeenCalled()
    expect(state.assigneeUpdates).toEqual([])
    expect(hostFocusedNode()).toBe(changeButton(root))
  })

  it('discards the edit through Cancel, and starts again from the saved assignees', async () => {
    const { root, state } = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1 })
    triggerHost(changeButton(root)!, 'onClick')
    await settle()
    triggerHost(rows(root)[2]!, 'onClick')
    triggerHost(buttonWithText(root, 'common.actions.cancel')!, 'onClick')
    await settle()
    expect(editor(root)).toBeNull()
    expect(listIds(byClass(root, 'todo-detail-assignees'))).toEqual([1, 7])
    expect(hostFocusedNode()).toBe(changeButton(root))

    triggerHost(changeButton(root)!, 'onClick')
    await settle()
    expect(checkedIds(root)).toEqual([1, 7])
    expect(mocks.replaceAssignees).not.toHaveBeenCalled()
    expect(state.closed).toBe(0)
  })

  it('cancels the edit on Escape without closing the modal; the next Escape closes it', async () => {
    const { root, state } = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1 })
    triggerHost(changeButton(root)!, 'onClick')
    await settle()
    triggerHost(rows(root)[2]!, 'onClick')
    pressEscape()
    await settle()
    expect(editor(root)).toBeNull()
    expect(state.closed).toBe(0)
    expect(mocks.replaceAssignees).not.toHaveBeenCalled()
    expect(hostFocusedNode()).toBe(changeButton(root))

    pressEscape()
    await settle()
    expect(state.closed).toBe(1)
  })

  it('discards the edit when the modal closes', async () => {
    const { root, state } = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1 })
    triggerHost(changeButton(root)!, 'onClick')
    await settle()
    triggerHost(rows(root)[2]!, 'onClick')
    triggerHost(closeButton(root), 'onClick')
    await settle()
    expect(state.closed).toBe(1)

    state.isOpen = true
    await settle()
    expect(editor(root)).toBeNull()
    expect(mocks.replaceAssignees).not.toHaveBeenCalled()
  })

  it('saves the new list in one request, disabled while saving, then leaves edit mode', async () => {
    let resolve!: (value: unknown) => void
    mocks.replaceAssignees.mockReturnValue(new Promise(done => { resolve = done }))
    const { root, state } = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1 })
    triggerHost(changeButton(root)!, 'onClick')
    await settle()
    triggerHost(rows(root)[1]!, 'onClick')
    triggerHost(rows(root)[2]!, 'onClick')
    triggerHost(buttonWithText(root, 'common.actions.done')!, 'onClick')
    await settle()

    expect(mocks.replaceAssignees).toHaveBeenCalledTimes(1)
    expect(mocks.replaceAssignees).toHaveBeenCalledWith('t1', [1, 3])
    expect(editor(root)).not.toBeNull()
    for (const row of rows(root)) expect(row.props.disabled).toBe(true)
    expect(buttonWithText(root, 'common.actions.done')!.props.disabled).toBe(true)
    expect(buttonWithText(root, 'common.actions.cancel')!.props.disabled).toBe(true)
    pressEscape()
    expect(state.closed).toBe(0)

    const updated = { ...ownedTodo, assignees: [{ id: 1, name: 'Me' }, { id: 3, name: 'Lee' }] }
    resolve(updated)
    await settle()
    expect(mocks.replaceAssignees).toHaveBeenCalledTimes(1)
    expect(state.assigneeUpdates).toEqual([updated])
    expect(editor(root)).toBeNull()
    expect(mocks.showError).not.toHaveBeenCalled()
    expect(hostFocusedNode()).toBe(changeButton(root))
  })

  // A late response would otherwise finish the edit on, or report its failure over, whichever
  // to-do is open by then.
  it('cannot be closed while assignees save, and closes normally once the save settles', async () => {
    let reject!: (error: unknown) => void
    mocks.replaceAssignees.mockReturnValue(new Promise((_, fail) => { reject = fail }))
    const { root, state } = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1, showBackToList: true })
    triggerHost(changeButton(root)!, 'onClick')
    await settle()
    triggerHost(rows(root)[2]!, 'onClick')
    triggerHost(buttonWithText(root, 'common.actions.done')!, 'onClick')
    await settle()

    expect(closeButton(root).props.disabled).toBe(true)
    expect(buttonWithText(root, 'duty.todo.actions.list')!.props.disabled).toBe(true)
    triggerHost(closeButton(root), 'onClick')
    await settle()
    expect(state.closed).toBe(0)
    expect(editor(root)).not.toBeNull()

    reject(new Error('nope'))
    await settle()
    expect(closeButton(root).props.disabled).toBe(false)
    triggerHost(closeButton(root), 'onClick')
    await settle()
    expect(state.closed).toBe(1)
  })

  for (const [viewer, detail, actions] of [
    ['the owner', ownedTodo, ['duty.todo.actions.edit', 'common.actions.delete']],
    ['a tagged viewer', taggedTodo, ['duty.todo.actions.removeTag']],
  ] as const) {
    it(`disables the footer actions for ${viewer} while assignees save`, async () => {
      let resolve!: (value: unknown) => void
      mocks.replaceAssignees.mockReturnValue(new Promise(done => { resolve = done }))
      const { root } = await mountDetail(false, { todo: detail, currentMemberId: 1 })
      for (const label of actions) expect(buttonWithText(root, label)!.props.disabled).toBe(false)

      triggerHost(changeButton(root)!, 'onClick')
      await settle()
      triggerHost(rows(root)[2]!, 'onClick')
      triggerHost(buttonWithText(root, 'common.actions.done')!, 'onClick')
      await settle()
      for (const label of actions) expect(buttonWithText(root, label)!.props.disabled).toBe(true)

      resolve(detail)
      await settle()
      for (const label of actions) expect(buttonWithText(root, label)!.props.disabled).toBe(false)
    })
  }

  it('shows the saved assignees from the response once the parent applies it', async () => {
    const updated = { ...ownedTodo, assignees: [{ id: 3, name: 'Lee' }] }
    mocks.replaceAssignees.mockResolvedValue(updated)
    const state = reactive({ isOpen: false, todo: ownedTodo as DetailTodo })
    const mounted = mountHost(createHostWrapper(() => h(TodoDetailModal, {
      isOpen: state.isOpen,
      todo: state.todo,
      currentMemberId: 1,
      onAssigneesUpdated: (next: DetailTodo) => { state.todo = next },
    })))
    apps.push(mounted.app)
    state.isOpen = true
    await settle()
    const root = mounted.root

    triggerHost(changeButton(root)!, 'onClick')
    await settle()
    triggerHost(rows(root)[0]!, 'onClick')
    triggerHost(rows(root)[1]!, 'onClick')
    triggerHost(rows(root)[2]!, 'onClick')
    triggerHost(buttonWithText(root, 'common.actions.done')!, 'onClick')
    await settle()
    expect(listIds(byClass(root, 'todo-detail-assignees'))).toEqual([3])
  })

  it('returns focus to the assign button when the save left nobody assigned', async () => {
    const state = reactive({ isOpen: false, todo: ownedTodo as DetailTodo })
    mocks.replaceAssignees.mockResolvedValue({ ...ownedTodo, assignees: [] })
    const mounted = mountHost(createHostWrapper(() => h(TodoDetailModal, {
      isOpen: state.isOpen,
      todo: state.todo,
      currentMemberId: 1,
      onAssigneesUpdated: (next: DetailTodo) => { state.todo = next },
    })))
    apps.push(mounted.app)
    state.isOpen = true
    await settle()
    const root = mounted.root

    triggerHost(changeButton(root)!, 'onClick')
    await settle()
    triggerHost(rows(root)[0]!, 'onClick')
    triggerHost(rows(root)[1]!, 'onClick')
    triggerHost(buttonWithText(root, 'common.actions.done')!, 'onClick')
    await settle()
    expect(mocks.replaceAssignees).toHaveBeenCalledWith('t1', [])
    expect(changeButton(root)).toBeNull()
    expect(hostFocusedNode()).toBe(assignButton(root))
  })

  it('stays in edit mode with the selection kept and shows the error when the save fails', async () => {
    mocks.replaceAssignees.mockRejectedValue(new Error('nope'))
    const { root, state } = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1 })
    triggerHost(changeButton(root)!, 'onClick')
    await settle()
    triggerHost(rows(root)[0]!, 'onClick')
    triggerHost(rows(root)[1]!, 'onClick')
    triggerHost(rows(root)[2]!, 'onClick')
    triggerHost(buttonWithText(root, 'common.actions.done')!, 'onClick')
    await settle()

    expect(mocks.showError).toHaveBeenCalledWith('duty.todo.messages.replaceAssigneesFailed')
    expect(editor(root)).not.toBeNull()
    expect(checkedIds(root)).toEqual([3])
    expect(rows(root)[0]!.props.disabled).toBe(false)
    expect(buttonWithText(root, 'common.actions.done')!.props.disabled).toBe(false)
    expect(state.assigneeUpdates).toEqual([])
  })

  it('disables Change while a status change is pending', async () => {
    const { root } = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1, statusChangePending: true })
    expect(changeButton(root)!.props.disabled).toBe(true)
  })

  it('shows the due date and the status in the side column', async () => {
    const { root } = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1 })
    const aside = findHostNode(root, node => node.type === 'aside')!
    expect(hostText(aside)).toContain('duty.todo.fields.status')
    expect(hostText(aside)).toContain('duty.todo.labels.due')
    expect(hostText(aside)).toContain('2026.04.08 (수)')
  })

  it('edit mode offers the owner then the tags, in tag order, as assignees', async () => {
    const ownedTodo: DetailTodo = {
      ...todo,
      tags: [{ id: 7, name: 'Kim' }, { id: 3, name: 'Lee' }, { id: 8, name: 'Gone' }],
      assignees: [{ id: 1, name: 'Me' }, { id: 7, name: 'Kim' }, { id: 8, name: 'Gone' }],
    }
    const friends = [friend(3, 'Lee', 2), friend(7, 'Kim', 1), friend(5, 'Choi', 3)]
    const { root, state } = await mountDetail(true, { todo: ownedTodo, friends, currentMemberId: 1 })

    const picker = () => findHostNode(root, node => node.type === 'todo-assignee-picker')!
    const tagSelector = () => findHostNode(root, node => node.type === 'friend-tag-selector')!
    expect(picker().props.modelValue).toEqual([1, 7, 8])
    expect(ids(picker().props.candidates)).toEqual([1, 7, 3, 8])
    expect(tagSelector().props.modelValue).toEqual([7, 3, 8])
    expect(ids(tagSelector().props.friends)).toEqual([3, 7, 5])
    expect(hostText(root)).not.toContain('duty.todo.labels.assigneeTagHint')

    triggerHost(tagSelector(), 'onUpdate:modelValue', [7, 3, 8, 5])
    await settle()
    expect(ids(picker().props.candidates)).toEqual([1, 7, 3, 8, 5])

    // Untagging drops the assignment; unassigning keeps the tag.
    triggerHost(tagSelector(), 'onUpdate:modelValue', [3, 8, 5])
    await settle()
    expect(picker().props.modelValue).toEqual([1, 8])
    expect(ids(picker().props.candidates)).toEqual([1, 3, 8, 5])
    triggerHost(picker(), 'onUpdate:modelValue', [1])
    await settle()
    expect(tagSelector().props.modelValue).toEqual([3, 8, 5])

    triggerHost(buttonWithText(root, 'duty.todo.actions.save')!, 'onClick')
    await settle()
    expect(state.updates).toHaveLength(1)
    expect(state.updates[0]).toMatchObject({ assigneeIds: [1], tagFriendIds: [3, 8, 5] })
  })

  it('edit mode offers only the owner while nothing is tagged, with a hint to tag friends', async () => {
    const ownedTodo: DetailTodo = { ...todo, tags: [], assignees: [{ id: 1, name: 'Me' }] }
    const { root } = await mountDetail(true, { todo: ownedTodo, friends: [friend(7, 'Kim', 1)], currentMemberId: 1 })

    const picker = findHostNode(root, node => node.type === 'todo-assignee-picker')!
    expect(ids(picker.props.candidates)).toEqual([1])
    expect(picker.props.modelValue).toEqual([1])
    expect(hostText(root)).toContain('duty.todo.labels.assigneeTagHint')
  })

  it('edit mode places the tag selector before the assignee picker', async () => {
    const ownedTodo: DetailTodo = { ...todo, tags: [{ id: 7, name: 'Kim' }], assignees: [] }
    const { root } = await mountDetail(true, { todo: ownedTodo, friends: [friend(7, 'Kim', 1)], currentMemberId: 1 })
    const order: string[] = []
    const walk = (node: HostNode) => {
      if (node.type === 'friend-tag-selector' || node.type === 'todo-assignee-picker') order.push(node.type)
      node.children.forEach(walk)
    }
    walk(root)
    expect(order).toEqual(['friend-tag-selector', 'todo-assignee-picker'])
  })

  it('gives the Me pill the signed-in member\'s profile photo in edit mode', async () => {
    const photo = { currentMemberHasProfilePhoto: true, currentMemberProfilePhotoVersion: 4 }
    const ownedTodo: DetailTodo = { ...todo, tags: [{ id: 7, name: 'Kim' }], assignees: [] }
    const edit = await mountDetail(true, { todo: ownedTodo, friends: [friend(7, 'Kim', 1)], currentMemberId: 1, ...photo })
    const editPicker = findHostNode(edit.root, node => node.type === 'todo-assignee-picker')!
    expect((editPicker.props.candidates as unknown[])[0]).toMatchObject({ id: 1, hasProfilePhoto: true, profilePhotoVersion: 4 })
  })
})


describe('TodoDetailModal attachments', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    mocks.listAttachments.mockResolvedValue([])
    mocks.confirmAction.mockResolvedValue(true)
  })

  async function mountOpen(initial: DetailTodo) {
    const state = reactive({ isOpen: false, todo: initial })
    const mounted = mountHost(createHostWrapper(() => h(TodoDetailModal, {
      isOpen: state.isOpen,
      todo: state.todo,
      currentMemberId: 1,
      canChangeStatus: true,
    })))
    apps.push(mounted.app)
    state.isOpen = true
    await settle()
    return { root: mounted.root, state }
  }

  const owned: DetailTodo = { ...todo, hasAttachments: true, tags: [{ id: 7, name: 'Kim' }], assignees: [] }

  it('keeps the loaded attachments when only the assignees change', async () => {
    const { state } = await mountOpen(owned)
    expect(mocks.listAttachments).toHaveBeenCalledTimes(1)

    state.todo = { ...owned, assignees: [{ id: 7, name: 'Kim' }] }
    await settle()
    state.todo = { ...state.todo, status: 'IN_PROGRESS' }
    await settle()
    expect(mocks.listAttachments).toHaveBeenCalledTimes(1)
  })

  it('reloads when the attachment state or the to-do changes', async () => {
    const { state } = await mountOpen(owned)
    state.todo = { ...owned, hasAttachments: false }
    await settle()
    expect(mocks.listAttachments).toHaveBeenCalledTimes(2)

    state.todo = { ...owned, id: 't2' }
    await settle()
    expect(mocks.listAttachments).toHaveBeenCalledTimes(3)
    expect(mocks.listAttachments).toHaveBeenLastCalledWith('TODO', 't2')
  })

  it('reloads after a save that uploaded attachments, once the saved to-do arrives', async () => {
    const { root, state } = await mountOpen(owned)
    triggerHost(editButton(root), 'onClick')
    await settle()
    triggerHost(findHostNode(root, node => node.type === 'file-uploader')!, 'onSessionCreated', 'session-1')
    triggerHost(buttonWithText(root, 'duty.todo.actions.save')!, 'onClick')
    await settle()
    expect(mocks.listAttachments).toHaveBeenCalledTimes(1)

    state.todo = { ...owned, title: 'Saved' }
    await settle()
    expect(mocks.listAttachments).toHaveBeenCalledTimes(2)
  })
})

describe('TodoDetailModal on a phone', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    mocks.isPhone.value = true
    mocks.listAttachments.mockResolvedValue([])
  })
  afterEach(() => { mocks.isPhone.value = false })

  const people = (count: number) => Array.from({ length: count }, (_, index) => ({ id: 10 + index, name: `P${index}` }))
  const participantsButton = (root: HostNode) => byClass(root, 'todo-detail-participants-button')!
  const sheet = (root: HostNode) => findHostNode(root, node => node.type === 'todo-participants-sheet')!

  it('shows the properties as a label-left table instead of a side column', async () => {
    const { root } = await mountDetail(false, {
      todo: { ...todo, tags: people(2), assignees: [{ id: 10, name: 'P0' }] },
      currentMemberId: 1,
    })
    expect(findHostNode(root, node => node.type === 'aside')).toBeNull()
    const table = findHostNode(root, node => node.type === 'dl')!
    expect(findHostNodes(table, node => node.type === 'dt').map(term => hostText(term).trim())).toEqual([
      'duty.todo.fields.status',
      'duty.todo.labels.due',
      'duty.todo.fields.assignees',
      'duty.todo.fields.participants',
    ])
  })

  it('collapses the participants into one button with at most four avatars and a summary', async () => {
    const { root } = await mountDetail(false, {
      todo: { ...todo, tags: people(5), assignees: [{ id: 11, name: 'P1' }] },
      currentMemberId: 1,
    })
    const button = participantsButton(root)
    expect(button.type).toBe('button')
    expect(button.props['aria-haspopup']).toBe('dialog')
    expect(findHostNodes(button, node => node.type === 'profile-avatar').map(avatar => avatar.props.memberId))
      .toEqual([1, 10, 11, 12])
    expect(hostText(button)).toContain(
      'duty.todo.labels.participantsSummary(name=duty.todo.labels.me,others=duty.todo.labels.participantsSummaryOthers(count=5))',
    )
    expect(byClass(root, 'todo-detail-participants')).toBeNull()

    expect(sheet(root).props.open).toBe(false)
    triggerHost(button, 'onClick')
    await settle()
    expect(sheet(root).props.open).toBe(true)
    expect(ids(sheet(root).props.participants)).toEqual([1, 10, 11, 12, 13, 14])
    expect(sheet(root).props.assigneeIds).toEqual([11])
    expect(participantsButton(root).props['aria-expanded']).toBe(true)

    triggerHost(sheet(root), 'onClose')
    await settle()
    expect(sheet(root).props.open).toBe(false)
  })

  it('summarises a to-do without tags as just the author', async () => {
    const { root } = await mountDetail(false, {
      todo: { ...todo, isTagged: true, owner: 'Owner', taggedByMember: { id: 9, name: 'Owner' }, tags: [{ id: 1, name: 'Me' }] },
      currentMemberId: 1,
    })
    expect(hostText(participantsButton(root))).toContain('duty.todo.labels.participantsSummary(name=Owner,others=duty.todo.labels.participantsSummaryOthers(count=1))')

    const alone = await mountDetail(false, { todo: { ...todo, tags: [] }, currentMemberId: 1 })
    expect(hostText(participantsButton(alone.root)).trim()).toBe('duty.todo.labels.me')
  })
})

describe('TodoDetailModal assignee editing on a phone', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    mocks.isPhone.value = true
    mocks.listAttachments.mockResolvedValue([])
  })
  afterEach(() => { mocks.isPhone.value = false })

  const detail: DetailTodo = {
    ...todo,
    tags: [{ id: 7, name: 'Kim' }, { id: 3, name: 'Lee' }],
    assignees: [{ id: 7, name: 'Kim' }],
  }
  const assigneeRow = (root: HostNode) => findHostNodes(root, node => node.type === 'div' && String(node.props.class ?? '').split(/\s+/).includes('todo-detail-property'))
    .find(row => hostText(findHostNode(row, node => node.type === 'dt')!).trim() === 'duty.todo.fields.assignees')!

  it('expands the assignee row in place, across the table, and hides the participants row', async () => {
    const { root } = await mountDetail(false, { todo: detail, currentMemberId: 1 })
    const change = buttonWithText(root, 'common.actions.change')!
    expect(change.props['aria-expanded']).toBeUndefined()
    expect(String(change.props.class)).toContain('min-h-11')
    expect(byClass(root, 'todo-detail-participants-button')).not.toBeNull()

    triggerHost(change, 'onClick')
    await settle()
    const row = assigneeRow(root)
    expect(String(row.props.class)).toContain('todo-detail-property--editing')
    const editor = byClass(row, 'todo-assignee-editor')!
    const checkboxes = findHostNodes(editor, node => node.type === 'button' && node.props.role === 'checkbox')
    expect(checkboxes.map(box => findHostNode(box, node => node.type === 'profile-avatar')!.props.memberId)).toEqual([1, 7, 3])
    expect(checkboxes.map(box => box.props['aria-checked'])).toEqual([false, true, false])
    expect(hostFocusedNode()).toBe(checkboxes[0])
    expect(buttonWithText(root, 'common.actions.change')).toBeNull()
    expect(byClass(root, 'todo-detail-participants-button')).toBeNull()
    expect(findHostNodes(root, node => node.type === 'dt').map(term => hostText(term).trim()))
      .not.toContain('duty.todo.fields.participants')

    triggerHost(buttonWithText(root, 'common.actions.cancel')!, 'onClick')
    await settle()
    expect(String(assigneeRow(root).props.class)).not.toContain('todo-detail-property--editing')
    expect(byClass(root, 'todo-detail-participants-button')).not.toBeNull()
    expect(hostFocusedNode()).toBe(buttonWithText(root, 'common.actions.change'))
  })
})

// Status lives only in the side column (desktop) or the property table (phone); the footer
// holds just the actions.
describe('TodoDetailModal status placement', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    mocks.listAttachments.mockResolvedValue([])
  })
  afterEach(() => { mocks.isPhone.value = false })

  const pickers = (root: HostNode) => findHostNodes(root, node => node.type === 'todo-status-picker')
  const footer = (root: HostNode) => byClass(root, 'modal-footer-safe')!
  const taggedTodo: DetailTodo = {
    ...todo, isTagged: true, owner: 'Owner', taggedByMember: { id: 9, name: 'Owner' }, tags: [{ id: 1, name: 'Me' }],
  }

  for (const [viewer, viewerTodo] of [['owner', todo], ['tagged viewer', taggedTodo]] as const) {
    it(`shows one status picker, in the side column and not the footer, for the ${viewer}`, async () => {
      const { root } = await mountDetail(false, { todo: viewerTodo, currentMemberId: 1, canChangeStatus: true })
      const aside = findHostNode(root, node => node.type === 'aside')!
      expect(pickers(root)).toHaveLength(1)
      expect(pickers(aside)).toHaveLength(1)
      expect(pickers(footer(root))).toHaveLength(0)
      expect(hostText(footer(root))).not.toContain('duty.todo.status.')
    })
  }

  it('shows one status picker, in the phone property table and not the footer', async () => {
    mocks.isPhone.value = true
    const { root } = await mountDetail(false, { todo: taggedTodo, currentMemberId: 1, canChangeStatus: true })
    const table = findHostNode(root, node => node.type === 'dl')!
    expect(pickers(root)).toHaveLength(1)
    expect(pickers(table)).toHaveLength(1)
    expect(pickers(footer(root))).toHaveLength(0)
  })

  it('shows a read-only status only in the side column when the status cannot change', async () => {
    const { root } = await mountDetail(false, {
      todo: { ...todo, status: 'DONE', completedDate: '2026-04-09T09:00:00' },
      currentMemberId: 1,
      canChangeStatus: false,
    })
    const aside = findHostNode(root, node => node.type === 'aside')!
    expect(pickers(root)).toHaveLength(0)
    expect(hostText(aside)).toContain('duty.todo.status.done (2026.04.09 (목))')
    expect(hostText(footer(root))).not.toContain('duty.todo.status.')
  })

  it('changes the status through the side-column picker and disables it while pending', async () => {
    const changes: TodoStatus[] = []
    const { root } = await mountDetail(false, {
      currentMemberId: 1,
      canChangeStatus: true,
      'onStatus-change': (status: TodoStatus) => { changes.push(status) },
    })
    const picker = pickers(root)[0]!
    expect(picker.props.status).toBe('TODO')
    expect(picker.props.disabled).toBe(false)
    triggerHost(picker, 'onChange', 'DONE')
    expect(changes).toEqual(['DONE'])

    const pending = await mountDetail(false, { currentMemberId: 1, canChangeStatus: true, statusChangePending: true })
    expect(pickers(pending.root)[0]!.props.disabled).toBe(true)
  })

  it('shows no status control while editing', async () => {
    const { root } = await mountDetail(true, { currentMemberId: 1, canChangeStatus: true })
    expect(pickers(root)).toHaveLength(0)
    expect(hostText(footer(root))).not.toContain('duty.todo.status.')
  })
})

describe('TodoDetailModal footer and forms', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    mocks.isPhone.value = false
    mocks.listAttachments.mockResolvedValue([])
  })

  it('gives a tagged viewer only the danger-styled leave action', async () => {
    const { root } = await mountDetail(false, {
      todo: { ...todo, isTagged: true, owner: 'Owner', taggedByMember: { id: 9, name: 'Owner' }, tags: [{ id: 1, name: 'Me' }] },
      currentMemberId: 1,
    })
    const leave = buttonWithText(root, 'duty.todo.actions.removeTag')!
    for (const className of ['text-dp-danger', 'bg-dp-danger-soft', 'border-dp-danger-border']) {
      expect(String(leave.props.class)).toContain(className)
    }
    expect(buttonWithText(root, 'duty.todo.actions.edit')).toBeNull()
    expect(buttonWithText(root, 'common.actions.delete')).toBeNull()
  })

  it('puts outlined deletion before the primary edit action, as the D-Day details do', async () => {
    const { root } = await mountDetail(false, { currentMemberId: 1 })
    const actions = byClass(root, 'todo-detail-primary-actions')!
    const edit = buttonWithText(actions, 'duty.todo.actions.edit')!
    const remove = buttonWithText(actions, 'common.actions.delete')!
    const order = actions.children.filter(node => node === edit || node === remove)
    expect(order).toEqual([remove, edit])
    expect(String(edit.props.class)).toContain('btn-primary')
    expect(String(remove.props.class)).toContain('border-dp-danger-border')
    expect(String(remove.props.class)).not.toContain('btn-primary')
  })

  it('right-aligns the owner actions on wider screens even without the back button', async () => {
    const owner = await mountDetail(false, { currentMemberId: 1 })
    expect(String(byClass(owner.root, 'todo-detail-footer-actions')!.props.class)).toContain('sm:ml-auto')

    // The tagged viewer's footer stays as it is.
    const tagged = await mountDetail(false, {
      todo: { ...todo, isTagged: true, owner: 'Owner', taggedByMember: { id: 9, name: 'Owner' }, tags: [{ id: 1, name: 'Me' }] },
      currentMemberId: 1,
    })
    expect(String(byClass(tagged.root, 'todo-detail-footer-actions')!.props.class)).not.toContain('sm:ml-auto')
  })

  it('opens the report menu toward the inside of the modal from wherever its trigger sits', async () => {
    const taggedTodo = { ...todo, isTagged: true, owner: 'Owner', taggedByMember: { id: 9, name: 'Owner' }, tags: [{ id: 1, name: 'Me' }] }
    const menuAlign = (root: HostNode) => findHostNode(root, node => node.type === 'overflow-menu')!.props.align

    // Without the back button the tagged viewer's actions start at the left edge.
    const left = await mountDetail(false, { todo: taggedTodo, currentMemberId: 1, canReport: true, showBackToList: false })
    expect(menuAlign(left.root)).toBe('left')

    // The back button pushes them to the right edge.
    const right = await mountDetail(false, { todo: taggedTodo, currentMemberId: 1, canReport: true, showBackToList: true })
    expect(menuAlign(right.root)).toBe('right')

    // A phone footer spans the width, so the trigger is at the right edge.
    mocks.isPhone.value = true
    try {
      const phone = await mountDetail(false, { todo: taggedTodo, currentMemberId: 1, canReport: true, showBackToList: false })
      expect(menuAlign(phone.root)).toBe('right')
    } finally {
      mocks.isPhone.value = false
    }
  })

  it('lets the desktop body grow with the side column, so its padding and background reach the end of the scroll', async () => {
    const { root } = await mountDetail(false, { currentMemberId: 1 })
    const body = byClass(root, 'todo-detail-body')!
    // A stretched flex row stops at the scroll box; a grid row grows with the taller column.
    expect(String(body.props.class).split(/\s+/)).toContain('grid')
    expect(String(body.props.class)).not.toContain('items-stretch')
  })

  it('gives the owner edit and delete and no leave action', async () => {
    const { root } = await mountDetail(false, { currentMemberId: 1 })
    expect(buttonWithText(root, 'duty.todo.actions.edit')).not.toBeNull()
    expect(buttonWithText(root, 'common.actions.delete')).not.toBeNull()
    expect(buttonWithText(root, 'duty.todo.actions.removeTag')).toBeNull()
  })

  it('labels the tag field Participants in the edit form', async () => {
    const { root } = await mountDetail(true, { friends: [friend(7, 'Kim', 1)], currentMemberId: 1 })
    expect(hostText(root)).toContain('duty.todo.fields.participants')
    expect(hostText(root)).not.toContain('duty.todo.fields.friendTag')
  })
})
