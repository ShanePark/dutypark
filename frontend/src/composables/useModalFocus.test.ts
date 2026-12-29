import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { effectScope, nextTick, shallowRef } from 'vue'
import { useModalFocus } from './useModalFocus'

class Control {
  isConnected = true
  tabIndex = 0
  disabled = false
  hidden = false

  focus() { active = this }
  matches() { return this.disabled }
  closest() { return null }
  getClientRects() { return this.hidden ? [] : [{}] }
}

let active: Control
const body = new Control()
const opener = new Control()
let scope: ReturnType<typeof effectScope>

function open(controls: Control[], manageFocus = true) {
  const panel = Object.assign(new Control(), {
    querySelectorAll: () => controls,
    contains: (el: Control): boolean => el === panel || controls.includes(el),
  })
  const ref = shallowRef<HTMLElement | null>(null)
  scope.run(() => useModalFocus(ref, { manageFocus }))
  ref.value = panel as unknown as HTMLElement
  return { panel, close: () => { ref.value = null } }
}

function tab(shiftKey = false) {
  const event = Object.assign(new Event('keydown', { cancelable: true }), { key: 'Tab', shiftKey })
  document.dispatchEvent(event)
  return event.defaultPrevented
}

describe('useModalFocus', () => {
  beforeEach(() => {
    scope = effectScope()
    opener.focus()
    vi.stubGlobal('HTMLElement', Control)
    vi.stubGlobal('document', Object.defineProperty(Object.assign(new EventTarget(), { body }), 'activeElement', { get: () => active }))
    vi.stubGlobal('getComputedStyle', () => ({ visibility: 'visible' }))
  })

  afterEach(() => {
    scope.stop()
    vi.unstubAllGlobals()
  })

  it('wraps both ends of the current tab order and restores the opener', async () => {
    const hidden = Object.assign(new Control(), { hidden: true })
    const first = new Control()
    const last = new Control()
    const omitted = Object.assign(new Control(), { tabIndex: -1 })
    const { close } = open([hidden, first, last, omitted])
    await nextTick()
    expect(active === first).toBe(true)
    expect(tab()).toBe(false)
    expect(tab(true)).toBe(true)
    expect(active === last).toBe(true)
    expect(tab()).toBe(true)
    expect(active === first).toBe(true)
    last.disabled = true
    expect(tab()).toBe(true)
    expect(active === first).toBe(true)
    close()
    await nextTick()
    expect(active === opener).toBe(true)
    expect(tab()).toBe(false)
  })

  it('keeps an empty nested modal focused and leaves teleported controls alone', async () => {
    const trigger = new Control()
    open([trigger])
    await nextTick()
    const { panel, close } = open([])
    await nextTick()
    expect(active === panel).toBe(true)
    body.focus()
    expect(tab()).toBe(true)
    expect(active === panel).toBe(true)
    new Control().focus()
    expect(tab()).toBe(false)
    panel.focus()
    close()
    await nextTick()
    expect(active === trigger).toBe(true)
    scope.stop()
    expect(active === opener).toBe(true)
  })

  it('lets a teleported picker manage its own initial and return focus while wrapping Tab', async () => {
    const first = new Control()
    const last = new Control()
    const { close } = open([first, last], false)
    await nextTick()
    expect(active === opener).toBe(true)
    last.focus()
    expect(tab()).toBe(true)
    expect(active === first).toBe(true)
    close()
    await nextTick()
    expect(active === first).toBe(true)
    expect(tab()).toBe(false)
  })
})
