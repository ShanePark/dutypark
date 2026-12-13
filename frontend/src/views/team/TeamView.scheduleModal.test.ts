import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick } from 'vue'
import { findHostNode, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'

const mocks = vi.hoisted(() => ({
  teamApi: {
    getMyTeamSummary: vi.fn(), getTeamSchedules: vi.fn(), getShift: vi.fn(), saveTeamSchedule: vi.fn(),
  },
  dutyApi: { getCalendar: vi.fn(), getDuties: vi.fn(), getHolidays: vi.fn() },
  swal: { showError: vi.fn(), confirmDelete: vi.fn(), confirmAction: vi.fn(), toastSuccess: vi.fn() },
}))
vi.mock('vue-router', () => ({ useRouter: () => ({ push: vi.fn() }) }))
vi.mock('@/i18n', () => ({ getCurrentLocale: () => 'ko', translateGlobal: (key: string) => key }))
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => key }) }))
vi.mock('@/stores/auth', () => ({ useAuthStore: () => ({ user: { id: 1 }, checkAuth: vi.fn(), setUser: vi.fn() }) }))
vi.mock('@/stores/contentFilter', () => ({ useContentFilterStore: () => ({ isBlocked: () => false }) }))
vi.mock('@/stores/notification', () => ({ useNotificationStore: () => ({ teamRefreshTrigger: 0 }) }))
vi.mock('@/composables/useSwal', () => ({ useSwal: () => mocks.swal }))
vi.mock('@/api/team', () => ({ teamApi: mocks.teamApi }))
vi.mock('@/api/duty', () => ({ dutyApi: mocks.dutyApi }))
vi.mock('@lucide/vue', () => {
  const icon = defineComponent({ setup: () => () => h('span') })
  return {
    Settings: icon, CalendarPlus: icon, Pencil: icon, Trash2: icon, Building2: icon,
    X: icon, Plus: icon, Check: icon, AlertCircle: icon, LogOut: icon, Loader2: icon,
  }
})
vi.mock('@/components/common/BaseModal.vue', () => ({
  default: defineComponent({
    props: ['isOpen', 'closeOnBackdrop', 'closeOnEscape'], emits: ['close'],
    setup: (props, { slots, attrs }) => () => props.isOpen
      ? h('dialog', { 'data-test': attrs['aria-labelledby'] ?? 'modal', 'data-close-on-backdrop': props.closeOnBackdrop }, slots.default?.())
      : null,
  }),
}))
vi.mock('@/components/common/YearMonthPicker.vue', () => ({ default: defineComponent({ setup: () => () => null }) }))
vi.mock('@/components/common/DatePickerField.vue', () => ({ default: defineComponent({ setup: () => () => null }) }))
vi.mock('@/components/common/CharacterCounter.vue', () => ({ default: defineComponent({ setup: () => () => null }) }))
vi.mock('@/components/common/ProfileAvatar.vue', () => ({ default: defineComponent({ setup: () => () => null }) }))
vi.mock('@/components/common/CalendarMonthNavigator.vue', () => ({ default: defineComponent({ setup: () => () => null }) }))
vi.mock('@/components/common/CalendarGrid.vue', () => ({ default: defineComponent({ setup: () => () => null }) }))

import TeamView from './TeamView.vue'

const apps: Array<ReturnType<typeof mountHost>['app']> = []
const team = { id: 7, name: 'Team', members: [], dutyTypes: [] }
const schedule = {
  id: 's1', content: 'Existing', description: '', createMember: 'Author',
  startDateTime: '2026-09-15T00:00:00', endDateTime: '2026-09-15T23:59:59',
}
function deferred<T>() {
  let resolve!: (value: T) => void
  let reject!: (error: unknown) => void
  const promise = new Promise<T>((yes, no) => { resolve = yes; reject = no })
  return { promise, resolve, reject }
}
async function settle() {
  for (let i = 0; i < 20; i++) await Promise.resolve()
  await nextTick()
}
function byTest(root: HostNode, test: string) {
  return findHostNode(root, node => node.props['data-test'] === test)
}
function modal(root: HostNode) {
  return byTest(root, 'team-schedule-modal-title')
}
function buttonWithText(root: HostNode, text: string) {
  return findHostNode(root, node => node.type === 'button' && hostText(node).trim() === text)
}
function buttonWithTitle(root: HostNode, title: string) {
  return findHostNode(root, node => node.type === 'button' && node.props.title === title)
}
function titleInput(root: HostNode) {
  return findHostNode(root, node => node.props.id === 'team-schedule-content')!
}
async function mountTeam() {
  const mounted = mountHost(TeamView)
  apps.push(mounted.app)
  await settle()
  return mounted.root
}
async function openNew(root: HostNode) {
  triggerHost(buttonWithText(root, 'team.view.actions.addSchedule')!, 'onClick')
  await settle()
}
async function typeTitle(root: HostNode, value: string) {
  triggerHost(titleInput(root), 'onInput', { target: { value } })
  await settle()
}

