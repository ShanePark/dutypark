import { beforeEach, describe, expect, it, vi } from 'vitest'
import { h, nextTick, reactive } from 'vue'
import ddayModalSource from './DDayModal.vue?raw'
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
  icon: null as unknown,
  t: vi.fn((key: string) => key),
}))

vi.mock('@/i18n', () => ({
  getCurrentLocale: () => 'ko',
  translateGlobal: (key: string) => key,
  i18n: { global: { locale: { value: 'ko' }, t: (key: string) => key } },
}))

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: mocks.t }),
  createI18n: () => ({ global: { locale: { value: 'ko' }, t: mocks.t } }),
}))

vi.doMock('vue-i18n', () => ({
  useI18n: () => ({ t: mocks.t }),
  createI18n: () => ({ global: { locale: { value: 'ko' }, t: mocks.t } }),
}))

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

vi.mock('@/components/common/CharacterCounter.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return {
    default: defineComponent({
      setup() {
        return () => h('span')
      },
    }),
  }
})

vi.mock('@/components/common/DatePickerField.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return {
    default: defineComponent({
      props: { modelValue: String, disabled: Boolean, invalid: Boolean },
      emits: ['update:modelValue'],
      setup(props, { emit }) {
        return () => h('button', {
          type: 'button',
          disabled: props.disabled,
          'data-test': 'date-picker',
          'data-invalid': props.invalid,
          onClear: () => emit('update:modelValue', ''),
        })
      },
    }),
  }
})

vi.mock('@lucide/vue', async () => {
  const { defineComponent, h } = await import('vue')
  const icon = defineComponent({
    setup() {
      return () => h('span')
    },
  })
  mocks.icon = icon
  return {
    X: icon,
    RotateCcw: icon,
    Lock: icon,
    Unlock: icon,
    Loader2: icon,
    AlertCircle: icon,
  }
})

const { default: DDayModal } = await import('./DDayModal.vue')

function flush() {
  return nextTick().then(() => Promise.resolve()).then(() => nextTick())
}

function buttonByClass(root: HostNode, className: string): HostNode {
  const button = findHostNode(root, (node) =>
    node.type === 'button' && String(node.props.class ?? '').includes(className)
  )
  if (!button) throw new Error(`Could not find button with class ${className}`)
  return button
}

function textInput(root: HostNode): HostNode {
  const input = findHostNode(root, (node) => node.type === 'input' && node.props.type === 'text')
  if (!input) throw new Error('Could not find D-Day title input')
  return input
}

function mountDday() {
  const state = reactive<{
    isOpen: boolean
    isSubmitting: boolean
    error: string | null
    dday: null | { id?: number; title: string; date: string; isPrivate: boolean }
  }>({
    isOpen: false,
    isSubmitting: false,
    error: null,
    dday: null,
  })
  const saved: Array<{ id?: number; title: string; date: string; isPrivate: boolean }> = []

  const wrapper = createHostWrapper(() => h(DDayModal, {
    isOpen: state.isOpen,
    isSubmitting: state.isSubmitting,
    error: state.error,
    dday: state.dday,
    onSave: (dday) => {
      saved.push(dday)
      state.isSubmitting = true
    },
    onClose: () => {
      state.isOpen = false
    },
  }))
  const mounted = mountHost(wrapper)
  state.isOpen = true

  return { ...mounted, state, saved }
}

describe('DDayModal save state', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })

  it('keeps the entered title and blocks duplicate clicks while saving', async () => {
    const mounted = mountDday()
    await flush()

    triggerHost(textInput(mounted.root), 'onInput', { target: { value: '여행' } })
    await flush()
    const saveButton = buttonByClass(mounted.root, 'bg-dp-accent')

    triggerHost(saveButton, 'onClick')
    await flush()

    expect(mounted.saved).toEqual([{
      title: '여행',
      date: expect.any(String),
      isPrivate: false,
    }])
    expect(mounted.state.isSubmitting).toBe(true)
    expect(saveButton.props.disabled).toBe(true)
    expect(hostText(saveButton)).toContain('duty.ddayModal.saving')

    triggerHost(saveButton, 'onClick')
    expect(mounted.saved).toHaveLength(1)

    mounted.state.isSubmitting = false
    await flush()
    expect(buttonByClass(mounted.root, 'bg-dp-accent').props.disabled).toBe(false)
  })
})

function datePicker(root: HostNode): HostNode {
  const node = findHostNode(root, (candidate) => candidate.props['data-test'] === 'date-picker')
  if (!node) throw new Error('Could not find the date picker')
  return node
}

