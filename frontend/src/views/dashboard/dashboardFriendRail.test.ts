import { describe, expect, it } from 'vitest'
import dashboardView from './DashboardView.vue?raw'
import en from '@/i18n/messages/en'
import ko from '@/i18n/messages/ko'

const templateAt = dashboardView.indexOf('<template>')
const styleAt = dashboardView.indexOf('<style')

const script = dashboardView.slice(0, templateAt)
const template = dashboardView.slice(templateAt, styleAt > -1 ? styleAt : dashboardView.length)
const style = styleAt > -1 ? dashboardView.slice(styleAt) : ''

/** Body of the first CSS rule declared for `selector`, so a media-query override never shadows it. */
function ruleFor(selector: string) {
  const start = style.indexOf(`${selector} {`)
  expect(start, `missing rule for ${selector}`).toBeGreaterThan(-1)
  const end = style.indexOf('}', start)
  return style.slice(start, end)
}

/** The opening tag that carries `marker`, so a slot can be checked for a conditional guard. */
function tagWith(marker: string) {
  const index = template.indexOf(marker)
  expect(index, `missing template marker ${marker}`).toBeGreaterThan(-1)
  const start = template.lastIndexOf('<', index)
  const end = template.indexOf('>', index)
  return template.slice(start, end + 1)
}

describe('home friend list drops reordering', () => {
  it('unwires sortablejs from the dashboard', () => {
    expect(script).not.toContain("from 'sortablejs'")
    expect(script).not.toContain('new Sortable(')
    expect(script).not.toContain('initFriendSortable')
    expect(script).not.toContain('destroyFriendSortable')
    expect(script).not.toContain('updateFriendsPin')
    expect(script).not.toContain('applyFriendOrder')
    expect(script).not.toContain('useDragClickGuard')
  })

  it('drops the drag handle and the markers the drag needed', () => {
    expect(template).not.toContain('GripVertical')
    expect(template).not.toContain('friend-drag-handle')
    expect(template).not.toContain('pinned-friend')
    expect(template).not.toContain('data-member-id')
    expect(template).not.toContain('friend-section-sorting')
    expect(script).not.toContain('friend-section-sorting')
  })

  it('retires the reorder-only copy from both locales', () => {
    for (const [name, messages] of Object.entries({ ko, en })) {
      expect(messages.dashboard.actions, name).not.toHaveProperty('dragToReorder')
      expect(messages.dashboard.messages, name).not.toHaveProperty('reorderFailed')
    }
  })
})

describe('home friend list keeps the shared friend order', () => {
  it('does not render a favorite star or a pin-specific card style', () => {
    expect(template).not.toContain('<Star')
    expect(template).not.toContain('dashboard-friend-card__pin')
    expect(style).not.toContain('.dashboard-friend-card__pin')
    expect(style).not.toContain('.dashboard-friend-card--pinned')
  })

  it('sorts the dashboard grid by the complete display order', () => {
    expect(script).toContain('const sortedFriends = computed')
    expect(script).toContain('const aOrder = a.displayOrder ?? Number.MAX_SAFE_INTEGER')
    expect(script).toContain('const bOrder = b.displayOrder ?? Number.MAX_SAFE_INTEGER')
    expect(script).toContain('aOrder - bOrder')
    expect(template).not.toContain('friend.displayOrder')
  })
})