beforeEach(() => {
  vi.useFakeTimers()
  vi.setSystemTime(new Date(2026, 8, 15))
  vi.resetAllMocks()
  mocks.teamApi.getMyTeamSummary.mockResolvedValue({ data: { team, isTeamManager: true, year: 2026, month: 9 } })
  mocks.teamApi.getTeamSchedules.mockResolvedValue({
    data: Array.from({ length: 30 }, (_, index) => index === 14 ? [schedule] : []),
  })
  mocks.teamApi.getShift.mockResolvedValue({ data: [] })
  mocks.dutyApi.getCalendar.mockResolvedValue(
    Array.from({ length: 30 }, (_, index) => ({ year: 2026, month: 9, day: index + 1 })),
  )
  mocks.dutyApi.getDuties.mockResolvedValue([])
  mocks.dutyApi.getHolidays.mockResolvedValue([])
})
afterEach(() => {
  apps.splice(0).forEach(app => app.unmount())
  vi.useRealTimers()
  vi.restoreAllMocks()
})

describe('team schedule editor', () => {
  it('titles the editor for adding and for editing', async () => {
    const root = await mountTeam()
    await openNew(root)
    expect(hostText(modal(root)!)).toContain('team.view.schedule.modal.titleAdd')
    triggerHost(buttonWithText(root, 'common.actions.cancel')!, 'onClick')
    await settle()
    expect(modal(root)).toBeNull()

    triggerHost(buttonWithTitle(root, 'team.view.actions.editSchedule')!, 'onClick')
    await settle()
    expect(hostText(modal(root)!)).toContain('team.view.schedule.modal.titleEdit')
  })

  it('flags a missing title only after the field is touched', async () => {
    const root = await mountTeam()
    await openNew(root)
    expect(titleInput(root).props['aria-invalid']).toBe(false)
    triggerHost(titleInput(root), 'onBlur')
    await settle()
    expect(titleInput(root).props['aria-invalid']).toBe(true)
  })

  it('closes an untouched editor without asking and asks before discarding edits', async () => {
    const root = await mountTeam()
    await openNew(root)
    triggerHost(buttonWithText(root, 'common.actions.cancel')!, 'onClick')
    await settle()
    expect(mocks.swal.confirmAction).not.toHaveBeenCalled()
    expect(modal(root)).toBeNull()

    await openNew(root)
    await typeTitle(root, 'Draft')
    mocks.swal.confirmAction.mockResolvedValueOnce(false)
    triggerHost(buttonWithText(root, 'common.actions.cancel')!, 'onClick')
    await settle()
    expect(mocks.swal.confirmAction).toHaveBeenCalledWith(expect.objectContaining({
      title: 'common.unsavedChanges.title', destructive: true,
    }))
    expect(modal(root)).not.toBeNull()

    mocks.swal.confirmAction.mockResolvedValueOnce(true)
    triggerHost(buttonWithText(root, 'common.actions.cancel')!, 'onClick')
    await settle()
    expect(modal(root)).toBeNull()
  })

  it('blocks dismissal while saving and shows a failed save inline', async () => {
    const root = await mountTeam()
    await openNew(root)
    await typeTitle(root, 'Draft')
    const pending = deferred<unknown>()
    mocks.teamApi.saveTeamSchedule.mockReturnValueOnce(pending.promise)
    vi.spyOn(console, 'error').mockImplementation(() => {})

    triggerHost(buttonWithText(root, 'team.view.schedule.modal.save')!, 'onClick')
    await settle()
    expect(modal(root)!.props['data-close-on-backdrop']).toBe(false)
    triggerHost(buttonWithText(root, 'common.actions.cancel')!, 'onClick')
    await settle()
    expect(mocks.swal.confirmAction).not.toHaveBeenCalled()
    expect(modal(root)).not.toBeNull()

    pending.reject(new Error('unavailable'))
    await settle()
    expect(modal(root)).not.toBeNull()
    expect(hostText(modal(root)!)).toContain('team.view.schedule.saveFailed')
    expect(mocks.swal.showError).not.toHaveBeenCalled()

    await typeTitle(root, 'Draft 2')
    expect(hostText(modal(root)!)).not.toContain('team.view.schedule.saveFailed')
  })

  it('flags and refuses a description longer than 5,000 characters without cutting it', async () => {
    const root = await mountTeam()
    await openNew(root)
    await typeTitle(root, 'Draft')
    const description = () => findHostNode(root, node => node.props.id === 'team-schedule-description')!
    const save = () => buttonWithText(root, 'team.view.schedule.modal.save')!

    triggerHost(description(), 'onInput', { target: { value: 'a'.repeat(5001) } })
    await settle()
    expect(description().props.maxlength).toBeUndefined()
    expect(description().props['aria-invalid']).toBe(true)
    expect(hostText(modal(root)!)).toContain('apiErrors.schedule.description.length')
    expect(save().props.disabled).toBe(true)
    triggerHost(save(), 'onClick')
    await settle()
    expect(mocks.teamApi.saveTeamSchedule).not.toHaveBeenCalled()

    triggerHost(description(), 'onInput', { target: { value: 'a'.repeat(5000) } })
    await settle()
    expect(description().props['aria-invalid']).toBe(false)
    expect(hostText(modal(root)!)).not.toContain('apiErrors.schedule.description.length')
    expect(save().props.disabled).toBe(false)
  })
})
