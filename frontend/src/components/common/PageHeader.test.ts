import { describe, expect, it, vi } from 'vitest'
import { h } from 'vue'
import { createHostWrapper, findHostNode, hostText, mountHost, triggerHost } from '@/test/hostRenderer'
import PageHeader from './PageHeader.vue'
import source from './PageHeader.vue?raw'
import appLayoutSource from '@/components/layout/AppLayout.vue?raw'
import { routes } from '@/router/routes'

const goBack = vi.fn()
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => `t:${key}` }) }))
vi.mock('@/composables/useNavigateBack', () => ({ useNavigateBack: () => ({ goBack }) }))

const style = source.slice(source.indexOf('<style'))

function mount(props: InstanceType<typeof PageHeader>['$props']) {
  return mountHost(createHostWrapper(() => h(PageHeader, props))).root
}

function header(root: ReturnType<typeof mount>) {
  return findHostNode(root, node => node.type === 'header')!
}

describe('PageHeader (W4)', () => {
  it('renders on every width unless phoneOnly is set', () => {
    expect(String(header(mount({ title: 'Settings' })).props.class)).not.toContain('m-only')
    expect(String(header(mount({ title: 'Team', phoneOnly: true })).props.class)).toContain('m-only')
  })

  it('marks the title and back button so the phone bar can lay them out', () => {
    const root = mount({ title: 'Settings', showBack: true, backFallback: '/more' })
    expect(String(header(root).props.class)).toContain('page-header')
    const title = findHostNode(root, node => node.type === 'h1')!
    expect(hostText(title)).toBe('Settings')
    const back = findHostNode(root, node => node.type === 'button')!
    expect(String(back.props.class)).toContain('page-header__back')
    expect(back.props['aria-label']).toBe('t:common.navigation.back')
    triggerHost(back, 'onClick')
    expect(goBack).toHaveBeenCalledWith('/more')
  })

  it('turns into a fixed, centered title bar only on phone sub-pages', () => {
    const phone = style.slice(style.indexOf('@media (max-width: 639px)'))
    expect(phone).toContain('.app-layout--phone-subpage .page-header {')
    expect(phone).toMatch(/\.app-layout--phone-subpage \.page-header \{[^}]*position: fixed/)
    expect(phone).toMatch(/\.app-layout--phone-subpage \.page-header \{[^}]*grid-template-columns/)
    expect(phone).toMatch(/\.app-layout--phone-subpage \.page-header__back \{[^}]*width: 44px;[^}]*height: 44px/)
    expect(phone).toMatch(/\.app-layout--impersonating\.app-layout--phone-subpage \.page-header \{[^}]*top: 2\.5rem/)
    expect(style).not.toMatch(/@media \(min-width/)
  })
})

describe('phone sub-page routes (W4/W5)', () => {
  const subPages = routes.filter(route => route.meta?.phoneSubPage).map(route => route.name)

  it('covers the pages reached from More and team manage', () => {
    expect(subPages).toEqual(
      expect.arrayContaining(['member', 'settings', 'friends', 'notifications', 'support', 'team-manage']),
    )
  })

  it('leaves tab roots with the app header', () => {
    for (const name of ['dashboard', 'duty', 'todo', 'team', 'more']) {
      expect(subPages).not.toContain(name)
    }
  })

  it('hides the app header on phone sub-pages, in CSS only', () => {
    expect(appLayoutSource).toContain("'app-layout--phone-subpage'")
    expect(appLayoutSource).toContain('route.meta.phoneSubPage')
    const phone = appLayoutSource.slice(appLayoutSource.indexOf('@media (max-width: 639px)'))
    expect(phone).toMatch(/\.app-layout--phone-subpage > \.app-layout__header \{[^}]*display: none/)
    expect(appLayoutSource).toMatch(/<AppHeader[^>]*class="app-layout__header"/)
  })
})
