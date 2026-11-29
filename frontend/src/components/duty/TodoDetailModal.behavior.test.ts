import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick, reactive } from 'vue'
import { createHostWrapper, findHostNode, findHostNodes, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'
import type { TodoStatus } from '@/types'

const mocks = vi.hoisted(() => ({
  confirmAction: vi.fn(),
  listAttachments: vi.fn(),
}))
vi.mock('@/i18n', () => ({ translateGlobal: (key: string) => key, getCurrentLocale: () => 'ko' }))
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => key, locale: { value: 'ko' } }) }))
vi.mock('@/composables/useSwal', () => ({
  useSwal: () => ({ showWarning: vi.fn(), showError: vi.fn(), confirmAction: mocks.confirmAction }),
}))
vi.mock('@/composables/useSaveShortcut', () => ({ useSaveShortcut: () => {} }))
vi.mock('@/api/attachment', () => ({ attachmentApi: { listAttachments: mocks.listAttachments } }))
vi.mock('@lucide/vue', () => {
  const icon = defineComponent({ setup: () => () => h('span') })
  return {
    X: icon, MoreHorizontal: icon, Pencil: icon, Siren: icon, Trash2: icon, List: icon,
    Calendar: icon, Clock: icon, CheckCircle2: icon, ChevronLeft: icon,
  }
})
vi.mock('@/components/common/BaseModal.vue', () => ({
  default: defineComponent({
    props: ['isOpen'],
    setup: (props, { slots }) => () => props.isOpen ? h('dialog', slots.default?.()) : null,
  }),
}))
for (const path of [
  '@/components/common/OverflowMenu.vue',
  '@/components/common/AttachmentGrid.vue',
  '@/components/common/CharacterCounter.vue',
  '@/components/common/DatePickerField.vue',
  '@/components/common/SaveShortcutHint.vue',
  '@/components/common/CopyTextButton.vue',
  '@/components/todo/TodoStatusPicker.vue',
]) {
  vi.doMock(path, () => ({ default: defineComponent({ setup: () => () => null }) }))
}
// These render their props onto a host node so the tests can read what the modal passes down.
for (const [path, tag] of [
  ['@/components/common/FriendTagSelector.vue', 'friend-tag-selector'],
  ['@/components/common/MemberTagChips.vue', 'member-tag-chips'],
  ['@/components/todo/TodoAssigneePicker.vue', 'todo-assignee-picker'],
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
  const state = reactive({ isOpen: false, closed: 0, updates: [] as Array<Record<string, unknown>> })
  const mounted = mountHost(createHostWrapper(() => h(TodoDetailModal, {
    isOpen: state.isOpen,
    todo,
    startInEditMode,
    onClose: () => { state.closed += 1; state.isOpen = false },
    onUpdate: (data: Record<string, unknown>) => { state.updates.push(data) },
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
function assigneeFlags(chips: HostNode) {
  return (chips.props.members as Array<{ isAssignee?: boolean }>).map(member => member.isAssignee === true)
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

describe('TodoDetailModal assignees', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    mocks.listAttachments.mockResolvedValue([])
    mocks.confirmAction.mockResolvedValue(true)
  })

  it('owner viewer sees assignee picker with participants', async () => {
    const ownedTodo: DetailTodo = {
      ...todo,
      tags: [{ id: 7, name: 'Kim' }, { id: 3, name: 'Lee' }],
      assignees: [{ id: 1, name: 'Me' }, { id: 7, name: 'Kim' }],
      isAssignedToMe: true,
    }
    const { root } = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1, canChangeStatus: true })

    const picker = findHostNode(root, node => node.type === 'todo-assignee-picker')!
    expect(hostText(root)).toContain('duty.todo.labels.assignees')
    expect(ids(picker.props.candidates)).toEqual([1, 7, 3])
    expect(picker.props.selectedIds).toEqual([1, 7])
    expect(picker.props.modelValue).toBeUndefined()
    expect(picker.props.currentMemberId).toBe(1)
    expect(picker.props.disabled).toBe(false)

    // An assignee stays among the tagged friends, wearing the check badge.
    const chips = findHostNodes(root, node => node.type === 'member-tag-chips')
    expect(chips.map(chip => ids(chip.props.members))).toEqual([[7, 3]])
    expect(assigneeFlags(chips[0]!)).toEqual([true, false])
    expect(hostText(root)).toContain('duty.todo.labels.taggedFriends')
  })

  it('labels the assignee pills with their heading as one group', async () => {
    const ownedTodo: DetailTodo = { ...todo, tags: [{ id: 7, name: 'Kim' }], assignees: [] }
    const { root } = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1, canChangeStatus: true })
    const picker = findHostNode(root, node => node.type === 'todo-assignee-picker')!
    const headingId = picker.props.ariaLabelledby as string
    expect(headingId).toBeTruthy()
    const heading = findHostNode(root, node => node.props.id === headingId)!
    expect(hostText(heading).trim()).toBe('duty.todo.labels.assignees')
  })

  // Tagged friends are read-only chips, so they wear the neutral tone instead of the
  // accent fill that a selected assignee pill right above them uses.
  it('shows tagged friends as neutral chips and badges the owner chip when the owner is assigned', async () => {
    const taggedTodo: DetailTodo = {
      ...todo,
      isTagged: true,
      owner: 'Owner',
      taggedByMember: { id: 9, name: 'Owner' },
      tags: [{ id: 1, name: 'Me' }, { id: 4, name: 'Park' }],
      assignees: [{ id: 9, name: 'Owner' }],
    }
    const { root } = await mountDetail(false, { todo: taggedTodo, currentMemberId: 1 })
    const [ownerChips, tagChips] = findHostNodes(root, node => node.type === 'member-tag-chips')
    expect(ownerChips!.props.tone).toBeUndefined()
    expect((ownerChips!.props.members as Array<{ isAssignee?: boolean }>).map(member => member.isAssignee)).toEqual([true])
    expect(tagChips!.props.tone).toBe('neutral')

    const unassigned = await mountDetail(false, { todo: { ...taggedTodo, assignees: [] }, currentMemberId: 1 })
    const [owner] = findHostNodes(unassigned.root, node => node.type === 'member-tag-chips')
    expect((owner!.props.members as Array<{ isAssignee?: boolean }>).map(member => member.isAssignee)).toEqual([false])
  })

  it('tagged viewer sees owner and other tags as participants', async () => {
    const taggedTodo: DetailTodo = {
      ...todo,
      isTagged: true,
      owner: 'Owner',
      taggedByMember: { id: 9, name: 'Owner' },
      tags: [{ id: 1, name: 'Me' }, { id: 3, name: 'Lee' }, { id: 4, name: 'Park' }],
      assignees: [{ id: 9, name: 'Owner' }, { id: 3, name: 'Lee' }],
    }
    const { root } = await mountDetail(false, { todo: taggedTodo, currentMemberId: 1, canChangeStatus: false })

    const picker = findHostNode(root, node => node.type === 'todo-assignee-picker')!
    expect(ids(picker.props.candidates)).toEqual([9, 1, 3, 4])
    expect(picker.props.selectedIds).toEqual([9, 3])
    expect(picker.props.disabled).toBe(true)

    const chips = findHostNodes(root, node => node.type === 'member-tag-chips')
    expect(chips.map(chip => ids(chip.props.members))).toEqual([[9], [1, 3, 4]])
    expect(assigneeFlags(chips[1]!)).toEqual([false, true, false])
  })

  it('forwards picker toggles as assignment-toggle with the todo id', async () => {
    const toggles: unknown[] = []
    const ownedTodo: DetailTodo = { ...todo, tags: [{ id: 7, name: 'Kim' }], assignees: [] }
    const { root } = await mountDetail(false, {
      todo: ownedTodo,
      currentMemberId: 1,
      canChangeStatus: true,
      onAssignmentToggle: (payload: unknown) => toggles.push(payload),
    })
    const picker = findHostNode(root, node => node.type === 'todo-assignee-picker')!
    triggerHost(picker, 'onToggle', { memberId: 7, assigned: true })
    expect(toggles).toEqual([{ todoId: 't1', memberId: 7, assigned: true }])
    expect(findHostNodes(root, node => node.type === 'member-tag-chips').map(chip => ids(chip.props.members))).toEqual([[7]])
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

  it('gives the Me pill the signed-in member\'s profile photo in detail and edit mode', async () => {
    const photo = { currentMemberHasProfilePhoto: true, currentMemberProfilePhotoVersion: 4 }
    const ownedTodo: DetailTodo = { ...todo, tags: [{ id: 7, name: 'Kim' }], assignees: [] }
    const detail = await mountDetail(false, { todo: ownedTodo, currentMemberId: 1, canChangeStatus: true, ...photo })
    const detailPicker = findHostNode(detail.root, node => node.type === 'todo-assignee-picker')!
    expect((detailPicker.props.candidates as unknown[])[0]).toMatchObject({ id: 1, hasProfilePhoto: true, profilePhotoVersion: 4 })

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
