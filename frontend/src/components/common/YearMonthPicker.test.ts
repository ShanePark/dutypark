import { describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick } from 'vue'
import { createHostWrapper, findHostNode, findHostNodes, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'
import YearMonthPicker from './YearMonthPicker.vue'
import source from './YearMonthPicker.vue?raw'

vi.mock('vue-i18n', () => ({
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

describe('YearMonthPicker (B5)', () => {
  it('titles the phone header "연월 선택" with a close X and names the dialog by it', () => {
    const root = mount()
    const phoneHeader = byClass(root, 'modal-header').find(node => String(node.props.class).includes('m-only'))!
    const title = findHostNode(phoneHeader, node => node.type === 'h2')!
    expect(hostText(title)).toBe('t:common.calendar.pickerTitle')
    expect(findHostNode(root, node => node.props['data-modal'] === 'true')?.props['aria-labelledby']).toBe(title.props.id)
    expect(byLabel(phoneHeader, 't:common.actions.close')).toHaveLength(1)
  })

  it('keeps the desktop header with the year stepper, hidden on phones', () => {
    const root = mount()
    const desktopHeader = byClass(root, 'modal-header').find(node => String(node.props.class).includes('m-hidden'))
    expect(desktopHeader).toBeTruthy()
    expect(byLabel(desktopHeader!, 't:common.calendar.previousYear')).toHaveLength(1)
  })

  it('moves the year stepper to the top of the phone body above the 4×3 grid', () => {
    const root = mount()
    const body = byClass(root, 'modal-body-form-compact')[0]!
    const phoneYearNav = byClass(body, 'year-month-picker__year-nav')[0]!
    expect(String(phoneYearNav.props.class)).toContain('m-only')
    expect(body.children.indexOf(phoneYearNav)).toBe(0)
    const grid = byClass(body, 'grid-cols-4')[0]!
    expect(findHostNodes(grid, node => node.type === 'button')).toHaveLength(12)
  })

  it('steps the year from either stepper', async () => {
    const root = mount()
    const [desktopNext, phoneNext] = byLabel(root, 't:common.calendar.nextYear')
    triggerHost(phoneNext!, 'onClick')
    await nextTick()
    expect(hostText(root)).toContain('2027')
    triggerHost(desktopNext!, 'onClick')
    await nextTick()
    expect(hostText(root)).toContain('2028')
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
