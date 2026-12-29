import { beforeEach, describe, expect, it, vi } from 'vitest'
import { h, nextTick, reactive } from 'vue'
import dayDetailModalSource from './DayDetailModal.vue?raw'
import {
  createHostWrapper,
  findHostNode,
  findHostNodes,
  hostText,
  mountHost,
  triggerHost,
  type HostNode,
} from '@/test/hostRenderer'

const mocks = vi.hoisted(() => ({
  t: vi.fn((key: string) => key),
  showError: vi.fn(),
  showWarning: vi.fn(),
  confirm: vi.fn(),
  confirmAction: vi.fn(),
  choose: vi.fn(),
  isBlocked: vi.fn(() => false),
}))

vi.mock('@/i18n', () => ({
  getCurrentLocale: () => 'ko',
  translateGlobal: (key: string) => key,
  i18n: { global: { locale: { value: 'ko' }, t: (key: string) => key } },
}))

vi.mock('vue-i18n', async () => {
  const { ref } = await import('vue')
  return { useI18n: () => ({ t: mocks.t, locale: ref('ko') }) }
})

vi.mock('@/composables/useSwal', () => ({
  useSwal: () => ({
    showError: mocks.showError,
    showWarning: mocks.showWarning,
    confirm: mocks.confirm,
    confirmAction: mocks.confirmAction,
    choose: mocks.choose,
  }),
}))

vi.mock('@/composables/useSaveShortcut', () => ({ useSaveShortcut: () => {} }))
vi.mock('@/stores/contentFilter', () => ({ useContentFilterStore: () => ({ isBlocked: mocks.isBlocked }) }))
vi.mock('@/stores/aiScheduleConsent', () => ({ useAiScheduleConsentStore: () => ({}) }))
vi.mock('@/api/attachment', () => ({ normalizeAttachment: (value: unknown) => value }))

vi.mock('@lucide/vue', async () => {
  const { defineComponent, h } = await import('vue')
  const icon = (name: string) => defineComponent({ setup: () => () => h('svg', { 'data-icon': name }) })
  return {
    X: icon('x'),
    Plus: icon('plus'),
    ChevronLeft: icon('chevron-left'),
    AlertCircle: icon('alert-circle'),
    Eye: icon('eye'),
    Users: icon('users'),
    House: icon('house'),
    Lock: icon('lock'),
  }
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

vi.mock('@/components/common/SaveShortcutHint.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return { default: defineComponent({ setup: () => () => h('span') }) }
})

vi.mock('@/components/duty/ScheduleList.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return {
    default: defineComponent({
      emits: ['request-untag', 'edit'],
      setup(_props, { emit }) {
        return () => h('div', { 'data-test': 'schedule-list' }, [
          h('button', {
            'data-test': 'edit',
            onClick: () => emit('edit', {
              id: 's1', content: '회의', visibility: 'PRIVATE',
              startDateTime: '2026-11-29T10:00', endDateTime: '2026-11-29T11:00',
            }),
          }),
          h('button', {
            'data-test': 'request-untag',
            onClick: () => emit('request-untag', { id: 's1', content: '회의' }),
          }),
        ])
      },
    }),
  }
})

vi.mock('@/components/duty/ScheduleForm.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return {
    default: defineComponent({
      props: { form: { type: Object, required: true } },
      setup(props, { expose }) {
        expose({
          getSessionId: () => null,
          getAttachments: () => [],
          cleanup: () => {},
          discardSession: async () => {},
          isUploading: () => false,
        })
        return () => h('div', { 'data-test': 'schedule-form' }, [
          h('button', {
            'data-test': 'move-start',
            onClick: () => { props.form.startDateTime = '2026-12-01T10:00' },
          }),
          h('button', {
            'data-test': 'type-title',
            onClick: (event: { value: string }) => {
              ;(props.form as { content: string }).content = event.value
            },
          }),
          h('button', {
            'data-test': 'type-description',
            onClick: (event: { value: string }) => {
              ;(props.form as { description: string }).description = event.value
            },
          }),
        ])
      },
    }),
  }
})

const { default: DayDetailModal } = await import('./DayDetailModal.vue')

type SaveData = { complete?: (saved: boolean, errorMessage?: string) => void }

function flush() {
  return nextTick().then(() => Promise.resolve()).then(() => nextTick())
}

function mountModal(options: { canEdit: boolean }) {
  const state = reactive({ isOpen: false })
  const created: SaveData[] = []
  const untagged: unknown[] = []
  const mounted = mountHost(createHostWrapper(() => h(DayDetailModal, {
    isOpen: state.isOpen,
    date: { year: 2026, month: 11, day: 29 },
    schedules: [],
    dutyTypes: [],
    canEdit: options.canEdit,
    canEditDuty: false,
    friends: [],
    memberId: 1,
    isMyCalendar: false,
    onCreateSchedule: (data: SaveData) => created.push(data),
    onUntagSelf: (schedule: unknown) => untagged.push(schedule),
  })))
  state.isOpen = true
  return { ...mounted, created, untagged }
}

