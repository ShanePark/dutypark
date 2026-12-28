import { afterEach, describe, expect, it, vi } from 'vitest'
import { nextTick, ref } from 'vue'
import { findHostNode, findHostNodes, hostText, mountHost, triggerHost } from '@/test/hostRenderer'
import GuideView from './GuideView.vue'

const viewport = vi.hoisted(() => ({ phone: false }))
vi.mock('@/composables/useIsPhone', () => ({ useIsPhone: () => ref(viewport.phone) }))
vi.mock('@/stores/auth', () => ({ useAuthStore: () => ({ isLoggedIn: true }) }))
vi.mock('@/stores/locale', () => ({ useLocaleStore: () => ({ locale: 'en' }) }))
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => key }) }))
vi.mock('./useGuideContent', () => ({
  useGuideContent: () => ({
    load: vi.fn(),
    hasMoreReleaseNotes: ref(false),
    guideContent: ref({
      actions: { expandAll: 'Expand all', collapseAll: 'Collapse all' },
      sections: ['start', 'calendar'].map(id => ({ id, title: id, summary: id + ' details', cards: [] })),
    }),
    releaseNotesContent: ref({
      labels: { count: '{count}', latest: 'Latest', categoryLabels: { feature: 'Feature' }, pr: 'PR #{number}' },
      items: ['2026.12.13', '2026.12.13.02'].map((version, index) => ({
        id: version, title: 'New title', date: '2026-12-13', version, category: 'feature',
        areas: [], pr: index + 1, url: '/pr/' + index, changes: ['A change'],
      })),
    }),
  }),
}))

describe('GuideView reading order', () => {
  let mounted: ReturnType<typeof mountHost>
  afterEach(() => mounted.app.unmount())

  function render(phone: boolean) {
    viewport.phone = phone
    mounted = mountHost(GuideView, {}, [{
      install(app: typeof mounted.app) {
        app.component('RouterLink', { setup: () => () => null })
      },
    }])
    const { root } = mounted
    const button = (name: string) => findHostNode(root, n => n.type === 'button' && hostText(n).trim() === name)!
    return { root, button }
  }

  it.each([true, false])('opens only the first topic on desktop and enables collapse only as needed (phone=%s)', async phone => {
    const { root, button } = render(phone)
    const sections = findHostNodes(root, n => n.type === 'section')
    expect(hostText(sections[0]!)).toContain('start')
    expect(hostText(sections[0]!).includes('start details')).toBe(!phone)
    expect(hostText(sections[1]!)).not.toContain('calendar details')
    expect(button('Collapse all').props.disabled).toBe(phone)

    triggerHost(button('calendar'), 'onClick')
    await nextTick()
    expect(button('calendar').props['aria-expanded']).toBe(true)
    expect(hostText(root)).toContain('calendar details')
    expect(button('Collapse all').props.disabled).toBe(false)

    triggerHost(button('Collapse all'), 'onClick')
    await nextTick()
    expect(hostText(root)).not.toContain('details')
    expect(button('Collapse all').props.disabled).toBe(true)
  })

  it('puts titles before metadata, keeps distinct versions and ends each card with its PR', async () => {
    const { root, button } = render(true)
    triggerHost(button('guide.tabs.releaseNotes'), 'onClick')
    await nextTick()
    const [first, second] = findHostNodes(root, n => n.type === 'article').map(n => hostText(n).trim())
    expect(first).toMatch(/^New title.*2026\.12\.13.*Feature.*A change.*PR #1$/s)
    expect(first?.match(/2026\.12\.13/g)).toHaveLength(1)
    expect(second).toContain('2026.12.13.02')
  })
})
