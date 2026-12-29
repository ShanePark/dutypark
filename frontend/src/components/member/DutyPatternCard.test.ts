import { afterEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick } from 'vue'
import { findHostNode, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'
import type { MyDutyPatternDto } from '@/types'
import DutyPatternCard from './DutyPatternCard.vue'

const mocks = vi.hoisted(() => ({
  getMyPattern: vi.fn(),
  updateMyPattern: vi.fn(),
  deleteMyPattern: vi.fn(),
  confirmAction: vi.fn().mockResolvedValue(false),
}))
vi.mock('@/api/duty', () => ({ dutyApi: mocks }))
vi.mock('@/composables/useSwal', () => ({ useSwal: () => mocks }))
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => key }) }))
vi.mock('@/utils/resolveApiError', () => ({ resolveApiErrorMessage: vi.fn() }))
vi.mock('@/components/common/BaseModal.vue', () => ({
  default: defineComponent({
    props: ['isOpen'],
    setup: (props, { slots }) => () => props.isOpen ? h('dialog', slots.default?.()) : null,
  }),
}))
vi.mock('@/components/duty/DutyTypePicker.vue', () => ({
  default: defineComponent({ setup: () => () => h('picker') }),
}))

const day = { id: 1, name: 'Day', color: null }
const night = { id: 2, name: 'Night', color: null }
const saved: MyDutyPatternDto = {
  configurable: true,
  reason: null,
  dutyTypes: [day, night],
  pattern: {
    days: [
      { weekday: 'FRIDAY', dutyType: day },
      { weekday: 'MONDAY', dutyType: night },
    ],
    holidayOff: false,
    effectiveFrom: '2026-01-01',
  },
}

let app: ReturnType<typeof mountHost>['app']
afterEach(() => {
  app.unmount()
  vi.clearAllMocks()
})

async function open(data = saved) {
  mocks.getMyPattern.mockResolvedValue(data)
  const mounted = mountHost(DutyPatternCard)
  app = mounted.app
  await Promise.resolve()
  await nextTick()
  const root = mounted.root
  triggerHost(findHostNode(root, node => node.type === 'button')!, 'onClick')
  await nextTick()
  const modal = findHostNode(root, node => node.type === 'dialog')!
  const button = (key: string) => findHostNode(modal, node =>
    node.type === 'button' && hostText(node).includes('member.dutyPattern.' + key))!
  const submit = button(data.pattern ? 'actions.update' : 'actions.save')
  async function click(node: HostNode) {
    triggerHost(node, 'onClick')
    await nextTick()
  }
  return { root, button, submit, click }
}

describe('duty pattern editor', () => {
  it('keeps the submit label on one line in a narrow footer', async () => {
    const { submit } = await open()
    const classes = String(submit.props.class).split(/\s+/)
    expect(classes).toEqual(expect.arrayContaining(['whitespace-nowrap', 'px-2', 'sm:px-4']))
  })

  it('keeps reset scope next to the save action and allows initial setup with defaults', async () => {
    const { submit, click } = await open({ ...saved, pattern: null })
    expect(hostText(submit.parent!.parent!)).toContain('member.dutyPattern.resetWarning')
    expect(submit.props.disabled).toBe(false)
    await click(submit)
    expect(mocks.confirmAction).toHaveBeenCalledWith(expect.objectContaining({ message: 'member.dutyPattern.messages.saveConfirm' }))
    expect(mocks.updateMyPattern).not.toHaveBeenCalled()
  })

  it('ignores assignment order and restores a non-default type when reselecting a saved day', async () => {
    const { submit, button, click } = await open()
    expect(submit.props.disabled).toBe(true)
    await click(submit)
    expect(mocks.confirmAction).not.toHaveBeenCalled()
    await click(button('weekdays.monday'))
    expect(submit.props.disabled).toBe(false)
    await click(button('weekdays.monday'))
    expect(submit.props.disabled).toBe(true)
    await click(button('weekdays.sunday'))
    expect(submit.props.disabled).toBe(false)
    await click(button('weekdays.sunday'))
    expect(submit.props.disabled).toBe(true)
    await click(button('actions.delete'))
    expect(mocks.confirmAction).toHaveBeenCalledWith(expect.objectContaining({ message: 'member.dutyPattern.messages.deleteConfirm' }))
    expect(mocks.deleteMyPattern).not.toHaveBeenCalled()
  })

  it('detects and reverts duty type and holiday changes independently', async () => {
    const { root, submit } = await open()
    const monday = findHostNode(root, node => node.type === 'picker' && node.props.label === 'member.dutyPattern.weekdays.monday')!
    triggerHost(monday, 'onUpdate:modelValue', day.id)
    await nextTick()
    expect(submit.props.disabled).toBe(false)
    triggerHost(monday, 'onUpdate:modelValue', night.id)
    await nextTick()
    expect(submit.props.disabled).toBe(true)
    const checkbox = findHostNode(root, node => node.type === 'input')!
    for (const checked of [true, false]) {
      Object.assign(checkbox, { checked })
      triggerHost(checkbox, 'onChange', { target: checkbox })
      await nextTick()
      expect(submit.props.disabled).toBe(!checked)
    }
  })

  it('blocks empty selections and restored hidden duty types', async () => {
    const { submit, button, click } = await open({ ...saved, dutyTypes: [day] })
    expect(submit.props.disabled).toBe(true)
    await click(button('weekdays.monday'))
    expect(submit.props.disabled).toBe(false)
    await click(button('weekdays.friday'))
    expect(submit.props.disabled).toBe(true)
    await click(button('weekdays.monday'))
    expect(submit.props.disabled).toBe(true)
  })
})
