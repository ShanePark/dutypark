import { describe, expect, it, vi } from 'vitest'
import { h } from 'vue'
import { createHostWrapper, findHostNode, hostText, mountHost } from '@/test/hostRenderer'
import LoadingState from './LoadingState.vue'

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => `t:${key}` }) }))

function mount(props: Record<string, unknown> = {}) {
  return mountHost(createHostWrapper(() => h(LoadingState, props))).root
}

function statusNode(root: ReturnType<typeof mount>) {
  return findHostNode(root, node => node.props.role === 'status')!
}

describe('LoadingState', () => {
  it('keeps the existing page loader box and announces itself as a status', () => {
    const status = statusNode(mount())
    expect(status.props.class).toBe('flex items-center justify-center py-20')
    const spinner = findHostNode(status, node => String(node.props.class).includes('animate-spin'))
    expect(String(spinner?.props.class)).toContain('w-8 h-8')
    expect(String(spinner?.props.class)).toContain('text-dp-accent')
  })

  it('names itself for screen readers without adding visible text by default', () => {
    const status = statusNode(mount())
    const hidden = findHostNode(status, node => node.props.class === 'sr-only')
    expect(hostText(hidden!)).toBe('t:common.states.loading')
  })

  it('shows a caller label beside the spinner like the duty view loader', () => {
    const status = statusNode(mount({ label: 'Loading calendar' }))
    const label = findHostNode(status, node => node.props.class === 'ml-2 text-dp-text-secondary')
    expect(hostText(label!)).toBe('Loading calendar')
    expect(findHostNode(status, node => node.props.class === 'sr-only')).toBeNull()
  })

  it('uses a shorter box inside a section', () => {
    expect(statusNode(mount({ size: 'section' })).props.class).toBe('flex items-center justify-center py-8')
  })
})
