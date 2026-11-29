import { describe, expect, it } from 'vitest'
import { computed } from 'vue'
import { useTouchedFields } from './useTouchedFields'

type Field = 'title' | 'startDate' | 'endDate'

describe('useTouchedFields (A5)', () => {
  it('shows nothing invalid on a fresh form', () => {
    const fields = useTouchedFields<Field>()

    expect(fields.isTouched('title')).toBe(false)
    expect(fields.showInvalid('title', true)).toBe(false)
  })

  it('shows a field as invalid only after it is touched and while it is invalid', () => {
    const fields = useTouchedFields<Field>()

    fields.touch('title')

    expect(fields.isTouched('title')).toBe(true)
    expect(fields.isTouched('startDate')).toBe(false)
    expect(fields.showInvalid('title', true)).toBe(true)
    expect(fields.showInvalid('title', false)).toBe(false)
    expect(fields.showInvalid('startDate', true)).toBe(false)
  })

  it('touches every field at once, for example on a submit attempt', () => {
    const fields = useTouchedFields<Field>()

    fields.touchAll()

    expect(fields.showInvalid('startDate', true)).toBe(true)
    expect(fields.showInvalid('endDate', true)).toBe(true)
  })

  it('touches only the listed fields when given some', () => {
    const fields = useTouchedFields<Field>()

    fields.touchAll(['startDate', 'endDate'])

    expect(fields.isTouched('startDate')).toBe(true)
    expect(fields.isTouched('endDate')).toBe(true)
    expect(fields.isTouched('title')).toBe(false)
  })

  it('forgets every touch on reset, for example when the form reopens', () => {
    const fields = useTouchedFields<Field>()
    fields.touch('title')
    fields.touchAll()

    fields.reset()

    expect(fields.isTouched('title')).toBe(false)
    expect(fields.showInvalid('endDate', true)).toBe(false)
  })

  it('is reactive so templates and computeds update', () => {
    const fields = useTouchedFields<Field>()
    const titleInvalid = computed(() => fields.showInvalid('title', true))
    const anyInvalid = computed(() => fields.showInvalid('endDate', true))

    expect(titleInvalid.value).toBe(false)
    fields.touch('title')
    expect(titleInvalid.value).toBe(true)

    expect(anyInvalid.value).toBe(false)
    fields.touchAll()
    expect(anyInvalid.value).toBe(true)

    fields.reset()
    expect(titleInvalid.value).toBe(false)
    expect(anyInvalid.value).toBe(false)
  })
})
