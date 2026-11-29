import { describe, expect, it } from 'vitest'
import { h } from 'vue'
import { createHostWrapper, findHostNode, hostText, mountHost } from '@/test/hostRenderer'
import InlineErrorMessage from './InlineErrorMessage.vue'

function mount(message: string | null) {
  return mountHost(createHostWrapper(() => h(InlineErrorMessage, { message }))).root
}

describe('InlineErrorMessage (A5)', () => {
  it('renders nothing without a message', () => {
    expect(findHostNode(mount(null), node => node.props.role === 'alert')).toBeNull()
    expect(findHostNode(mount(''), node => node.props.role === 'alert')).toBeNull()
  })

  it('announces the save failure as an alert with the footer error style', () => {
    const alert = findHostNode(mount('Could not save.'), node => node.props.role === 'alert')!
    expect(alert.props.class).toBe('modal-inline-error')
    expect(hostText(alert)).toBe('Could not save.')
    const icon = findHostNode(alert, node => node.type === 'svg')
    expect(icon?.props['aria-hidden']).toBe('true')
  })
})
