import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick, reactive } from 'vue'
import { findHostNode, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'

const mocks = vi.hoisted(() => ({
  teamApi: { getMyTeamSummary: vi.fn(), getTeamSchedules: vi.fn(), getShift: vi.fn() },
  dutyApi: { getCalendar: vi.fn(), getDuties: vi.fn(), getHolidays: vi.fn() },
}))
vi.mock('vue-router', () => ({ useRouter: () => ({ push: vi.fn() }) }))
vi.mock('@/i18n', () => ({ getCurrentLocale: () => 'ko', translateGlobal: (key: string) => key }))
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => key }) }))
vi.mock('@/stores/auth', () => ({ useAuthStore: () => ({ user: { id: 1 }, checkAuth: vi.fn(), setUser: vi.fn() }) }))
vi.mock('@/stores/contentFilter', () => ({ useContentFilterStore: () => ({ isBlocked: () => false }) }))
const notificationStore = reactive({ teamRefreshTrigger: 0 })
vi.mock('@/stores/notification', () => ({ useNotificationStore: () => notificationStore }))
vi.mock('@/composables/useSwal', () => ({ useSwal: () => ({
  showError: vi.fn(), confirmDelete: vi.fn(), confirmAction: vi.fn(), toastSuccess: vi.fn(),
}) }))
vi.mock('@/api/team', () => ({ teamApi: mocks.teamApi }))
vi.mock('@/api/duty', () => ({ dutyApi: mocks.dutyApi }))
vi.mock('@lucide/vue', () => {
  const icon = defineComponent({ setup: () => () => h('span') })
  return {
    Settings: icon, CalendarPlus: icon, Pencil: icon, Trash2: icon, Building2: icon,
    X: icon, Plus: icon, Check: icon, AlertCircle: icon, LogOut: icon, Loader2: icon,
  }
})
vi.mock('@/components/common/BaseModal.vue', () => ({ default: defineComponent({ setup: () => () => null }) }))
vi.mock('@/components/common/YearMonthPicker.vue', () => ({ default: defineComponent({ setup: () => () => null }) }))
vi.mock('@/components/common/DatePickerField.vue', () => ({ default: defineComponent({ setup: () => () => null }) }))
vi.mock('@/components/common/CharacterCounter.vue', () => ({ default: defineComponent({ setup: () => () => null }) }))
vi.mock('@/components/common/ProfileAvatar.vue', () => ({ default: defineComponent({ setup: () => () => null }) }))
vi.mock('@/components/common/CalendarMonthNavigator.vue', () => ({
  default: defineComponent({ setup: () => () => h('nav', { 'data-test': 'month-header' }) }),
}))
vi.mock('@/components/common/CalendarGrid.vue', () => ({ default: defineComponent({ setup: () => () => null }) }))
vi.mock('@/components/common/ErrorState.vue', () => ({
  default: defineComponent({
    props: ['message'], emits: ['retry'],
    setup: (props, { emit }) => () => h('div', { 'data-test': 'error-state' }, [
      props.message,
      h('button', { 'data-test': 'retry', onClick: () => emit('retry') }, 'retry'),
    ]),
  }),
}))

import TeamView from './TeamView.vue'

const apps: Array<ReturnType<typeof mountHost>['app']> = []
const team = { id: 7, name: 'Team', members: [], dutyTypes: [] }
async function settle() {
  for (let i = 0; i < 20; i++) await Promise.resolve()
  await nextTick()
}
function node(root: HostNode, test: string) {
  return findHostNode(root, item => item.props['data-test'] === test)
}

beforeEach(() => {
  vi.useFakeTimers()
  vi.setSystemTime(new Date(2026, 8, 15))
  vi.resetAllMocks()
  mocks.teamApi.getMyTeamSummary.mockResolvedValue({ data: { team, isTeamManager: false, year: 2026, month: 9 } })
  mocks.teamApi.getTeamSchedules.mockResolvedValue({ data: [] })
  mocks.teamApi.getShift.mockResolvedValue({ data: [] })
  mocks.dutyApi.getCalendar.mockResolvedValue([])
  mocks.dutyApi.getDuties.mockResolvedValue([])
  mocks.dutyApi.getHolidays.mockResolvedValue([])
})
afterEach(() => {
  apps.splice(0).forEach(app => app.unmount())
  vi.useRealTimers()
  vi.restoreAllMocks()
})

describe('team view initial load failure', () => {
  it('shows a retryable error instead of the no-team screen and reloads on retry', async () => {
    vi.spyOn(console, 'error').mockImplementation(() => {})
    mocks.teamApi.getMyTeamSummary.mockRejectedValueOnce(new Error('unavailable'))
    const mounted = mountHost(TeamView)
    apps.push(mounted.app)
    await settle()
    const root = mounted.root

    expect(hostText(root)).not.toContain('team.view.emptyTitle')
    expect(node(root, 'error-state')).not.toBeNull()
    expect(hostText(node(root, 'error-state')!)).toContain('team.view.loadFailed')

    triggerHost(node(root, 'retry')!, 'onClick')
    await settle()
    expect(mocks.teamApi.getMyTeamSummary).toHaveBeenCalledTimes(2)
    expect(node(root, 'error-state')).toBeNull()
    expect(node(root, 'month-header')).not.toBeNull()
    expect(hostText(root)).not.toContain('team.view.emptyTitle')
  })

  it('still shows the no-team screen when the summary has no team', async () => {
    mocks.teamApi.getMyTeamSummary.mockResolvedValueOnce({ data: { team: null, isTeamManager: false, year: 2026, month: 9 } })
    const mounted = mountHost(TeamView)
    apps.push(mounted.app)
    await settle()
    expect(hostText(mounted.root)).toContain('team.view.emptyTitle')
    expect(node(mounted.root, 'error-state')).toBeNull()
  })

  it('reloads the team after an invitation is accepted elsewhere', async () => {
    mocks.teamApi.getMyTeamSummary.mockResolvedValueOnce({ data: { team: null, isTeamManager: false, year: 2026, month: 9 } })
    const mounted = mountHost(TeamView)
    apps.push(mounted.app)
    await settle()
    expect(hostText(mounted.root)).toContain('team.view.emptyTitle')

    notificationStore.teamRefreshTrigger++
    await settle()

    expect(mocks.teamApi.getMyTeamSummary).toHaveBeenCalledTimes(2)
    expect(hostText(mounted.root)).not.toContain('team.view.emptyTitle')
  })
})

describe('team name', () => {
  it('shows the name once, as the heading of the page', async () => {
    const mounted = mountHost(TeamView)
    apps.push(mounted.app)
    await settle()

    const heading = findHostNode(mounted.root, item => item.type === 'h2')
    expect(hostText(heading!).trim()).toBe('Team')
    expect(hostText(mounted.root).split('Team').length - 1).toBe(1)
  })
})