function inlineError(root: HostNode): string | null {
  const node = findHostNode(root, (candidate) => candidate.props.role === 'alert')
  return node ? hostText(node).trim() : null
}

describe('DDayModal validation and errors', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })

  it('opens without invalid chrome and keeps save disabled until the title is filled', async () => {
    const mounted = mountDday()
    await flush()

    expect(textInput(mounted.root).props['aria-invalid']).toBe(false)
    expect(datePicker(mounted.root).props['data-invalid']).toBe(false)
    expect(buttonByClass(mounted.root, 'bg-dp-accent').props.disabled).toBe(true)
  })

  it('marks the title invalid once it is left empty or cleared', async () => {
    const mounted = mountDday()
    await flush()

    triggerHost(textInput(mounted.root), 'onBlur')
    await flush()
    expect(textInput(mounted.root).props['aria-invalid']).toBe(true)

    triggerHost(textInput(mounted.root), 'onInput', { target: { value: '여행' } })
    await flush()
    expect(textInput(mounted.root).props['aria-invalid']).toBe(false)
  })

  it('marks a cleared date invalid', async () => {
    const mounted = mountDday()
    await flush()

    triggerHost(datePicker(mounted.root), 'onClear')
    await flush()
    expect(datePicker(mounted.root).props['data-invalid']).toBe(true)
  })

  it('shows a save failure inline and clears it when the user edits', async () => {
    const mounted = mountDday()
    await flush()
    triggerHost(textInput(mounted.root), 'onInput', { target: { value: '여행' } })
    await flush()
    expect(inlineError(mounted.root)).toBeNull()

    mounted.state.error = 'save failed'
    await flush()
    expect(inlineError(mounted.root)).toBe('save failed')

    triggerHost(textInput(mounted.root), 'onInput', { target: { value: '여행 2' } })
    await flush()
    expect(inlineError(mounted.root)).toBeNull()
  })

  it('labels the footer dismiss as cancel, never close', async () => {
    const mounted = mountDday()
    await flush()
    const buttons = [] as string[]
    const collect = (node: HostNode) => {
      if (node.type === 'button') buttons.push(hostText(node).trim())
      node.children.forEach(collect)
    }
    collect(mounted.root)
    expect(buttons).toContain('common.actions.cancel')
    expect(buttons).not.toContain('common.actions.close')
  })

  it('uses the shared switch for privacy on phones and keeps the desktop toggle', () => {
    expect(ddayModalSource).toContain("import ToggleSwitch from '@/components/common/ToggleSwitch.vue'")
    expect(ddayModalSource).toMatch(/<ToggleSwitch[^>]*class="m-only"/)
    expect(ddayModalSource).toMatch(/class="m-hidden relative inline-flex h-6 w-11/)
  })

  it('shows each quick-date sign once, in the label', async () => {
    const mounted = mountDday()
    await flush()

    const quickButtons = findHostNodes(mounted.root, (node) =>
      node.type === 'button' && String(node.props.class ?? '').includes('date-adjust-btn')
    )
    expect(quickButtons.map((button) => hostText(button).trim())).toEqual([
      'duty.ddayModal.quick.minusWeek',
      'duty.ddayModal.quick.minusDay',
      'duty.ddayModal.quick.today',
      'duty.ddayModal.quick.plusDay',
      'duty.ddayModal.quick.plusWeek',
    ])
    const iconCounts = quickButtons.map((button) => button.children.filter((child) => child.type === 'span').length)
    expect(iconCounts).toEqual([0, 0, 1, 0, 0])
  })

  it('keeps the date controls in five equal columns with phone-sized touch targets', async () => {
    const mounted = mountDday()
    await flush()

    const row = buttonByClass(mounted.root, 'date-adjust-btn--today').parent!
    expect(row.props.class).toContain('grid-cols-5')
    expect(row.children.filter(node => node.type === 'button')).toHaveLength(5)
    expect(ddayModalSource).toMatch(/\.date-adjust-btn \{[^}]*min-height: 44px;/)
  })

  it('outlines the Today chip so it stands out on the dark surface', () => {
    expect(ddayModalSource).toMatch(/\.date-adjust-btn--today,\s*\.date-adjust-btn--today:hover \{\s*border-color: var\(--dp-accent-border\);/)
  })

  it('never offers a delete action in the editor', () => {
    expect(ddayModalSource).not.toMatch(/emit\('delete'|Trash2|common\.actions\.delete/)
  })
})
