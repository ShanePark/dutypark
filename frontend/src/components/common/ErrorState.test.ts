import { describe, expect, it, vi } from 'vitest'
import { h } from 'vue'
import { createHostWrapper, findHostNode, hostText, mountHost, triggerHost } from '@/test/hostRenderer'
import ErrorState from './ErrorState.vue'

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => `t:${key}` }) }))

function mount(props: InstanceType<typeof ErrorState>['$props']) {
  return mountHost(createHostWrapper(() => h(ErrorState, props))).root
}

function retryButton(root: ReturnType<typeof mount>) {
  return findHostNode(root, node => node.type === 'button')
}

describe('ErrorState', () => {
  it('replaces the content with an alert carrying the title and message', () => {
    const root = mount({ title: 'Team', message: 'Could not load the team.' })
    const alert = findHostNode(root, node => node.props.role === 'alert')!
    expect(hostText(alert)).toContain('Team')
    expect(hostText(alert)).toContain('Could not load the team.')
    expect(String(alert.props.class)).toContain('py-20')
  })

  it('offers a retry with the shared label when a retry handler is bound', () => {
    const onRetry = vi.fn()
    const root = mount({ message: 'Failed', onRetry })
    const button = retryButton(root)!
    expect(hostText(button)).toBe('t:common.actions.retry')
    triggerHost(button, 'onClick')
    expect(onRetry).toHaveBeenCalledTimes(1)
  })

  it('uses a caller retry label', () => {
    const root = mount({ message: 'Failed', retryLabel: 'Reload', onRetry: vi.fn() })
    expect(hostText(retryButton(root)!)).toBe('Reload')
  })

  it('has no retry button when nothing can be retried', () => {
    expect(retryButton(mount({ message: 'Failed' }))).toBeNull()
  })

  it('disables retry and shows a spinner while retrying', () => {
    const onRetry = vi.fn()
    const button = retryButton(mount({ message: 'Failed', retrying: true, onRetry }))!
    expect(button.props.disabled).toBe(true)
    expect(findHostNode(button, node => String(node.props.class).includes('animate-spin'))).not.toBeNull()
  })

  it('uses the primary button style and a shorter box inside a section', () => {
    const root = mount({ message: 'Failed', size: 'section', onRetry: vi.fn() })
    expect(String(findHostNode(root, node => node.props.role === 'alert')!.props.class)).toContain('py-8')
    expect(String(retryButton(root)!.props.class)).toContain('btn-primary')
  })
})
