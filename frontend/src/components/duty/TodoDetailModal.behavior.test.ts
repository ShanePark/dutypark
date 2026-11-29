import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick, reactive } from 'vue'
import { createHostWrapper, findHostNode, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'

const mocks = vi.hoisted(() => ({
  confirmAction: vi.fn(),
  listAttachments: vi.fn(),
}))
vi.mock('@/i18n', () => ({ translateGlobal: (key: string) => key, getCurrentLocale: () => 'ko' }))
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => key }) }))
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
  '@/components/common/FriendTagSelector.vue',
  '@/components/common/SaveShortcutHint.vue',
  '@/components/common/MemberTagChips.vue',
  '@/components/common/CopyTextButton.vue',
  '@/components/todo/TodoStatusPicker.vue',
]) {
  vi.doMock(path, () => ({ default: defineComponent({ setup: () => () => null }) }))
}

vi.doMock('@/components/common/FileUploader.vue', () => ({
  default: defineComponent({
    setup: (_props, { expose }) => {
      expose({ discardSession: async () => {}, cleanup: () => {} })
      return () => null
    },
  }),
}))

const { default: TodoDetailModal } = await import('./TodoDetailModal.vue')

const todo = {
  id: 't1', title: 'Write report', content: '', status: 'TODO' as const, position: 0,
  createdDate: '2026-01-11T10:02:00', dueDate: '2026-04-08', completedDate: null,
  isOverdue: false, hasAttachments: false, isTagged: false, tags: [], owner: 'Me',
}

const apps: Array<ReturnType<typeof mountHost>['app']> = []
afterEach(() => { apps.splice(0).forEach(app => app.unmount()) })

async function settle() {
  for (let i = 0; i < 10; i++) await Promise.resolve()
  await nextTick()
}
async function mountDetail(startInEditMode = false) {
  const state = reactive({ isOpen: false, closed: 0 })
  const mounted = mountHost(createHostWrapper(() => h(TodoDetailModal, {
    isOpen: state.isOpen,
    todo,
    startInEditMode,
    onClose: () => { state.closed += 1; state.isOpen = false },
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
