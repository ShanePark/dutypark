import { afterAll, afterEach, beforeAll, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick, reactive } from 'vue'
import { createHostWrapper, findHostNode, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => key, locale: { value: 'ko' } }) }))
vi.mock('@/composables/useSwal', () => ({
  useSwal: () => ({ showWarning: vi.fn(), showError: vi.fn(), confirmAction: vi.fn().mockResolvedValue(true) }),
}))
vi.mock('@/composables/useSaveShortcut', () => ({ useSaveShortcut: () => {} }))
vi.mock('@/composables/useEscapeKey', () => ({ useEscapeKey: () => {} }))
vi.mock('@lucide/vue', () => {
  const icon = defineComponent({ setup: () => () => h('span') })
  return { X: icon, Calendar: icon, Check: icon, ChevronDown: icon, ListTodo: icon, Clock: icon, CheckCircle2: icon }
})
vi.mock('@/components/common/BaseModal.vue', () => ({
  default: defineComponent({
    props: ['isOpen'],
    setup: (props, { slots }) => () => props.isOpen ? h('dialog', slots.default?.()) : null,
  }),
}))
for (const path of [
  '@/components/common/CharacterCounter.vue',
  '@/components/common/SaveShortcutHint.vue',
]) {
  vi.doMock(path, () => ({ default: defineComponent({ setup: () => () => null }) }))
}
// These render their props onto a host node so the tests can read what the modal passes down.
for (const [path, tag] of [
  ['@/components/common/DatePickerField.vue', 'date-picker-field'],
  ['@/components/common/FriendTagSelector.vue', 'friend-tag-selector'],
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
    setup: (_props, { expose }) => {
      expose({ discardSession: async () => {}, cleanup: () => {} })
      return () => h('file-uploader')
    },
  }),
}))

const listenerTarget = { addEventListener: () => {}, removeEventListener: () => {} }
const windowStub = {
  ...listenerTarget,
  matchMedia: () => ({ matches: true, ...listenerTarget }),
}
beforeAll(() => {
  vi.stubGlobal('window', windowStub)
  vi.stubGlobal('document', listenerTarget)
  vi.stubGlobal('Document', class {})
  vi.stubGlobal('ShadowRoot', class {})
})
afterAll(() => { vi.unstubAllGlobals() })

const { default: TodoAddModal } = await import('./TodoAddModal.vue')

function friend(id: number, name: string, displayOrder: number) {
  return { id, name, teamId: null, team: null, hasProfilePhoto: false, profilePhotoVersion: 0, isFamily: false, displayOrder }
}

const friends = [friend(3, 'Lee', 2), friend(7, 'Kim', 1), friend(5, 'Choi', 3)]

const apps: Array<ReturnType<typeof mountHost>['app']> = []
afterEach(() => { apps.splice(0).forEach(app => app.unmount()) })

async function settle() {
  for (let i = 0; i < 10; i++) await Promise.resolve()
  await nextTick()
}

async function mountAdd(extraProps: Record<string, unknown> = {}) {
  const state = reactive({ isOpen: false, saves: [] as Array<Record<string, unknown>> })
  const mounted = mountHost(createHostWrapper(() => h(TodoAddModal, {
    isOpen: state.isOpen,
    friends,
    currentMemberId: 1,
    onSave: (data: Record<string, unknown>) => { state.saves.push(data) },
    ...extraProps,
  })))
  apps.push(mounted.app)
  state.isOpen = true
  await settle()
  return { root: mounted.root, state }
}

function picker(root: HostNode) {
  return findHostNode(root, node => node.type === 'todo-assignee-picker')!
}
function tagSelector(root: HostNode) {
  return findHostNode(root, node => node.type === 'friend-tag-selector')!
}
function ids(candidates: unknown) {
  return (candidates as Array<{ id: number }>).map(candidate => candidate.id)
}

