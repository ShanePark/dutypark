import { describe, expect, it, vi } from 'vitest'
import { h } from 'vue'
import { createHostWrapper, findHostNode, mountHost, triggerHost } from '@/test/hostRenderer'
import ToggleSwitch from './ToggleSwitch.vue'
import source from './ToggleSwitch.vue?raw'

const style = source.slice(source.indexOf('<style'))

function mount(props: InstanceType<typeof ToggleSwitch>['$props']) {
  return mountHost(createHostWrapper(() => h(ToggleSwitch, props))).root
}

function switchNode(root: ReturnType<typeof mount>) {
  return findHostNode(root, node => node.props.role === 'switch')!
}

describe('ToggleSwitch (B7)', () => {
  it('is a labelled switch reporting its state', () => {
    const node = switchNode(mount({ modelValue: true, label: 'Push notifications' }))
    expect(node.type).toBe('button')
    expect(node.props.type).toBe('button')
    expect(String(node.props['aria-checked'])).toBe('true')
    expect(node.props['aria-label']).toBe('Push notifications')
    expect(String(node.props.class)).toContain('toggle-switch--on')
  })

  it('emits the flipped value on click', () => {
    const onUpdate = vi.fn()
    triggerHost(switchNode(mount({ modelValue: false, 'onUpdate:modelValue': onUpdate })), 'onClick')
    expect(onUpdate).toHaveBeenCalledWith(true)
  })

  it.each([
    { disabled: true, loading: false },
    { disabled: false, loading: true },
  ])('ignores clicks when disabled=$disabled or loading=$loading', (state) => {
    const onUpdate = vi.fn()
    const node = switchNode(mount({ modelValue: false, ...state, 'onUpdate:modelValue': onUpdate }))
    expect(node.props.disabled).toBe(true)
    triggerHost(node, 'onClick')
    expect(onUpdate).not.toHaveBeenCalled()
  })

  it('shows a spinner in the thumb and marks itself busy while loading', () => {
    const node = switchNode(mount({ modelValue: true, loading: true }))
    expect(String(node.props['aria-busy'])).toBe('true')
    expect(findHostNode(node, n => String(n.props.class).includes('animate-spin'))).not.toBeNull()
  })

  it('keeps the settings push switch look', () => {
    expect(style).toContain('width: 3rem')
    expect(style).toContain('height: 1.75rem')
    expect(style).toContain('background-color: var(--dp-border-secondary)')
    expect(style).toContain('background-color: var(--dp-accent)')
    expect(style).toContain('transform: translateX(1.25rem)')
    expect(style).toMatch(/\.toggle-switch:disabled:not\(\[aria-busy='true'\]\) \{[^}]*opacity: 0\.5/)
  })
})
