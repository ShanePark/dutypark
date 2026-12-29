import { describe, expect, it, vi } from 'vitest'
import { h, nextTick } from 'vue'
import ddayDetailModalSource from './DDayDetailModal.vue?raw'
import {
  createHostWrapper,
  findHostNode,
  findHostNodes,
  hostText,
  mountHost,
  triggerHost,
  type HostNode,
} from '@/test/hostRenderer'

const mocks = vi.hoisted(() => ({ t: vi.fn((key: string) => key) }))

vi.mock('@/i18n', () => ({
  getCurrentLocale: () => 'ko',
  translateGlobal: (key: string) => key,
  i18n: { global: { locale: { value: 'ko' }, t: (key: string) => key } },
}))

vi.mock('vue-i18n', async () => {
  const { ref } = await import('vue')
  return { useI18n: () => ({ t: mocks.t, locale: ref('ko') }) }
})

vi.mock('@lucide/vue', async () => {
  const { defineComponent, h } = await import('vue')
  const icon = defineComponent({ setup: () => () => h('svg') })
  return { X: icon, Star: icon, Pencil: icon, Trash2: icon, Lock: icon, CalendarCheck: icon, Loader2: icon }
})

vi.mock('@/components/common/BaseModal.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return {
    default: defineComponent({
      props: { isOpen: Boolean },
      setup(props, { slots }) {
        return () => props.isOpen ? h('div', { 'data-test': 'modal' }, slots.default?.()) : null
      },
    }),
  }
})

const { default: DDayDetailModal } = await import('./DDayDetailModal.vue')

function dday(calc: number) {
  return { id: 7, title: '시험', date: '2026-11-14', isPrivate: false, calc, dDayText: `D-${calc}` }
}

function mountModal(options: { calc?: number; canEdit?: boolean; isPinned?: boolean } = {}) {
  const pins: unknown[] = []
  const mounted = mountHost(createHostWrapper(() => h(DDayDetailModal, {
    isOpen: true,
    dday: dday(options.calc ?? 10),
    isPinned: options.isPinned ?? false,
    canEdit: options.canEdit ?? true,
    onTogglePin: (value: unknown) => pins.push(value),
  })))
  return { ...mounted, pins }
}

const classOf = (node: HostNode) => String(node.props.class ?? '')
const hasClass = (className: string) => (node: HostNode) => classOf(node).split(/\s+/).includes(className)

function footer(root: HostNode): HostNode {
  const node = findHostNode(root, hasClass('modal-actions'))
  if (!node) throw new Error('Could not find footer')
  return node
}

describe('DDayDetailModal', () => {
  it('shows the date in the shared display format', async () => {
    const { root } = mountModal()
    await nextTick()
    expect(hostText(root)).toContain('2026.11.14 (토)')
  })

  it.each([
    [-2, 'past'],
    [0, 'urgent'],
    [3, 'urgent'],
    [4, 'soon'],
    [14, 'soon'],
    [15, 'future'],
  ])('gives D%s the list colour state %s on phones', async (calc, state) => {
    const { root } = mountModal({ calc })
    await nextTick()
    const badge = findHostNode(root, hasClass('dday-detail-badge'))
    expect(badge).not.toBeNull()
    expect(classOf(badge!)).toContain(`dday-detail-badge--${state}`)
  })

  it('keeps tinted phone badges readable, with no white text on yellow', () => {
    const phone = ddayDetailModalSource.slice(ddayDetailModalSource.indexOf('@media (max-width: 639px)'))
    expect(phone).toMatch(/\.dday-detail-badge--soon\s*\{[^}]*color: var\(--dp-warning-hover\)/)
    expect(phone).toMatch(/\.dday-detail-badge--urgent\s*\{[^}]*color: var\(--dp-danger-hover\)/)
    expect(phone).not.toContain('--dp-text-on-dark')
  })

  it('uses the shared switch for the pin on phones and keeps the desktop toggle', async () => {
    const { root, pins } = mountModal({ isPinned: true })
    await nextTick()
    const toggle = findHostNode(root, node => node.props.role === 'switch')
    expect(toggle).not.toBeNull()
    expect(classOf(toggle!)).toContain('m-only')
    expect(toggle!.props['aria-checked']).toBe(true)
    expect(toggle!.props['aria-label']).toBe('duty.ddayDetail.pin')

    triggerHost(toggle!, 'onClick')
    expect(pins).toHaveLength(1)
    expect(ddayDetailModalSource).toMatch(/class="m-hidden relative inline-flex h-6 w-11/)
  })

  it('separates outlined deletion from the primary edit action on both layouts', () => {
    const { root } = mountModal()
    const actions = footer(root)
    const buttons = findHostNodes(actions, node => node.type === 'button')
    expect(buttons.map(button => hostText(button).trim())).toEqual([
      'common.actions.delete', 'common.actions.close', 'duty.ddayDetail.edit',
    ])
    expect(classOf(buttons[0]!)).toContain('border-dp-danger-border')
    expect(classOf(buttons[0]!)).not.toContain('m-btn-danger')
    expect(classOf(buttons[2]!)).toContain('btn-primary')
    expect(buttons[0]!.parent).not.toBe(buttons[2]!.parent)
    expect(classOf(actions)).toContain('modal-actions-between')
  })

  it('keeps edit and delete in the footer but drops the phone close', async () => {
    const { root } = mountModal({ canEdit: true })
    await nextTick()
    const node = footer(root)
    expect(classOf(node)).not.toContain('m-hidden')
    const close = findHostNodes(node, candidate => candidate.type === 'button')
      .find(button => hostText(button).includes('common.actions.close'))
    expect(close).toBeDefined()
    expect(classOf(close!)).toContain('m-hidden')
  })

  it('has no phone footer when the reader cannot manage the D-Day', async () => {
    const { root } = mountModal({ canEdit: false })
    await nextTick()
    expect(classOf(footer(root))).toContain('m-hidden')
  })
})