describe('TodoAddModal title entry', () => {
  it('uses a wrapping phone field but keeps pasted text and saved titles single-line', async () => {
    const media = vi.spyOn(windowStub, 'matchMedia').mockReturnValue({ matches: false, ...listenerTarget })
    try {
      const { root, state } = await mountAdd()
      const field = findHostNode(root, node => node.props.id === 'todo-add-title')!
      expect(field.type).toBe('textarea')
      expect(field.props.maxlength).toBe('50')
      Object.assign(field, { getRootNode: () => ({}), setSelectionRange: vi.fn() })
      const preventDefault = vi.fn()
      triggerHost(field, 'onBeforeinput', { inputType: 'insertLineBreak', isComposing: true, preventDefault })
      expect(preventDefault).not.toHaveBeenCalled()
      triggerHost(field, 'onBeforeinput', { inputType: 'insertLineBreak', isComposing: false, preventDefault })
      expect(preventDefault).toHaveBeenCalledOnce()

      field.value = 'Plan\nreview'
      triggerHost(field, 'onInputCapture', { target: field, isComposing: true })
      expect(field.value).toBe('Plan\nreview')
      triggerHost(field, 'onInputCapture', { target: field })
      expect(field.value).toBe('Plan review')
      triggerHost(field, 'onInput', { target: field })
      await settle()
      const save = findHostNode(root, node => node.type === 'button' && hostText(node).includes('duty.todo.actions.save'))!
      triggerHost(save, 'onClick')
      await settle()
      expect(state.saves[0]?.title).toBe('Plan review')
    } finally {
      media.mockRestore()
    }
  })
})

describe('TodoAddModal tag-first assignees', () => {
  it('offers only the author until friends are tagged, with a hint to tag them', async () => {
    const { root } = await mountAdd()

    expect(ids(picker(root).props.candidates)).toEqual([1])
    expect(ids(tagSelector(root).props.friends)).toEqual([3, 7, 5])
    expect(hostText(root)).toContain('duty.todo.labels.assigneeTagHint')
  })

  it('offers the author then the tagged friends in tag order', async () => {
    const { root } = await mountAdd()

    triggerHost(tagSelector(root), 'onUpdate:modelValue', [5, 7])
    await settle()

    expect(ids(picker(root).props.candidates)).toEqual([1, 5, 7])
    expect(hostText(root)).not.toContain('duty.todo.labels.assigneeTagHint')
  })

  it('untagging a friend drops their assignment, and unassigning keeps the tag', async () => {
    const { root } = await mountAdd()
    triggerHost(tagSelector(root), 'onUpdate:modelValue', [7, 3])
    await settle()
    triggerHost(picker(root), 'onUpdate:modelValue', [1, 7, 3])
    await settle()

    triggerHost(tagSelector(root), 'onUpdate:modelValue', [3])
    await settle()
    expect(picker(root).props.modelValue).toEqual([1, 3])
    expect(ids(picker(root).props.candidates)).toEqual([1, 3])

    triggerHost(picker(root), 'onUpdate:modelValue', [1])
    await settle()
    expect(tagSelector(root).props.modelValue).toEqual([3])
  })

  it('saves every tag and assignee when the optional due date is cleared', async () => {
    const { root, state } = await mountAdd()
    triggerHost(tagSelector(root), 'onUpdate:modelValue', [7, 3])
    await settle()
    triggerHost(picker(root), 'onUpdate:modelValue', [7])
    await settle()
    const titleInput = findHostNode(root, node => node.type === 'input' && node.props.id === 'todo-add-title')!
    // The save resets the title, and v-model then asks the input for its root node.
    Object.assign(titleInput, { getRootNode: () => ({}) })
    triggerHost(titleInput, 'onInput', { target: { value: 'Plan' } })
    await settle()

    const date = findHostNode(root, node => node.type === 'date-picker-field')!
    expect(date.props.clearLabel).toBe('duty.todo.fields.clearDueDate')
    triggerHost(date, 'onUpdate:modelValue', '2026-08-01')
    await settle()
    expect(date.props.modelValue).toBe('2026-08-01')
    triggerHost(date, 'onUpdate:modelValue', '')
    await settle()

    triggerHost(findHostNode(root, node => node.type === 'button' && hostText(node).includes('duty.todo.actions.save'))!, 'onClick')
    await settle()

    expect(state.saves).toHaveLength(1)
    expect(state.saves[0]).toMatchObject({ title: 'Plan', dueDate: undefined, tagFriendIds: [7, 3], assigneeIds: [7] })
  })

  it('places the tag selector before the assignee picker', async () => {
    const { root } = await mountAdd()
    const order: string[] = []
    const walk = (node: HostNode) => {
      if (node.type === 'friend-tag-selector' || node.type === 'todo-assignee-picker') order.push(node.type)
      node.children.forEach(walk)
    }
    walk(root)
    expect(order).toEqual(['friend-tag-selector', 'todo-assignee-picker'])
  })
})
