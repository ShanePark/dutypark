import { describe, expect, it, vi } from 'vitest'
import { h, nextTick, reactive } from 'vue'
import {
  createHostWrapper,
  findHostNode,
  findHostNodes,
  hostText,
  mountHost,
  triggerHost,
  type HostNode,
} from '@/test/hostRenderer'

vi.mock('@/i18n', () => ({
  getCurrentLocale: () => 'ko',
  translateGlobal: (key: string) => key,
  i18n: { global: { locale: { value: 'ko' }, t: (key: string) => key } },
}))

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => key }) }))

vi.mock('@lucide/vue', async () => {
  const { defineComponent, h } = await import('vue')
  const icon = defineComponent({ setup: () => () => h('svg') })
  return { Check: icon, Clock: icon, X: icon }
})

vi.mock('@/components/common/FileUploader.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return { default: defineComponent({ setup: () => () => h('div') }) }
})

vi.mock('@/components/common/CharacterCounter.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return { default: defineComponent({ setup: () => () => h('span') }) }
})

vi.mock('@/components/common/FriendTagSelector.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return { default: defineComponent({ setup: () => () => h('div') }) }
})

vi.mock('@/components/common/DatePickerField.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return {
    default: defineComponent({
      props: { modelValue: String, invalid: Boolean, readonly: Boolean },
      emits: ['update:modelValue'],
      setup(props, { emit }) {
        return () => h('button', {
          type: 'button',
          'data-test': 'date-picker',
          'data-invalid': props.invalid,
          onPick: (event: { value: string }) => emit('update:modelValue', event.value),
        })
      },
    }),
  }
})

const { default: ScheduleForm } = await import('./ScheduleForm.vue')

function mountForm(form: { content: string; startDateTime: string; endDateTime: string }) {
  const state = reactive({ description: '', visibility: 'FAMILY' as const, tagFriendIds: [] as number[], ...form })
  const mounted = mountHost(createHostWrapper(() => h(ScheduleForm, {
    form: state,
    editAttachments: [],
    visibilityOptions: [],
    isEditMode: true,
    friends: [],
    canTagFriends: false,
    selectedTagSummaries: [],
  })))
  return { ...mounted, state }
}

function titleInput(root: HostNode): HostNode {
  const node = findHostNode(root, candidate => candidate.type === 'input' && candidate.props.type === 'text')
  if (!node) throw new Error('Could not find the title input')
  return node
}

function datePickers(root: HostNode): HostNode[] {
  return findHostNodes(root, node => node.props['data-test'] === 'date-picker')
}

function timeInputs(root: HostNode): HostNode[] {
  return findHostNodes(root, node => node.type === 'input' && node.props.type === 'time')
}

