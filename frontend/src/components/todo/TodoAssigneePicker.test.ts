import { afterEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick, reactive } from 'vue'
import { createHostWrapper, findHostNode, findHostNodes, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => key }) }))
vi.doMock('@/components/common/ProfileAvatar.vue', () => ({
  default: defineComponent({ inheritAttrs: false, setup: (_props, { attrs }) => () => h('profile-avatar', attrs) }),
}))

const { default: TodoAssigneePicker } = await import('./TodoAssigneePicker.vue')

const candidates = [
  { id: 1, name: '' },
  { id: 7, name: 'Kim' },
  { id: 3, name: 'Lee' },
]

const apps: Array<ReturnType<typeof mountHost>['app']> = []
afterEach(() => { apps.splice(0).forEach(app => app.unmount()) })

function mountPicker(props: Record<string, unknown>) {
  const events = reactive({
    toggles: [] as Array<{ memberId: number; assigned: boolean }>,
    models: [] as number[][],
  })
  const mounted = mountHost(createHostWrapper(() => h(TodoAssigneePicker, {
    candidates,
    currentMemberId: 1,
    ...props,
    onToggle: (payload: { memberId: number; assigned: boolean }) => events.toggles.push(payload),
    'onUpdate:modelValue': (ids: number[]) => events.models.push(ids),
  })))
  apps.push(mounted.app)
  return { root: mounted.root, events }
}

function pills(root: HostNode) {
  return findHostNodes(root, node => node.type === 'button')
}

describe('TodoAssigneePicker', () => {
  it('renders candidates in given order with me label', () => {
    const { root } = mountPicker({ selectedIds: [] })
    const buttons = pills(root)
    expect(buttons.map(button => button.props.type)).toEqual(['button', 'button', 'button'])
    expect(buttons.map(button => hostText(button).trim())).toEqual(['duty.todo.labels.me', 'Kim', 'Lee'])
  })

  it('click emits toggle with next state', async () => {
    const { root, events } = mountPicker({ selectedIds: [7] })
    triggerHost(pills(root)[1]!, 'onClick')
    triggerHost(pills(root)[2]!, 'onClick')
    await nextTick()
    expect(events.toggles).toEqual([
      { memberId: 7, assigned: false },
      { memberId: 3, assigned: true },
    ])
    expect(events.models).toEqual([])
  })

  it('v-model mode emits update:modelValue', async () => {
    const { root, events } = mountPicker({ modelValue: [7] })
    triggerHost(pills(root)[0]!, 'onClick')
    triggerHost(pills(root)[1]!, 'onClick')
    await nextTick()
    expect(events.models).toEqual([[7, 1], []])
    expect(events.toggles).toEqual([
      { memberId: 1, assigned: true },
      { memberId: 7, assigned: false },
    ])
  })

  it('disabled pills do not emit', async () => {
    const { root, events } = mountPicker({ modelValue: [], disabled: true })
    const buttons = pills(root)
    expect(buttons.every(button => button.props.disabled === true)).toBe(true)
    triggerHost(buttons[1]!, 'onClick')
    await nextTick()
    expect(events.toggles).toEqual([])
    expect(events.models).toEqual([])
  })

  it('pressed pills expose aria-pressed true', () => {
    const { root } = mountPicker({ modelValue: [1, 3], selectedIds: [7] })
    expect(pills(root).map(button => button.props['aria-pressed'])).toEqual([true, false, true])
  })

  it('names each pill once by hiding its avatar from assistive technology', () => {
    const { root } = mountPicker({ selectedIds: [] })
    const avatars = findHostNodes(root, node => node.type === 'profile-avatar')
    expect(avatars).toHaveLength(3)
    expect(avatars.every(avatar => avatar.props['aria-hidden'] === 'true')).toBe(true)
  })

  it('groups the pills so a heading can label them', () => {
    const { root } = mountPicker({ selectedIds: [], 'aria-labelledby': 'heading-id' })
    const group = findHostNode(root, node => String(node.props.class ?? '').includes('todo-assignee-picker'))!
    expect(group.props.role).toBe('group')
    expect(group.props['aria-labelledby']).toBe('heading-id')
  })
})
