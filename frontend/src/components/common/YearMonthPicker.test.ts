import { describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick, ref } from 'vue'
import { createHostWrapper, findHostNode, findHostNodes, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'
import YearMonthPicker from './YearMonthPicker.vue'
import source from './YearMonthPicker.vue?raw'

vi.mock('vue-i18n', async (importOriginal) => ({
  ...await importOriginal<typeof import('vue-i18n')>(),
  useI18n: () => ({
    t: (key: string, values?: Record<string, unknown>) => (values ? `t:${key}:${JSON.stringify(values)}` : `t:${key}`),
    locale: { value: 'ko' },
  }),
}))
vi.mock('@/components/common/BaseModal.vue', () => ({
  default: defineComponent({
    props: { isOpen: Boolean, ariaLabelledby: String },
    setup: (props, { slots, attrs }) => () => (props.isOpen ? h('div', { ...attrs, 'data-modal': 'true', 'aria-labelledby': props.ariaLabelledby }, slots.default?.()) : null),
  }),
}))

const template = source.slice(source.indexOf('<template>'), source.lastIndexOf('</template>'))

function mount(handlers: Record<string, unknown> = {}) {
  return mountHost(createHostWrapper(() => h(YearMonthPicker, {
    isOpen: true,
    currentYear: 2026,
    currentMonth: 4,
    ...handlers,
  }))).root
}

function byClass(root: HostNode, className: string) {
  return findHostNodes(root, node => String(node.props.class ?? '').split(/\s+/).includes(className))
}

function byLabel(root: HostNode, label: string) {
  return findHostNodes(root, node => node.props['aria-label'] === label)
}

describe('YearMonthPicker', () => {
  it('titles the phone header "연월 선택" with a close X and names the dialog by it', () => {
    const root = mount()
    const phoneHeader = byClass(root, 'modal-header').find(node => String(node.props.class).includes('m-only'))!
    const title = findHostNode(phoneHeader, node => node.type === 'h2')!
    expect(hostText(title)).toBe('t:common.calendar.pickerTitle')
    expect(findHostNode(root, node => node.props['data-modal'] === 'true')?.props['aria-labelledby']).toBe(title.props.id)
    expect(byLabel(phoneHeader, 't:common.actions.close')).toHaveLength(1)
  })

  it('uses one labelled year selector above the 4×3 grid at every width, without stepper buttons', () => {
    const root = mount()
    const modal = findHostNode(root, node => node.props['data-modal'] === 'true')!
    const yearNav = byClass(root, 'year-month-picker__year-nav')[0]!
    const body = byClass(root, 'modal-body-form-compact')[0]!
    expect(modal.children.indexOf(yearNav)).toBe(modal.children.indexOf(body) - 1)
    expect(byLabel(yearNav, 't:common.datePicker.chooseYear')).toHaveLength(1)
    expect(findHostNodes(yearNav, node => node.type === 'button')).toHaveLength(0)
    expect(findHostNodes(root, node => node.type === 'select')).toHaveLength(1)
    const grid = byClass(body, 'grid-cols-4')[0]!
    expect(findHostNodes(grid, node => node.type === 'button')).toHaveLength(12)
  })

  it('recentres the shared year list and commits a distant year only after selecting a month', async () => {
    const onSelect = vi.fn()
    const root = mount({ onSelect })
    const select = byLabel(root, 't:common.datePicker.chooseYear')[0]!
    const years = () => findHostNodes(select, node => node.type === 'option').map(node => node.props.value)
    expect(select.props.value).toBe(2026)
    expect(years()).toHaveLength(101)
    expect(years()[0]).toBe(1976)
    triggerHost(select, 'onChange', { target: { value: '2036' } })
    await nextTick()
    expect(select.props.value).toBe(2036)
    expect(years().at(-1)).toBe(2086)
    expect(onSelect).not.toHaveBeenCalled()
    const grid = byClass(root, 'grid-cols-4')[0]!
    triggerHost(findHostNodes(grid, node => node.type === 'button')[7]!, 'onClick')
    expect(onSelect).toHaveBeenCalledWith(2036, 8)
  })

  it('discards an uncommitted year when cancelled and reopened', async () => {
    const open = ref(true)
    const onSelect = vi.fn()
    const { root } = mountHost(createHostWrapper(() => h(YearMonthPicker, {
      isOpen: open.value, currentYear: 2026, currentMonth: 4, onSelect,
      onClose: () => { open.value = false },
    })))
    const select = () => byLabel(root, 't:common.datePicker.chooseYear')[0]!
    triggerHost(select(), 'onChange', { target: { value: '2036' } })
    await nextTick()
    triggerHost(byClass(root, 'close-btn')[0]!, 'onClick')
    await nextTick()
    expect(open.value).toBe(false)
    open.value = true
    await nextTick()
    expect(select().props.value).toBe(2026)
    expect(onSelect).not.toHaveBeenCalled()
  })

  it('closes from the header X and from the footer 취소', () => {
    const onClose = vi.fn()
    const root = mount({ onClose })
    triggerHost(byLabel(root, 't:common.actions.close')[0]!, 'onClick')
    const footer = byClass(root, 'modal-actions')[0]!
    const [cancel] = findHostNodes(footer, node => node.type === 'button')
    expect(hostText(cancel!)).toBe('t:common.actions.cancel')
    triggerHost(cancel!, 'onClick')
    expect(onClose).toHaveBeenCalledTimes(2)
  })

  it('footer reads [취소 outline][이번 달 primary] on phones and keeps the dated label on desktop', () => {
    const onGoToThisMonth = vi.fn()
    const root = mount({ onGoToThisMonth })
    const footer = byClass(root, 'modal-actions')[0]!
    const [cancel, current] = findHostNodes(footer, node => node.type === 'button')
    expect(String(cancel!.props.class)).toContain('m-btn m-btn-outline')
    expect(String(current!.props.class)).toContain('m-btn m-btn-primary')
    expect(hostText(byClass(current!, 'm-only')[0]!)).toBe('t:common.calendar.currentMonthShort')
    expect(hostText(byClass(current!, 'm-hidden')[0]!)).toContain('t:common.calendar.thisMonth')
    triggerHost(current!, 'onClick')
    expect(onGoToThisMonth).toHaveBeenCalledTimes(1)
  })

  it('emits the picked year and month', async () => {
    const onSelect = vi.fn()
    const root = mount({ onSelect })
    const grid = byClass(root, 'grid-cols-4')[0]!
    triggerHost(findHostNodes(grid, node => node.type === 'button')[7]!, 'onClick')
    expect(onSelect).toHaveBeenCalledWith(2026, 8)
  })

  it('never says 닫기 in the footer', () => {
    const footer = template.slice(template.indexOf('modal-actions'))
    expect(footer).not.toContain("t('common.actions.close')")
  })
})