describe('ScheduleForm validation timing', () => {
  it('does not mark an untouched empty title as invalid', async () => {
    const { root } = mountForm({ content: '', startDateTime: '2026-11-29T00:00', endDateTime: '2026-11-29T00:00' })
    await nextTick()
    expect(titleInput(root).props['aria-invalid']).toBe(false)
  })

  it('marks the empty title once the user leaves the field', async () => {
    const { root } = mountForm({ content: '', startDateTime: '2026-11-29T00:00', endDateTime: '2026-11-29T00:00' })
    await nextTick()
    triggerHost(titleInput(root), 'onBlur')
    await nextTick()
    expect(titleInput(root).props['aria-invalid']).toBe(true)
  })

  it('marks a title the user clears', async () => {
    const { root, state } = mountForm({ content: '회의', startDateTime: '2026-11-29T00:00', endDateTime: '2026-11-29T00:00' })
    await nextTick()
    triggerHost(titleInput(root), 'onInput', { target: { value: '' } })
    await nextTick()
    expect(state.content).toBe('')
    expect(titleInput(root).props['aria-invalid']).toBe(true)
  })

  it.each([0, 1])('explains explicit midnight in time field %i and lets the user finish typing 00:30', async index => {
    const { root, state } = mountForm({ content: '회의', startDateTime: '2026-11-29T10:00', endDateTime: '2026-11-30T12:00' })
    const hint = () => findHostNode(root, node => node.props.role === 'status')
    expect(hint()).toBeNull()
    const input = timeInputs(root)[index]!
    triggerHost(input, 'onInput', { target: { value: '00:00' } })
    await nextTick()
    expect(hostText(hint()!)).toBe('duty.schedule.time.midnightHint')
    expect(timeInputs(root)[index]).toBe(input)
    triggerHost(input, 'onInput', { target: { value: '00:30' } })
    await nextTick()
    expect(index ? state.endDateTime : state.startDateTime).toMatch(/T00:30$/)
    expect(hint()).toBeNull()

    triggerHost(input, 'onInput', { target: { value: '00:00' } })
    await nextTick()
    triggerHost(input, 'onBlur')
    await nextTick()
    expect(index ? state.endDateTime : state.startDateTime).toMatch(/T00:00$/)
    if (index === 0) expect(state.endDateTime).toBe('2026-11-30T12:00')
    expect(timeInputs(root)).not.toContain(input)
    expect(hint()).not.toBeNull()
  })

  it('leaves an inherited broken range unmarked until the user changes it', async () => {
    const { root, state } = mountForm({ content: '회의', startDateTime: '2026-11-29T10:00', endDateTime: '2026-11-29T09:00' })
    await nextTick()
    expect(datePickers(root).map(node => node.props['data-invalid'])).toEqual([false, false])
    expect(timeInputs(root).map(node => node.props['aria-invalid'])).toEqual([false, false])

    triggerHost(timeInputs(root)[1]!, 'onInput', { target: { value: '08:00' } })
    await nextTick()
    expect(state.endDateTime).toBe('2026-11-29T08:00')
    expect(datePickers(root).map(node => node.props['data-invalid'])).toEqual([true, true])
    expect(timeInputs(root).map(node => node.props['aria-invalid'])).toEqual([true, true])
    const alert = findHostNode(root, node => node.props.role === 'alert')
    expect(alert?.props.id).toBeTruthy()
    expect(hostText(alert!)).toBe('duty.schedule.validation.endBeforeStart')
    for (const field of [...datePickers(root), ...timeInputs(root)]) {
      expect(field.props['aria-describedby']).toBe(alert!.props.id)
    }

    triggerHost(datePickers(root)[1]!, 'onPick', { value: '2026-11-30' })
    await nextTick()
    expect(findHostNode(root, node => node.props.role === 'alert')).toBeNull()
    expect(timeInputs(root)[1]!.props['aria-describedby']).toBeUndefined()
  })
})

describe('ScheduleForm description length', () => {
  function descriptionInput(root: HostNode): HostNode {
    const node = findHostNode(root, candidate => candidate.type === 'textarea')
    if (!node) throw new Error('Could not find the description input')
    return node
  }

  function lengthError(root: HostNode): HostNode | null {
    return findHostNode(root, node => node.props['data-test'] === 'description-length-error')
  }

  it('accepts a description of exactly 5,000 characters without truncating input', async () => {
    const { root, state } = mountForm({ content: '회의', startDateTime: '2026-11-29T00:00', endDateTime: '2026-11-29T00:00' })
    triggerHost(descriptionInput(root), 'onInput', { target: { value: 'a'.repeat(5000) } })
    await nextTick()
    expect(state.description).toHaveLength(5000)
    expect(descriptionInput(root).props.maxlength).toBeUndefined()
    expect(descriptionInput(root).props['aria-invalid']).toBe(false)
    expect(lengthError(root)).toBeNull()
  })

  it('flags a description longer than 5,000 characters instead of cutting it', async () => {
    const { root, state } = mountForm({ content: '회의', startDateTime: '2026-11-29T00:00', endDateTime: '2026-11-29T00:00' })
    triggerHost(descriptionInput(root), 'onInput', { target: { value: 'a'.repeat(5001) } })
    await nextTick()
    expect(state.description).toHaveLength(5001)
    expect(descriptionInput(root).props['aria-invalid']).toBe(true)
    expect(hostText(lengthError(root)!)).toContain('apiErrors.schedule.description.length')
  })
})