describe('home friend grid', () => {
  it('shows every friend in a wrapping two, three or four-column grid', () => {
    expect(template).toContain('v-for="friend in sortedFriends"')
    expect(template).toContain('class="dashboard-friend-grid"')
    const grid = ruleFor('.dashboard-friend-grid')
    expect(grid).toContain('display: grid')
    expect(grid).toContain('grid-template-columns: repeat(2, minmax(0, 1fr))')
    expect(style).toMatch(/@media \(min-width: 640px\)\s*\{\s*\.dashboard-friend-grid \{[^}]*repeat\(3, minmax\(0, 1fr\)\)/)
    expect(style).toMatch(/@media \(min-width: 832px\)\s*\{\s*\.dashboard-friend-grid \{[^}]*repeat\(4, minmax\(0, 1fr\)\)/)
  })

  it('leaves scrolling to the page without horizontal drag or arrow controls', () => {
    expect(template).not.toMatch(/dashboard-friend-rail|@pointer|@scroll/)
    expect(script).not.toMatch(/friendRail|setPointerCapture|scrollLeft/)
    expect(style).not.toMatch(/overflow-x: auto|scroll-snap/)
    for (const messages of [ko, en]) {
      expect(messages.dashboard.actions).not.toHaveProperty('scrollPrevAria')
      expect(messages.dashboard.actions).not.toHaveProperty('scrollNextAria')
    }
  })

  it('makes both headers labelled navigation links with a visible keyboard focus', () => {
    expect(template).toMatch(/<RouterLink[^>]*:to="[^"]*\/duty\/[^"]*"[^>]*>[\s\S]*?t\('dashboard.actions.myCalendar'\)/)
    expect(template).toMatch(/<RouterLink[^>]*to="\/friends"[^>]*>[\s\S]*?t\('header.menu.friends'\)/)
    expect(style).toContain('.dashboard-panel-header:focus-visible')
  })

  it('uses an accent for links and the friend count in both themes', () => {
    expect(template.match(/text-dp-accent-hover dark:text-dp-accent-light/g)).toHaveLength(3)
  })

  it('keeps the whole friend card keyboard focusable and opens the matching calendar', () => {
    const card = tagWith('class="dashboard-friend-card"')
    expect(card).toContain('<button')
    expect(card).toContain('type="button"')
    expect(card).toContain('@click="moveTo(friend.member.id)"')
    expect(style).toContain('.dashboard-friend-card:focus-visible')
  })

  it('shows a round photo that spans the text rows and leaves room for the text on narrow cards', () => {
    expect(tagWith('class="dashboard-friend-card__photo"')).toContain('shape="circle"')
    const photo = ruleFor('.dashboard-friend-card__photo')
    expect(photo).toContain('grid-row: 1 / 4')
    expect(photo).toContain('aspect-ratio: 1')
    expect(photo).toContain('align-self: center')
    expect(ruleFor('.dashboard-friend-card')).toContain('grid-template-columns: min(45%, var(--photo-size)) minmax(0, 1fr)')
  })

  it('fits the member name and family indicator beside the photo', () => {
    expect(template).toContain('<FittedMemberName')
    expect(template).toContain('v-if="friend.isFamily"')
    expect(ruleFor('.dashboard-friend-card__name')).toContain('min-width: 0')
  })

  it('aligns the duty beside the photo even when the team is missing', () => {
    expect(tagWith('dashboard-friend-card__team')).not.toContain('v-if')
    expect(tagWith('dashboard-friend-card__duty')).not.toContain('v-if')
    const duty = ruleFor('.dashboard-friend-card__duty')
    expect(duty).toContain('grid-column: 2')
    expect(duty).toContain('grid-row: 3')
    expect(tagWith('dashboard-friend-card__duty')).toContain('truncate')
    expect(tagWith('dashboard-friend-card__team')).toContain('truncate')
    expect(template).toContain('isLightColor(friend.duty.dutyColor)')
  })

  it('uses a neutral badge only when duty data is missing', () => {
    expect(tagWith('dashboard-friend-card__duty')).toContain("'dashboard-friend-card__duty--missing': !friend.duty")
    expect(ruleFor('.dashboard-friend-card__duty--missing')).toContain('color: var(--dp-text-secondary)')
  })

  it('drops the schedule preview from the card', () => {
    expect(template).not.toContain('friend.schedules')
    expect(template).not.toContain('moreSchedules')
    for (const [name, messages] of Object.entries({ ko, en })) {
      expect(messages.dashboard.labels, name).not.toHaveProperty('moreSchedules')
    }
  })

  it('keeps the add-friend action in the empty state', () => {
    expect(template).toContain('dashboard.labels.noFriends')
    expect(template).toContain('@click="openSearchModal"')
    expect(template).toContain("t('dashboard.actions.addFriend')")
  })
})
