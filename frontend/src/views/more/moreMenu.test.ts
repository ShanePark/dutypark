import { describe, expect, it } from 'vitest'
import { MORE_MENU_PATHS, MORE_PROFILE_PATH, buildMoreMenuGroups } from './moreMenu'
import friendsView from '../member/FriendsView.vue?raw'
import memberView from '../member/MemberView.vue?raw'
import moreView from './MoreView.vue?raw'
import notificationListView from '../notification/NotificationListView.vue?raw'
import settingsView from '../settings/SettingsView.vue?raw'
import supportView from '../support/SupportView.vue?raw'

function itemIds(isAdmin: boolean) {
  return buildMoreMenuGroups({ isAdmin }).flat().map((item) => item.id)
}

/** More destinations whose header comes from PageHeader, so back is a shared prop. */
const PAGE_HEADER_VIEWS: Record<string, string> = {
  '/member': memberView,
  '/friends': friendsView,
  '/notifications': notificationListView,
  '/settings': settingsView,
  '/support': supportView,
}

/** These render bespoke headers instead of PageHeader and have no back button yet. */
const BESPOKE_HEADER_PATHS = ['/admin', '/guide']

function pageHeaderTag(source: string): string {
  return source.match(/<PageHeader\b[^>]*>/)?.[0] ?? ''
}

describe('buildMoreMenuGroups', () => {
  it('lists the destinations that are not already in the dock', () => {
    expect(itemIds(false)).toEqual(['friends', 'notifications', 'guide', 'support', 'settings'])
  })

  it('adds the admin entry only for admins', () => {
    expect(itemIds(true)).toEqual(['friends', 'notifications', 'admin', 'guide', 'support', 'settings'])
  })

  it('groups social entries apart from app entries', () => {
    const groups = buildMoreMenuGroups({ isAdmin: false })

    expect(groups).toHaveLength(2)
    expect(groups[0]?.map((item) => item.id)).toEqual(['friends', 'notifications'])
    expect(groups[1]?.map((item) => item.id)).toEqual(['guide', 'support', 'settings'])
  })

  it('marks only the friends entry with the friend request badge', () => {
    const badged = buildMoreMenuGroups({ isAdmin: true })
      .flat()
      .filter((item) => item.showsFriendRequestBadge)

    expect(badged.map((item) => item.id)).toEqual(['friends'])
  })

  it('points the settings entry at the app preference page', () => {
    const settings = buildMoreMenuGroups({ isAdmin: false })
      .flat()
      .find((item) => item.id === 'settings')

    expect(settings?.path).toBe('/settings')
  })

  it('keeps the account page out of the list because the profile card links to it', () => {
    expect(MORE_PROFILE_PATH).toBe('/member')
    expect(buildMoreMenuGroups({ isAdmin: true }).flat().map((item) => item.path))
      .not.toContain(MORE_PROFILE_PATH)
  })

  it('exposes every more destination for the footer active state', () => {
    expect(MORE_MENU_PATHS).toEqual([
      '/member',
      '/friends',
      '/notifications',
      '/admin',
      '/guide',
      '/support',
      '/settings',
    ])
  })
})

describe('more sub-page back navigation', () => {
  it('accounts for every more destination', () => {
    expect([...Object.keys(PAGE_HEADER_VIEWS), ...BESPOKE_HEADER_PATHS].sort())
      .toEqual([...MORE_MENU_PATHS].sort())
  })

  it('sends back to the more tab when the page was entered directly', () => {
    for (const [path, source] of Object.entries(PAGE_HEADER_VIEWS)) {
      const header = pageHeaderTag(source)
      expect(header, path).toContain('show-back')
      const fallback = path === '/support' ? `:back-fallback="isSignedIn ? '/more' : '/'"` : 'back-fallback="/more"'
      expect(header, path).toContain(fallback)
    }
  })
})

describe('more page footer', () => {
  it('ends the page with quiet links to the terms and the privacy policy', () => {
    const footer = moreView.match(/<footer\b[\s\S]*?<\/footer>/)?.[0] ?? ''

    expect(footer).toContain('to="/terms"')
    expect(footer).toContain("t('policy.terms.title')")
    expect(footer).toContain('to="/privacy"')
    expect(footer).toContain("t('policy.privacy.title')")
    expect(moreView.indexOf('<footer')).toBeGreaterThan(moreView.indexOf("t('member.logout')"))
  })

  it('renders each policy link as a small outlined pill with a chevron', () => {
    const footer = moreView.match(/<footer\b[\s\S]*?<\/footer>/)?.[0] ?? ''
    const links = footer.match(/<router-link\b[\s\S]*?<\/router-link>/g) ?? []

    expect(footer).not.toContain('·')
    expect(links).toHaveLength(2)
    for (const link of links) {
      const opening = link.match(/<router-link\b[^>]*>/)?.[0] ?? ''
      const pill = link.match(/<span\b[^>]*more-footer-pill[^>]*>/)?.[0] ?? ''

      // The visible pill is shorter than the 44px hit area that wraps it.
      expect(opening).toContain('more-footer-link')
      expect(opening).toContain('min-h-11')
      expect(pill).toContain('rounded-full')
      expect(pill).toContain('border-dp-border-primary')
      expect(pill).toContain('bg-dp-bg-card')
      expect(pill).toContain('text-dp-text-secondary')
      expect(pill).toContain('h-[34px]')
      expect(link).toMatch(/<ChevronRight\b[^>]*text-dp-text-muted/)
    }
  })

  it('gives the pills hover, pressed and keyboard focus states', () => {
    expect(moreView).toContain('.more-footer-link:hover .more-footer-pill')
    expect(moreView).toContain('.more-footer-link:active .more-footer-pill')
    expect(moreView).toContain('.more-footer-link:focus-visible .more-footer-pill')
  })
})

describe('MoreView phone rows', () => {
  const template = moreView.slice(moreView.indexOf('<template>'), moreView.indexOf('<footer'))

  it('drops the card shadow on phones only', () => {
    const sections = template.match(/<section\b[^>]*>/g) ?? []
    expect(sections.length).toBeGreaterThan(2)
    for (const section of sections) {
      expect(section).toContain('shadow-sm')
      expect(section).toContain('max-sm:shadow-none')
    }
  })

  it('uses 16px labels and primary-colored icons in the menu rows on phones', () => {
    const row = template.slice(template.indexOf('v-for="item in group"'))
    expect(row).toMatch(/<component :is="item\.icon"[^>]*text-dp-text-secondary[^>]*max-sm:text-dp-text-primary/)
    expect(row).toMatch(/<span class="[^"]*text-sm[^"]*max-sm:text-base[^"]*">\s*\{\{ t\(item\.labelKey\) \}\}/)
    expect(template).toMatch(/<span class="[^"]*text-sm[^"]*max-sm:text-base[^"]*">\{\{ t\('member\.logout'\) \}\}/)
  })

  it('gives the profile row a 72px height and a 48px avatar on phones', () => {
    const profileLink = template.match(/<router-link\s+:to="MORE_PROFILE_PATH"[^>]*>/)?.[0] ?? ''
    expect(profileLink).toContain('max-sm:min-h-[72px]')
    expect(template).toMatch(/<ProfileAvatar[^>]*class="max-sm:w-12 max-sm:h-12"/)
  })
})