function button(root: HostNode, predicate: (node: HostNode) => boolean, label: string): HostNode {
  const node = findHostNode(root, candidate => candidate.type === 'button' && predicate(candidate))
  if (!node) throw new Error(`Could not find ${label}`)
  return node
}

const byText = (text: string) => (node: HostNode) => hostText(node).includes(text)
const byClass = (className: string) => (node: HostNode) => String(node.props.class ?? '').split(/\s+/).includes(className)

function footer(root: HostNode): HostNode | null {
  return findHostNode(root, node => byClass('day-detail-modal-footer')(node))
}

function inlineError(root: HostNode): string | null {
  const node = findHostNode(root, candidate => candidate.props.role === 'alert')
  return node ? hostText(node).trim() : null
}

async function openEditorWithTitle(root: HostNode) {
  triggerHost(button(root, byText('duty.schedule.dayDetail.add'), 'add button'), 'onClick')
  await flush()
  triggerHost(button(root, node => node.props['data-test'] === 'type-title', 'title input'), 'onClick', { value: '회의' })
  await flush()
}

beforeEach(() => {
  vi.clearAllMocks()
  mocks.isBlocked.mockReturnValue(false)
})

describe('DayDetailModal header', () => {
  it('shows the day in the shared display format', async () => {
    const { root } = mountModal({ canEdit: true })
    await flush()
    const title = findHostNode(root, node => node.type === 'h2')
    expect(hostText(title!)).toBe('2026.11.29 (일)')
  })

  it('follows a moved start while editing and restores the opened day after cancel', async () => {
    const { root } = mountModal({ canEdit: true })
    await flush()
    const heading = () => hostText(findHostNode(root, node => node.type === 'h2')!)
    triggerHost(button(root, node => node.props['data-test'] === 'edit', 'edit'), 'onClick')
    await flush()
    triggerHost(button(root, node => node.props['data-test'] === 'move-start', 'move'), 'onClick')
    await flush()
    expect(heading()).toBe('2026.12.01 (화)')
    mocks.confirmAction.mockResolvedValueOnce(true)
    triggerHost(button(root, byClass('modal-back-btn'), 'back'), 'onClick')
    await flush()
    expect(heading()).toBe('2026.11.29 (일)')
  })

  it('keeps the badge and date intact on narrow screens', () => {
    expect(dayDetailModalSource).toMatch(/\.day-detail-heading\s*\{[^}]*white-space: nowrap;/)
    expect(dayDetailModalSource).toMatch(/@container day-detail[^{}]+\{\s*\.day-detail-heading\s*\{[^}]*flex-direction: column;/)
  })

  it('offers a phone back control only while adding or editing', async () => {
    const { root } = mountModal({ canEdit: true })
    await flush()
    expect(findHostNode(root, byClass('modal-back-btn'))).toBeNull()

    triggerHost(button(root, byText('duty.schedule.dayDetail.add'), 'add button'), 'onClick')
    await flush()
    const back = button(root, byClass('modal-back-btn'), 'back button')
    expect(String(back.props.class)).toContain('m-only')
    expect(back.props['aria-label']).toBe('common.navigation.back')

    triggerHost(back, 'onClick')
    await flush()
    expect(findHostNode(root, node => node.props['data-test'] === 'schedule-form')).toBeNull()
    expect(findHostNode(root, node => node.props['data-test'] === 'schedule-list')).not.toBeNull()
  })
})

describe('DayDetailModal footer', () => {
  it('has no footer at all for a read-only day', async () => {
    const { root } = mountModal({ canEdit: false })
    await flush()
    expect(footer(root)).toBeNull()
    expect(dayDetailModalSource).not.toMatch(/v-else-if="!isCreateMode && !isEditMode"/)
  })

  it('keeps the editable footer on phones with an accent add button there', async () => {
    const { root } = mountModal({ canEdit: true })
    await flush()
    expect(String(footer(root)!.props.class)).not.toContain('m-hidden')
    const add = button(root, byText('duty.schedule.dayDetail.add'), 'add button')
    expect(String(add.props.class)).toContain('m-btn-primary')
  })

  it('labels the editor dismiss as cancel', async () => {
    const { root } = mountModal({ canEdit: true })
    await flush()
    triggerHost(button(root, byText('duty.schedule.dayDetail.add'), 'add button'), 'onClick')
    await flush()
    const labels = findHostNodes(footer(root)!, node => node.type === 'button').map(node => hostText(node).trim())
    expect(labels).toContain('common.actions.cancel')
    expect(labels).not.toContain('common.actions.close')
  })
})

describe('DayDetailModal save outcome', () => {
  it('keeps the editor open with the failure inline, then closes on success', async () => {
    const { root, created } = mountModal({ canEdit: true })
    await flush()
    await openEditorWithTitle(root)

    triggerHost(button(root, node => node.props['aria-label'] === 'duty.schedule.actions.save', 'save'), 'onClick')
    await flush()
    expect(created).toHaveLength(1)
    created[0]!.complete!(false, 'save failed')
    await flush()

    expect(inlineError(root)).toBe('save failed')
    expect(findHostNode(root, node => node.props['data-test'] === 'schedule-form')).not.toBeNull()
    expect(mocks.showError).not.toHaveBeenCalled()

    triggerHost(button(root, node => node.props['aria-label'] === 'duty.schedule.actions.save', 'save'), 'onClick')
    await flush()
    expect(inlineError(root)).toBeNull()
    created[1]!.complete!(true)
    await flush()
    expect(findHostNode(root, node => node.props['data-test'] === 'schedule-form')).toBeNull()
  })

  it('shows a blocked title inline instead of an alert', async () => {
    mocks.isBlocked.mockReturnValue(true)
    const { root, created } = mountModal({ canEdit: true })
    await flush()
    await openEditorWithTitle(root)

    triggerHost(button(root, node => node.props['aria-label'] === 'duty.schedule.actions.save', 'save'), 'onClick')
    await flush()
    expect(created).toHaveLength(0)
    expect(inlineError(root)).toBe('contentFilter.blocked')
    expect(mocks.showError).not.toHaveBeenCalled()
  })

  it('clears the inline failure once the user edits the form', async () => {
    const { root, created } = mountModal({ canEdit: true })
    await flush()
    await openEditorWithTitle(root)
    triggerHost(button(root, node => node.props['aria-label'] === 'duty.schedule.actions.save', 'save'), 'onClick')
    await flush()
    created[0]!.complete!(false, 'save failed')
    await flush()

    triggerHost(button(root, node => node.props['data-test'] === 'type-title', 'title input'), 'onClick', { value: '회의 2' })
    await flush()
    expect(inlineError(root)).toBeNull()
  })

  it('does not save a description longer than 5,000 characters', async () => {
    const { root, created } = mountModal({ canEdit: true })
    await flush()
    await openEditorWithTitle(root)
    const typeDescription = (value: string) => triggerHost(
      button(root, node => node.props['data-test'] === 'type-description', 'description input'), 'onClick', { value },
    )
    const save = () => button(root, node => node.props['aria-label'] === 'duty.schedule.actions.save', 'save')

    typeDescription('a'.repeat(5001))
    await flush()
    expect(save().props.disabled).toBe(true)
    triggerHost(save(), 'onClick')
    await flush()
    expect(created).toHaveLength(0)

    typeDescription('a'.repeat(5000))
    await flush()
    expect(save().props.disabled).toBe(false)
  })
})

describe('DayDetailModal confirmations', () => {
  it('asks to remove my tag through the shared confirmation', async () => {
    mocks.confirmAction.mockResolvedValue(true)
    const { root, untagged } = mountModal({ canEdit: true })
    await flush()
    triggerHost(button(root, node => node.props['data-test'] === 'request-untag', 'untag'), 'onClick')
    await flush()

    expect(mocks.confirmAction).toHaveBeenCalledWith({
      title: 'duty.untagConfirm.title',
      message: 'duty.untagConfirm.message',
      params: { title: '회의' },
      confirmLabel: 'duty.untagConfirm.action',
      destructive: true,
    })
    expect(untagged).toEqual([{ id: 's1', content: '회의' }])
  })

  it('keeps the tag when the confirmation is cancelled', async () => {
    mocks.confirmAction.mockResolvedValue(false)
    const { root, untagged } = mountModal({ canEdit: true })
    await flush()
    triggerHost(button(root, node => node.props['data-test'] === 'request-untag', 'untag'), 'onClick')
    await flush()
    expect(untagged).toEqual([])
  })

  it('asks before discarding changes with the shared confirmation', () => {
    expect(dayDetailModalSource).not.toContain('UntagConfirmModal')
    expect(dayDetailModalSource).toMatch(
      /confirmAction\(\{\s*title: 'common\.unsavedChanges\.title',\s*message: 'common\.unsavedChanges\.message',\s*confirmLabel: 'common\.unsavedChanges\.discard',\s*destructive: true,\s*animation: false,\s*\}\)/,
    )
    expect(dayDetailModalSource).not.toMatch(/\bconfirm\(/)
  })

  it('shows the latest version dates in the shared display format', () => {
    expect(dayDetailModalSource).not.toContain('toLocaleString()')
    expect(dayDetailModalSource).toContain('formatDisplayDateRange(latestEditingSchedule.startDateTime, latestEditingSchedule.endDateTime)')
  })
})
