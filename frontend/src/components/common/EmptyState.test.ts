import { describe, expect, it, vi } from 'vitest'
import { defineComponent, h } from 'vue'
import { createHostWrapper, findHostNode, hostText, mountHost, triggerHost } from '@/test/hostRenderer'
import EmptyState from './EmptyState.vue'

const Icon = defineComponent({ setup: (_props, { attrs }) => () => h('svg', { ...attrs, 'data-icon': 'test' }) })

function mount(props: InstanceType<typeof EmptyState>['$props']) {
  return mountHost(createHostWrapper(() => h(EmptyState, props))).root
}

describe('EmptyState', () => {
  it('shows the title and an optional description', () => {
    const root = mount({ title: 'No D-Days', description: 'Add one to count down.' })
    expect(hostText(root)).toContain('No D-Days')
    expect(hostText(root)).toContain('Add one to count down.')
    expect(findHostNode(root, node => node.type === 'button')).toBeNull()
  })

  it('renders the caller icon decoratively', () => {
    const root = mount({ title: 'Empty', icon: Icon })
    const icon = findHostNode(root, node => node.props['data-icon'] === 'test')
    expect(icon?.props['aria-hidden']).toBe('true')
  })

  it('offers one primary action when labelled', () => {
    const onAction = vi.fn()
    const root = mount({ title: 'Empty', actionLabel: 'Add D-Day', onAction })
    const button = findHostNode(root, node => node.type === 'button')!
    expect(hostText(button)).toBe('Add D-Day')
    expect(String(button.props.class)).toContain('btn-primary')
    triggerHost(button, 'onClick')
    expect(onAction).toHaveBeenCalledTimes(1)
  })
})
