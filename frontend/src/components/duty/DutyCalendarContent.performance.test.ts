import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { createHash } from 'node:crypto'
import { defineComponent, h, nextTick, reactive } from 'vue'
import { createHostWrapper, findHostNode, findHostNodes, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'
import { getCalendarGridSlice } from '@/utils/calendarGrid'
import type { CalendarDay, LocalDDay, Schedule } from '@/views/duty/dutyViewTypes'

vi.mock('@/i18n', () => ({ getCurrentLocale: () => 'ko' }))
vi.mock('vue-i18n', () => ({ useI18n: () => ({ locale: { value: 'ko' }, t: (key: string) => key }) }))
vi.mock('@lucide/vue', () => {
  const icon = defineComponent({ setup: () => () => h('span') })
  return { CalendarCheck: icon, MessageSquareText: icon, CheckSquare: icon, ChevronRight: icon, User: icon }
})
vi.mock('@/components/common/ProfileAvatar.vue', () => ({
  default: defineComponent({
    props: ['memberId', 'name', 'hasProfilePhoto', 'profilePhotoVersion'],
    setup: props => () => h('span', {
      'data-avatar-id': props.memberId,
      'data-avatar-name': props.name,
      'data-photo-version': props.profilePhotoVersion,
    }),
  }),
}))
vi.mock('@/components/common/VisibilityHintIcon.vue', () => ({
  default: defineComponent({ setup: () => () => h('span') }),
}))

import DutyCalendarContent from './DutyCalendarContent.vue'
import { parseDateOnly } from '@/utils/date'
import { buildDisplayTagMembers } from '@/utils/tagMembers'
import * as dateUtils from '@/utils/date'
import * as tagMembers from '@/utils/tagMembers'

type CalendarProps = {
  -readonly [Key in keyof InstanceType<typeof DutyCalendarContent>['$props']]:
    InstanceType<typeof DutyCalendarContent>['$props'][Key]
}
const apps: Array<ReturnType<typeof mountHost>['app']> = []

function makeSchedule(id: string, daysFromStart = 1, totalDays = 1): Schedule {
  return {
    id, content: `Schedule ${id}`, startDateTime: '2026-09-01T09:30', endDateTime: '2026-09-03T17:45',
    visibility: 'FRIENDS', isMine: false, isTagged: true, owner: 'Owner',
    taggedByMember: { id: 8, name: 'Owner', hasProfilePhoto: true, profilePhotoVersion: 1 },
    tags: [
      { id: 1, name: 'Viewer' }, { id: 2, name: 'Alpha' },
      { id: 3, name: 'Bravo' }, { id: 4, name: 'Charlie' },
    ],
    daysFromStart, totalDays,
  }
}

function makeProps(ddayCount = 100): CalendarProps {
  const days: CalendarDay[] = Array.from({ length: 42 }, (_, index) => {
    const date = new Date(2026, 7, 30 + index)
    return {
      year: date.getFullYear(), month: date.getMonth() + 1, day: date.getDate(),
      isCurrentMonth: date.getFullYear() === 2026 && date.getMonth() + 1 === 9, isToday: false,
    }
  })
  const dDays: LocalDDay[] = Array.from({ length: ddayCount }, (_, index) => {
    const day = days[index % days.length]!
    return {
      id: index, title: `D-Day ${index}`, isPrivate: false, calc: index, dDayText: `D-${index}`,
      date: `${day.year}-${String(day.month).padStart(2, '0')}-${String(day.day).padStart(2, '0')}`,
    }
  })
  return {
    days, currentYear: 2026, currentMonth: 9, calendarDataYear: 2026, calendarDataMonth: 9,
    isCalendarMonthLoaded: true,
    holidays: [], getDutyColorForDay: () => null,
    highlightDay: null, batchEditMode: false, focusedDay: null, canEdit: true,
    duties: [], dutyTypes: [], otherDuties: [], dDays, pinnedDDay: null, todosDueByDays: [],
    isMyCalendar: true, memberId: 1,
    schedulesByDays: days.map((_, index) => Array.from({ length: 4 }, (_, slot) => makeSchedule(`${index}-${slot}`))),
  }
}

function mountCalendar(props: CalendarProps) {
  const mounted = mountHost(createHostWrapper(() => h(DutyCalendarContent, props)))
  apps.push(mounted.app)
  return mounted.root
}

function ddayButtons(root: HostNode) {
  return findHostNodes(root, node => node.type === 'button' && String(node.props.class).includes('calendar-dday-marker'))
}

function calendarDayCells(root: HostNode) {
  return findHostNodes(root, node => String(node.props.class ?? '').split(' ').includes('calendar-day'))
}

function batchDutyButtons(root: HostNode) {
  return findHostNodes(root, node => node.type === 'button' && node.props.title === 'Morning')
}

function makeMonthDays(year: number, month: number, firstVisibleDay: number): CalendarProps['days'] {
  return Array.from({ length: 42 }, (_, index) => {
    const date = new Date(year, month - 1, firstVisibleDay + index)
    return {
      year: date.getFullYear(), month: date.getMonth() + 1, day: date.getDate(), isToday: false,
      isCurrentMonth: date.getFullYear() === year && date.getMonth() + 1 === month,
    }
  })
}

function visibleDDayCount(props: CalendarProps) {
  const visibleDates = new Set(getCalendarGridSlice(props.days, props.currentYear, props.currentMonth).days.map(day =>
    `${day.year}-${String(day.month).padStart(2, '0')}-${String(day.day).padStart(2, '0')}`,
  ))
  return props.dDays.filter(dday => visibleDates.has(dday.date)).length
}

function tagNames(root: HostNode) {
  return findHostNodes(root, node => 'data-avatar-name' in node.props).map(node => node.props['data-avatar-name'])
}

beforeEach(() => {
  vi.spyOn(dateUtils, 'parseDateOnly')
  vi.spyOn(tagMembers, 'buildDisplayTagMembers')
})
afterEach(() => {
  apps.splice(0).forEach(app => app.unmount())
  vi.restoreAllMocks()
  vi.unstubAllGlobals()
})

describe('calendar month transition layout', () => {
  it('holds the calendar height through intermediate month responses and ignores empty measurements', async () => {
    let notifyResize: () => void = () => {}
    let measuredHeight = 600
    vi.stubGlobal('ResizeObserver', class {
      constructor(callback: () => void) { notifyResize = callback }
      observe(target: HTMLElement) {
        target.getBoundingClientRect = () => ({ height: measuredHeight }) as DOMRect
        target.querySelectorAll = (() => []) as unknown as HTMLElement['querySelectorAll']
      }
      disconnect() {}
    })
    const props = reactive({ ...makeProps(0), isMonthLoading: false })
    const root = mountCalendar(props)
    const frame = () => findHostNode(root, node => String(node.props.class).split(' ').includes('calendar-month-swipe__frame'))!
    notifyResize()
    await nextTick()
    expect(frame()?.props.style).toEqual({ height: '600px' })

    props.isMonthLoading = true
    await nextTick()
    measuredHeight = 400
    notifyResize()
    await nextTick()
    expect(frame()?.props.style).toEqual({ height: '600px' })
    measuredHeight = 550
    notifyResize()
    props.isMonthLoading = false
    await nextTick()
    expect(frame()?.props.style).toEqual({ height: '550px' })

    measuredHeight = 0
    notifyResize()
    await nextTick()
    expect(frame()?.props.style).toEqual({ height: '550px' })
  })

  it('keeps the D-Day list in the sliding track from the start of a gesture', () => {
    const mounted = mountHost(createHostWrapper(() => h(DutyCalendarContent, makeProps(0), {
      default: () => h('div', { 'data-test': 'dday-list' }, 'D-Day'),
    })))
    apps.push(mounted.app)

    const track = findHostNode(mounted.root, node => node.props.class === 'calendar-month-swipe__track')!
    expect(findHostNode(track, node => node.props['data-test'] === 'dday-list')).not.toBeNull()
  })

  it('spotlights a jumped-to day in another month only once that month is on screen', async () => {
    const props = reactive(makeProps(0))
    const root = mountCalendar(props)
    const highlightedCells = () => calendarDayCells(root)
      .filter(cell => String(cell.props.class).split(' ').includes('calendar-day--highlighted'))

    // October 3 is also a trailing cell of the September grid that stays up while October loads.
    props.currentMonth = 10
    props.isCalendarMonthLoaded = false
    props.highlightDay = { year: 2026, month: 10, day: 3 }
    await nextTick()
    expect(highlightedCells()).toHaveLength(0)

    props.days = makeMonthDays(2026, 9, 27)
    props.calendarDataMonth = 10
    props.isCalendarMonthLoaded = true
    await nextTick()
    const cells = calendarDayCells(root)
    const octoberThird = props.days.findIndex(day => day.month === 10 && day.day === 3)
    expect(highlightedCells()).toEqual([cells[octoberThird]])
  })
})

describe('calendar derived display data', () => {
  it('keeps the owner first without rendering author markers in mobile or desktop calendar cells', () => {
    const props = makeProps(0)
    props.schedulesByDays = [[makeSchedule('tagged')]]
    props.schedulesByDays[0]![0]!.tags!.push({ id: 8, name: 'Owner' })
    const root = mountCalendar(props)
    const markers = findHostNodes(root, node => String(node.props.class).includes('schedule-owner-icon'))
    expect(markers).toHaveLength(0)
    const tagGroups = findHostNodes(root, node => String(node.props.class).includes('calendar-item__tags'))
    expect(tagGroups).toHaveLength(2)
    expect(tagGroups.every(group => findHostNodes(group, node => node.props['data-avatar-id'] != null)[0]?.props['data-avatar-id'] === 8)).toBe(true)
  })
  it('keeps the loaded month rows until the new month calendar data arrives', async () => {
    const props = reactive(makeProps(0))
    props.dDays = [{
      id: 50, title: 'Deadline', date: '2026-09-30', isPrivate: false, calc: 0, dDayText: 'D-Day',
    }]
    props.calendarDataYear = 2026
    props.calendarDataMonth = 9
    const root = mountCalendar(props)

    expect(calendarDayCells(root)).toHaveLength(35)
    expect(ddayButtons(root)).toHaveLength(1)

    props.currentMonth = 10
    props.isCalendarMonthLoaded = false
    await nextTick()
    expect(calendarDayCells(root)).toHaveLength(35)
    expect(ddayButtons(root)).toHaveLength(1)
    expect(ddayButtons(root)[0]!.props.disabled).toBe(true)

    props.batchEditMode = true
    props.dutyTypes = [{ id: 7, name: 'Morning', color: '#112233' }]
    await nextTick()
    const loadedMonthBatchButtonCount = batchDutyButtons(root).length
    expect(loadedMonthBatchButtonCount).toBeGreaterThan(0)
    expect(batchDutyButtons(root)).toHaveLength(loadedMonthBatchButtonCount)
    expect(batchDutyButtons(root).every(button => button.props.disabled === true)).toBe(true)

    props.days = makeMonthDays(2026, 9, 27)
    props.calendarDataMonth = 10
    props.isCalendarMonthLoaded = true
    await nextTick()
    expect(calendarDayCells(root)).toHaveLength(35)
    expect(batchDutyButtons(root).every(button => button.props.disabled === false)).toBe(true)
    props.batchEditMode = false
    await nextTick()
    expect(ddayButtons(root)).toHaveLength(1)
    expect(ddayButtons(root)[0]!.props.disabled).toBe(false)
  })

  it('parses each D-Day once and shows every schedule of a day', () => {
    const props = makeProps()
    const root = mountCalendar(props)

    expect(ddayButtons(root)).toHaveLength(visibleDDayCount(props))
    expect(props.dDays).toHaveLength(100)
    expect(parseDateOnly).toHaveBeenCalledTimes(props.dDays.length)
    expect(buildDisplayTagMembers).toHaveBeenCalledTimes(42 * 4)
    expect(hostText(root)).toContain('Schedule 0-3')
    expect(hostText(root)).toContain('Schedule 34-3')
  })

  it('keeps derived data cached when highlighting another day', async () => {
    const props = reactive(makeProps())
    const root = mountCalendar(props)
    const before = hostText(root)
    vi.clearAllMocks()

    props.highlightDay = { year: 2026, month: 9, day: 12 }
    await nextTick()

    expect(hostText(root)).toBe(before)
    expect(vi.mocked(parseDateOnly).mock.calls.length).toBe(0)
    expect(vi.mocked(buildDisplayTagMembers).mock.calls.length).toBe(0)
  })

  it('preserves date normalization, input order, clicks, and nested D-Day updates', async () => {
    const props = reactive(makeProps(0))
    props.schedulesByDays = []
    props.days = [
      { year: 2026, month: 12, day: 31 }, { year: 2027, month: 1, day: 1 },
      { year: 2027, month: 3, day: 3 },
    ]
    props.dDays = [
      { id: 1, title: 'First', date: '2027-01-01', isPrivate: false, calc: 0, dDayText: 'D-Day' },
      { id: 2, title: 'Second', date: '2027-01-01', isPrivate: false, calc: 0, dDayText: 'D-Day' },
      { id: 3, title: 'Normalized', date: '2027-02-31', isPrivate: false, calc: 0, dDayText: 'D-Day' },
      { id: 4, title: 'Invalid', date: 'invalid', isPrivate: false, calc: 0, dDayText: 'D-Day' },
    ]
    const clicked = vi.fn()
    props['onDday-click'] = clicked
    const root = mountCalendar(props)
    expect(ddayButtons(root).map(node => node.props.title)).toEqual(['First', 'Second', 'Normalized'])
    triggerHost(ddayButtons(root)[0]!, 'onClick', { stopPropagation: vi.fn() })
    expect(clicked).toHaveBeenCalledWith(props.dDays[0])

    props.dDays[1]!.date = '2026-12-31'
    props.dDays[0]!.title = 'Renamed'
    await nextTick()
    expect(ddayButtons(root).map(node => node.props.title)).toEqual(['Second', 'Renamed', 'Normalized'])

    props.dDays.splice(0, 1)
    await nextTick()
    expect(ddayButtons(root).map(node => node.props.title)).toEqual(['Second', 'Normalized'])
  })

  it('draws a multi-day schedule as one band per week row instead of a cell item', () => {
    const props = makeProps(0)
    props.schedulesByDays = []
    // Thursday 3 Sep 14:00 to Sunday 6 Sep 18:00 crosses into the next week row.
    for (let day = 1; day <= 4; day++) {
      props.schedulesByDays[4 + day] = [{
        ...makeSchedule('trip', day, 4),
        startDateTime: '2026-09-03T14:00', endDateTime: '2026-09-06T18:00',
      }]
    }
    props.schedulesByDays[6]!.push(makeSchedule('single'))
    const root = mountCalendar(props)
    const hasClass = (node: HostNode, name: string) => String(node.props.class ?? '').split(' ').includes(name)
    const cells = calendarDayCells(root)
    const lanes = (cell: HostNode) => findHostNodes(cell, node => hasClass(node, 'calendar-span-lane'))
    const bands = (cell: HostNode) => findHostNodes(cell, node => hasClass(node, 'calendar-span'))
    const visible = (node: HostNode) => node.children
      .filter(child => child.type !== '#comment' && !(child.type === '#text' && !child.text))
      .filter(child => !hasClass(child, 'calendar-span__divider'))
      .map(child => hasClass(child, 'calendar-span__more') ? '›' : hasClass(child, 'calendar-span__tags') ? 'tags' : hostText(child))
    // Tag widths are measured from a hidden copy of every chip, in display order:
    // with full names, and with the short labels used when those do not fit.
    const tagLabels = (band: HostNode, chip: 'name' | 'label') => findHostNodes(band, node => hasClass(node, 'span-tags-measure'))
      .flatMap(measure => findHostNodes(measure, node => node.props['data-chip'] === chip).map(hostText))

    expect(cells.slice(4, 10).map(cell => lanes(cell).length)).toEqual([0, 1, 1, 1, 1, 0])
    expect(cells.slice(4, 10).map(cell => bands(cell).length)).toEqual([0, 1, 0, 1, 0, 0])
    const [thisWeek] = bands(cells[5]!)
    const [nextWeek] = bands(cells[7]!)
    expect(thisWeek!.props.style).toMatchObject({ '--calendar-span-days': 2 })
    expect(hasClass(thisWeek!, 'calendar-span--start')).toBe(true)
    expect(hasClass(thisWeek!, 'calendar-span--end')).toBe(false)
    expect(visible(thisWeek!)).toEqual(['Schedule trip', '14:00~', 'tags', '›'])
    expect(nextWeek!.props.style).toMatchObject({ '--calendar-span-days': 2 })
    expect(hasClass(nextWeek!, 'calendar-span--start')).toBe(false)
    expect(hasClass(nextWeek!, 'calendar-span--end')).toBe(true)
    expect(visible(nextWeek!)).toEqual(['Schedule trip', 'tags', '~18:00'])
    // Every segment carries the members a single-day item shows: owner first, the viewer left out.
    expect(tagLabels(thisWeek!, 'name')).toEqual(['Owner', 'Alpha', 'Bravo', 'Charlie'])
    expect(tagLabels(thisWeek!, 'label')).toEqual(['Ow…', 'Al…', 'Br…', 'Ch…'])
    expect(tagLabels(nextWeek!, 'name')).toEqual(['Owner', 'Alpha', 'Bravo', 'Charlie'])
    expect(tagLabels(nextWeek!, 'label')).toEqual(['Ow…', 'Al…', 'Br…', 'Ch…'])
    expect(findHostNode(thisWeek!, node => hasClass(node, 'calendar-span__tags'))!.props['aria-hidden']).toBe('true')
    // The tightest level is measured too: one pill with an avatar and "+N" for the other members.
    const compactPills = findHostNodes(thisWeek!, node => hasClass(node, 'span-tags-measure'))
      .flatMap(measure => findHostNodes(measure, node => hasClass(node, 'span-tag-pill--compact')))
    expect(compactPills.map(pill => [
      findHostNodes(pill, node => hasClass(node, 'span-tag-avatar')).length,
      hostText(pill),
    ])).toEqual([[1, '+3']])
    // So is the lone avatar with its "+N" badge, whose overhang takes room beside the title.
    const loneAvatars = findHostNodes(thisWeek!, node => hasClass(node, 'span-tags-measure'))
      .flatMap(measure => findHostNodes(measure, node => hasClass(node, 'span-tag-lone')))
    expect(loneAvatars.map(lone => [
      findHostNodes(lone, node => hasClass(node, 'span-tag-avatar')).length,
      hostText(findHostNode(lone, node => hasClass(node, 'span-tag-lone__more'))!),
    ])).toEqual([[1, '+3']])

    // The cell list keeps only single-day schedules, and no day counter is drawn.
    const itemTitles = findHostNodes(root, node => hasClass(node, 'calendar-item__text')).map(hostText)
    expect(itemTitles).toEqual(['Schedule single'])
    expect(hostText(root)).not.toMatch(/\(\d\/\d\)/)
  })

  it('leaves midnight boundaries of a multi-day band without times and hides bands in batch edit', async () => {
    const props = reactive(makeProps(0))
    props.schedulesByDays = [1, 2].map(day => [{
      ...makeSchedule('overnight', day, 2), startDateTime: '2026-09-01T00:00', endDateTime: '2026-09-02T00:00',
    }])
    props.schedulesByDays.forEach(([schedule]) => Object.assign(schedule!, { isTagged: false, tags: [] }))
    const root = mountCalendar(props)
    const band = findHostNode(root, node => String(node.props.class ?? '').split(' ').includes('calendar-span'))!
    // Without display tags the band holds only its title.
    expect(hostText(band)).toBe('Schedule overnight')

    props.batchEditMode = true
    await nextTick()
    expect(findHostNode(root, node => String(node.props.class ?? '').split(' ').includes('calendar-span-lane'))).toBeNull()
  })

  it('follows the title with a time chip that breaks only after the tilde', () => {
    const props = makeProps(0)
    const range = makeSchedule('range')
    const startOnly = { ...makeSchedule('start-only'), endDateTime: '2026-09-01T09:30' }
    const endOnly = { ...makeSchedule('end-only'), startDateTime: '2026-09-01T00:00' }
    const allDay = { ...makeSchedule('all-day'), startDateTime: '2026-09-01T00:00', endDateTime: '2026-09-01T00:00' }
    props.schedulesByDays = [[range, startOnly, endOnly, allDay]]
    const root = mountCalendar(props)
    const hasClass = (node: HostNode, name: string) => String(node.props.class ?? '').split(' ').includes(name)
    const items = findHostNodes(calendarDayCells(root)[0]!, node => hasClass(node, 'calendar-item'))
    const lines = items.map(item => item.children.find(child => hasClass(child, 'calendar-item__line'))!)
    // Only the title is clamped; the chip is its sibling inside the line, so a long title never hides it.
    const chips = lines.map(line => line.children.filter(child => hasClass(child, 'calendar-item__time')))
    expect(items.map(item => item.children.filter(child => hasClass(child, 'calendar-item__time')).length)).toEqual([0, 0, 0, 0])
    expect(chips.map(found => found.length)).toEqual([1, 1, 1, 0])
    // A lone start or end time is marked so phones can keep it off the row edge.
    const chipClasses = ['calendar-item__time', 'calendar-item__time calendar-item__time--single', 'calendar-item__time calendar-item__time--single']
    for (const index of [0, 1, 2]) {
      const children = lines[index]!.children.filter(child => child.type !== '#comment' && !(child.type === '#text' && !child.text))
      expect(children.map(child => child.type === '#text' ? child.text : child.props.class)).toEqual([
        'calendar-item__text', chipClasses[index],
      ])
    }
    const shape = (node: HostNode) => node.children
      // Fragment anchors are empty text nodes; they never affect layout.
      .filter(child => child.type !== '#comment' && !(child.type === '#text' && !child.text))
      .map(child => child.type === 'wbr' ? '<wbr>' : hostText(child))
    expect(shape(chips[0]![0]!)).toEqual(['09:30~', '<wbr>', '17:45'])
    expect(shape(chips[1]![0]!)).toEqual(['09:30'])
    expect(shape(chips[2]![0]!)).toEqual(['~17:45'])
  })

  it('shows every due todo of a day without an overflow count', () => {
    const props = makeProps(0)
    props.schedulesByDays = []
    props.todosDueByDays = []
    props.todosDueByDays[2] = Array.from({ length: 4 }, (_, index) => ({
      id: `todo-${index}`, title: `Todo ${index}`, status: 'TODO' as const,
    }))
    const root = mountCalendar(props)
    const todoButtons = findHostNodes(root, node => node.type === 'button' && String(node.props.class).includes('calendar-action-bubble'))
    expect(todoButtons.map(node => node.props.title)).toEqual(['Todo 0', 'Todo 1', 'Todo 2', 'Todo 3'])
    expect(findHostNode(root, node => String(node.props.class ?? '').includes('calendar-todo-overflow'))).toBeNull()
    expect(hostText(root)).not.toContain('+2')
  })

  it('refreshes nested tag data and the viewed member without mixing same-id schedule occurrences', async () => {
    const props = reactive(makeProps(0))
    const shared = makeSchedule('shared')
    const secondOccurrence = makeSchedule('shared', 2)
    secondOccurrence.tags![1]!.name = 'Different'
    props.schedulesByDays = [[shared], [shared], [secondOccurrence]]
    const root = mountCalendar(props)
    expect(buildDisplayTagMembers).toHaveBeenCalledTimes(2)
    expect(tagNames(root)).toContain('Different')
    expect(tagNames(root)).not.toContain('Viewer')

    props.schedulesByDays[0]![0]!.tags![1]!.name = 'Renamed'
    props.schedulesByDays[0]![0]!.taggedByMember!.profilePhotoVersion = 2
    await nextTick()
    expect(tagNames(root)).toContain('Renamed')
    expect(tagNames(root)).not.toContain('Alpha')
    expect(findHostNode(root, node => node.props['data-avatar-id'] === 8 && node.props['data-photo-version'] === 2)).not.toBeNull()

    props.memberId = 2
    await nextTick()
    expect(tagNames(root)).toContain('Viewer')
    expect(tagNames(root)).not.toContain('Renamed')
    expect(tagNames(root)).not.toContain('Different')

    props.schedulesByDays[0]![0]!.tags!.push({ id: 5, name: 'Added' })
    await nextTick()
    expect(tagNames(root)).toContain('Added')
    expect(hostText(root)).toContain('+2')
  })
})

it.skipIf(!process.env.DUTYPARK_PERFORMANCE_BENCHMARK)('measures calendar mount and highlight renders', async () => {
  const props = reactive(makeProps())
  const root = mountCalendar(props)
  const expectedText = hostText(root)
  const mountDateParses = vi.mocked(parseDateOnly).mock.calls.length
  const mountTagBuilds = vi.mocked(buildDisplayTagMembers).mock.calls.length
  vi.clearAllMocks()
  props.highlightDay = { year: 2026, month: 9, day: 1 }
  await nextTick()
  expect(hostText(root)).toBe(expectedText)
  const highlightDateParses = vi.mocked(parseDateOnly).mock.calls.length
  const highlightTagBuilds = vi.mocked(buildDisplayTagMembers).mock.calls.length
  vi.restoreAllMocks()

  const mountSamples: number[] = []
  const highlightSamples: number[] = []
  for (let sample = 0; sample < 12; sample++) {
    const sampleProps = reactive(makeProps())
    const start = performance.now()
    const sampleRoot = mountCalendar(sampleProps)
    const mountElapsed = performance.now() - start
    const highlightStart = performance.now()
    sampleProps.highlightDay = { year: 2026, month: 9, day: 12 }
    await nextTick()
    const highlightElapsed = performance.now() - highlightStart
    expect(hostText(sampleRoot)).toBe(expectedText)
    apps.pop()!.unmount()
    if (sample >= 3) {
      mountSamples.push(mountElapsed)
      highlightSamples.push(highlightElapsed)
    }
  }
  mountSamples.sort((a, b) => a - b)
  highlightSamples.sort((a, b) => a - b)
  console.log(JSON.stringify({
    benchmark: 'calendar-rendering', days: 42, dDays: props.dDays.length,
    outputSha256: createHash('sha256').update(expectedText).digest('hex'),
    schedulesPerDay: 4, visibleSchedulesPerDay: 4,
    mountDateParses, mountTagBuilds, highlightDateParses, highlightTagBuilds,
    mountSamplesMs: mountSamples, mountMedianMs: mountSamples[4],
    highlightSamplesMs: highlightSamples, highlightMedianMs: highlightSamples[4],
  }))
}, 30_000)

describe('together view chips', () => {
  function otherDutyChips(root: HostNode) {
    return findHostNodes(root, node => String(node.props.class ?? '').split(/\s+/).includes('other-duty-chip'))
  }

  function hasAncestorClass(node: HostNode, className: string) {
    for (let parent = node.parent; parent; parent = parent.parent) {
      if (String(parent.props.class ?? '').split(/\s+/).includes(className)) return true
    }
    return false
  }

  it('pairs each number with its name and exposes the full duty on every day', async () => {
    const props = reactive(makeProps(0))
    props.otherDuties = ['Lee', 'Park', 'Kim'].map((memberName, i) => ({
      memberId: 7 - i, memberName, hasProfilePhoto: i === 1, profilePhotoVersion: 0,
      duties: props.days.map(() => ({ dutyType: 'Night shift', dutyColor: '#ffffff' })),
    }))
    const root = mountCalendar(props)
    const legend = () => findHostNodes(root, node => node.type === 'li'
      && hasAncestorClass(node, 'comparison-legend')).map(item => hostText(item).replace(/\s/g, ''))
    expect(legend()).toEqual(['1Lee', '2Park', '3Kim'])
    expect(otherDutyChips(root).slice(0, 3).map(chip => chip.props['aria-label'])).toEqual([
      '1 Lee: Night shift', '2 Park: Night shift', '3 Kim: Night shift',
    ])
    props.otherDuties.splice(1, 1)
    await nextTick()
    expect(legend()).toEqual(['1Lee', '2Kim'])
    expect(otherDutyChips(root)[1]!.props['aria-label']).toBe('2 Kim: Night shift')
    props.batchEditMode = true
    await nextTick()
    expect(legend()).toEqual([])
  })

  it('pins compared duties under the date, above the multi-day lanes, and hides them in batch edit', async () => {
    const props = reactive(makeProps(0))
    props.schedulesByDays = []
    props.otherDuties = [{
      memberId: 5, memberName: 'Friend', hasProfilePhoto: false, profilePhotoVersion: 0,
      duties: props.days.map(() => ({ dutyType: 'OFF', dutyColor: '#ffffff' })),
    }]
    const root = mountCalendar(props)

    const chips = otherDutyChips(root)
    expect(chips).toHaveLength(35)
    expect(chips.every(chip => hasAncestorClass(chip, 'calendar-day-head'))).toBe(true)
    expect(chips.some(chip => hasAncestorClass(chip, 'calendar-items'))).toBe(false)

    props.batchEditMode = true
    await nextTick()
    expect(otherDutyChips(root)).toHaveLength(0)
  })
})
