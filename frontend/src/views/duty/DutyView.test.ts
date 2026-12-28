import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { AxiosError, type AxiosResponse } from 'axios'
import { createPinia, setActivePinia } from 'pinia'
import { defineComponent, h, nextTick, reactive } from 'vue'
import {
  findHostNode,
  mountHost,
  triggerHost,
  hostText,
  type HostNode,
} from '@/test/hostRenderer'

const mocks = vi.hoisted(() => ({
  t: vi.fn((key: string) => {
    if (key === 'contentFilter.blocked') return 'client-filtered-message'
    if (key === 'apiErrors.contentFilter.blocked') return 'server-filtered-message'
    return key
  }),
  route: { fullPath: '/duty/2', params: { id: '1' } },
  router: { push: vi.fn(), replace: vi.fn() },
  authStore: {
    user: { id: 1, name: 'Tester', teamId: null, isAdmin: false },
    isLoggedIn: true,
    isInitialized: true,
  },
  rendered: vi.fn(),
  filterStore: { isBlocked: vi.fn() },
  showError: vi.fn(),
  confirm: vi.fn(),
  confirmDelete: vi.fn(),
  confirmAction: vi.fn(),
  scheduleComplete: vi.fn(),
  toastSuccess: vi.fn(),
  toastInfo: vi.fn(),
  showWarning: vi.fn(),
  ddayApi: {
    getMyDDays: vi.fn(),
    getDDaysByMemberId: vi.fn(),
    saveDDay: vi.fn(),
    deleteDDay: vi.fn(),
  },
  memberApi: {
    getMyInfo: vi.fn(),
    getMemberById: vi.fn(),
  },
  friendApi: { getFriends: vi.fn(), sendFriendRequest: vi.fn() },
  todoApi: { getBoard: vi.fn(), updateTodo: vi.fn() },
  dutyApi: {
    getCalendar: vi.fn(),
    getDuties: vi.fn(),
    getHolidays: vi.fn(),
    getTeam: vi.fn(),
    canManage: vi.fn(),
    getOtherDuties: vi.fn(),
    updateDuty: vi.fn(),
    uploadDutyBatch: vi.fn(),
  },
  scheduleApi: {
    getSchedules: vi.fn(),
    searchSchedules: vi.fn(),
    saveSchedule: vi.fn(),
    deleteSchedule: vi.fn(),
    reorderSchedulePositions: vi.fn(),
    untagSelf: vi.fn(),
  },
  reportApi: { submitReport: vi.fn() },
  blockApi: { block: vi.fn(), unblock: vi.fn() },
  swal: { fire: vi.fn(), close: vi.fn(), mixin: vi.fn() },
}))

vi.mock('@/i18n', () => ({
  getCurrentLocale: () => 'ko',
  translateGlobal: (key: string) => key,
  i18n: { global: { locale: { value: 'ko' }, t: mocks.t } },
}))

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: mocks.t }),
  createI18n: () => ({ global: { locale: { value: 'ko' }, t: mocks.t } }),
}))

vi.mock('vue-router', () => ({
  useRoute: () => mocks.route,
  useRouter: () => mocks.router,
}))

vi.mock('@/stores/auth', () => ({
  useAuthStore: () => mocks.authStore,
}))

vi.mock('@/stores/contentFilter', () => ({
  useContentFilterStore: () => mocks.filterStore,
}))

vi.mock('@/composables/useNavigateBack', () => ({
  useNavigateBack: () => ({ goBack: vi.fn() }),
}))

vi.mock('@/composables/useSwal', () => ({
  useSwal: () => ({
    showError: mocks.showError,
    confirm: mocks.confirm,
    confirmDelete: mocks.confirmDelete,
    confirmAction: mocks.confirmAction,
    toastSuccess: mocks.toastSuccess,
    toastInfo: mocks.toastInfo,
    showWarning: mocks.showWarning,
  }),
}))

vi.mock('sweetalert2', () => ({ default: mocks.swal }))
vi.mock('@/api/member', () => ({
  ddayApi: mocks.ddayApi,
  memberApi: mocks.memberApi,
  friendApi: mocks.friendApi,
}))
vi.mock('@/api/todo', () => ({ todoApi: mocks.todoApi }))
vi.mock('@/api/duty', () => ({ dutyApi: mocks.dutyApi }))
vi.mock('@/api/schedule', () => ({ scheduleApi: mocks.scheduleApi }))
vi.mock('@/api/report', () => ({ reportApi: mocks.reportApi }))
vi.mock('@/api/block', () => ({ blockApi: mocks.blockApi }))

vi.mock('@lucide/vue', async () => {
  const { defineComponent, h } = await import('vue')
  const icon = defineComponent({ setup: () => () => h('span') })
  return {
    Loader2: icon,
    X: icon,
    Plus: icon,
    Minus: icon,
    RotateCcw: icon,
    Lock: icon,
    Unlock: icon,
    AlertCircle: icon,
    AlertTriangle: icon,
  }
})

vi.mock('@/components/common/BaseModal.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return {
    default: defineComponent({
      props: { isOpen: Boolean },
      setup(props, { slots }) {
        return () => props.isOpen ? h('div', { 'data-test': 'modal' }, slots.default?.()) : null
      },
    }),
  }
})

vi.mock('@/components/common/CharacterCounter.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return { default: defineComponent({ setup: () => () => h('span') }) }
})

vi.mock('@/components/common/DatePickerField.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return {
    default: defineComponent({
      props: { modelValue: String, disabled: Boolean },
      setup(props) {
        return () => h('button', {
          type: 'button',
          disabled: props.disabled,
          'data-test': 'date-picker',
        })
      },
    }),
  }
})

vi.mock('@/components/duty/DDayList.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return {
    default: defineComponent({
      props: { dDays: { type: Array, default: () => [] } },
      emits: ['add', 'open-detail', 'toggle-pin'],
      setup(props, { emit }) {
        return () => h('div', { 'data-test': 'dday-list' }, [
          h('button', { 'data-test': 'dday-add', onClick: () => emit('add') }, 'add'),
          ...(props.dDays as Array<{ id: number; title: string }>).map(dday =>
            h('button', {
              'data-test': `dday-open-${dday.id}`,
              onClick: () => emit('open-detail', dday),
            }, dday.title),
          ),
        ])
      },
    }),
  }
})

vi.mock('@/components/duty/DDayDetailModal.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return {
    default: defineComponent({
      props: { isOpen: Boolean, dday: Object },
      emits: ['close', 'edit', 'delete', 'toggle-pin'],
      setup(props, { emit }) {
        return () => props.isOpen && props.dday
          ? h('div', [
            h('button', {
              'data-test': 'dday-edit',
              onClick: () => emit('edit', props.dday),
            }, 'edit'),
            h('button', {
              'data-test': 'dday-delete',
              onClick: () => emit('delete', props.dday),
            }, 'delete'),
          ])
          : null
      },
    }),
  }
})

const emptyStub = { default: { setup: () => () => null } }
const scheduleData = {
  content: 'Existing appointment', description: '',
  startDateTime: '2026-10-07T00:00', endDateTime: '2026-10-07T00:00',
  visibility: 'PUBLIC', tagFriendIds: [], aiTimeParsingRequested: false,
}
vi.mock('@/components/duty/DayDetailModal.vue', () => ({
  default: defineComponent({
    props: { isOpen: Boolean },
    emits: ['create-schedule', 'edit-schedule'],
    setup(props, { emit }) {
      return () => h('div', { 'data-test': 'day-detail', 'data-open': props.isOpen }, [
        h('button', { 'data-test': 'create-schedule', onClick: () => emit('create-schedule', { ...scheduleData, complete: mocks.scheduleComplete }) }),
        h('button', { 'data-test': 'edit-schedule', onClick: () => emit('edit-schedule', { ...scheduleData, id: 'existing-id', complete: mocks.scheduleComplete }) }),
        h('button', { 'data-test': 'edit-schedule-without-id', onClick: () => emit('edit-schedule', { ...scheduleData, complete: mocks.scheduleComplete }) }),
      ])
    },
  }),
}))
vi.mock('@/components/duty/TodoDetailModal.vue', () => ({
  default: defineComponent({
    emits: ['update'],
    setup(_props, { emit }) {
      return () => h('button', {
        'data-test': 'assign-todo-b',
        onClick: () => emit('update', {
          id: 'todo-b', title: 'B', content: '', status: 'TODO', tagFriendIds: [2], assigneeIds: [2],
        }),
      })
    },
  }),
}))
vi.mock('@/components/duty/SearchResultModal.vue', () => ({
  default: defineComponent({
    props: { isOpen: Boolean, query: String, results: Array, pageInfo: Object },
    emits: ['go-to-date', 'close', 'change-page', 'search'],
    setup(props, { emit }) {
      return () => h('div', {
        'data-test': 'search-modal',
        'data-state': JSON.stringify({
          isOpen: props.isOpen,
          query: props.query,
          results: props.results?.length ?? 0,
          pageInfo: props.pageInfo,
        }),
      }, [
        h('button', {
          'data-test': 'search-go-to-date',
          onClick: () => emit('go-to-date', { startDateTime: '2026-03-14T09:00' }),
        }),
        h('button', { 'data-test': 'search-submit', onClick: () => emit('search', 'dd') }),
        h('button', { 'data-test': 'search-next-page', onClick: () => emit('change-page', 1) }),
        h('button', { 'data-test': 'search-close', onClick: () => emit('close') }),
      ])
    },
  }),
}))
vi.mock('@/components/duty/OtherDutiesModal.vue', () => ({
  default: defineComponent({
    emits: ['toggle', 'clear'],
    setup(_props, { emit }) {
      return () => h('div', [
        h('button', { 'data-test': 'toggle-comparison', onClick: () => emit('toggle', 2) }),
        h('button', { 'data-test': 'toggle-third', onClick: () => emit('toggle', 3) }),
        h('button', { 'data-test': 'clear-comparison', onClick: () => emit('clear') }),
      ])
    },
  }),
}))
vi.mock('@/components/duty/DutyHeaderControls.vue', () => ({
  default: defineComponent({
    props: { currentYear: Number, currentMonth: Number, memberName: String },
    emits: ['open-year-month-picker', 'next-month', 'prev-month', 'go-to-this-month'],
    setup(props, { emit }) {
      return () => h('div', [
        h('span', { 'data-test': 'calendar-member-name' }, props.memberName),
        h('button', {
          'data-test': 'open-year-month-picker',
          onClick: () => emit('open-year-month-picker'),
        }, 'open picker'),
        h('button', {
          'data-test': 'next-month',
          onClick: () => emit('next-month'),
        }, 'next month'),
        h('button', { 'data-test': 'prev-month', onClick: () => emit('prev-month') }, 'previous month'),
        h('button', { 'data-test': 'go-to-this-month', onClick: () => emit('go-to-this-month') }, 'this month'),
      ])
    },
  }),
}))
vi.mock('@/components/duty/DutyTypesBar.vue', () => ({
  default: defineComponent({
    props: {
      batchEditMode: Boolean,
      currentYear: Number,
      currentMonth: Number,
      focusedDay: Number,
      isCalendarMonthLoaded: Boolean,
      isLoadingDuties: Boolean,
      dutyTypesWithCount: Array,
      canEdit: Boolean,
    },
    emits: ['toggle-batch-edit', 'update:focusedDay', 'quick-duty-change', 'show-excel-upload-modal'],
    setup(props, { emit }) {
      return () => mocks.rendered('duty types') ?? h('div', { 'data-test': 'duty-loading', 'data-loading': props.isLoadingDuties, 'data-can-edit': props.canEdit, 'data-counts': JSON.stringify(props.dutyTypesWithCount) }, [
        h('button', {
          'data-test': 'show-excel-upload',
          onClick: () => emit('show-excel-upload-modal'),
        }, 'excel upload'),
        h('button', {
          'data-test': 'toggle-batch-edit',
          onClick: () => emit('toggle-batch-edit', !props.batchEditMode),
        }, 'toggle edit'),
        h('button', {
          'data-test': 'set-focused-day-31',
          onClick: () => emit('update:focusedDay', 31),
        }, 'focus 31'),
        h('button', {
          'data-test': 'quick-duty-change',
          onClick: () => emit('quick-duty-change', null),
        }, 'quick duty'),
        h('span', {
          'data-test': 'focused-day-state',
        }, `${props.currentYear}-${props.currentMonth}-${props.focusedDay ?? 'none'}`),
      ])
    },
  }),
}))
vi.mock('@/components/duty/DutyCalendarContent.vue', () => ({
  default: defineComponent({
    props: {
      days: Array,
      currentYear: Number,
      currentMonth: Number,
      calendarDataYear: Number,
      calendarDataMonth: Number,
      isCalendarMonthLoaded: Boolean,
      isMonthLoading: Boolean,
      schedulesByDays: Array,
      pinnedDDay: Object,
      duties: Array,
      holidays: Array,
      otherDuties: Array,
      highlightDay: Object,
      todosDueByDays: Array,
    },
    emits: ['day-click', 'batch-duty-change'],
    setup(props, { slots, emit }) {
      return () => mocks.rendered('calendar') ?? h('div', {
        'data-test': 'duty-calendar-content',
        'data-current-month': `${props.currentYear}-${props.currentMonth}`,
        'data-calendar-month': `${props.calendarDataYear}-${props.calendarDataMonth}`,
        'data-calendar-loaded': props.isCalendarMonthLoaded,
        'data-month-loading': props.isMonthLoading,
        'data-day-count': props.days?.length ?? 0,
        'data-schedules': JSON.stringify(props.schedulesByDays),
        'data-duties': JSON.stringify(props.duties),
        'data-holidays': JSON.stringify(props.holidays),
        'data-comparison': JSON.stringify(props.otherDuties),
        'data-highlight-day': JSON.stringify(props.highlightDay ?? null),
        'data-pinned': props.pinnedDDay?.title,
        'data-todos': JSON.stringify(props.todosDueByDays),
      }, [
        h('button', { 'data-test': 'open-calendar-day', onClick: () => {
          const day = (props.days as Array<{ year: number; month: number; day: number }>)
            .find(day => day.year === props.calendarDataYear && day.month === props.calendarDataMonth)!
          emit('day-click', day, 0)
        } }),
        h('button', { 'data-test': 'change-calendar-duty', onClick: () => {
          emit('batch-duty-change', { year: props.calendarDataYear, month: props.calendarDataMonth, day: 1 }, null)
        } }),
        ...(slots.default?.() ?? []),
      ])
    },
  }),
}))
vi.mock('@/components/common/YearMonthPicker.vue', () => ({
  default: defineComponent({
    props: { isOpen: Boolean, currentYear: Number },
    emits: ['select'],
    setup(props, { emit }) {
      return () => props.isOpen
        ? h('button', {
          'data-test': 'select-january',
          onClick: () => emit('select', props.currentYear, 1),
        }, 'January')
        : null
    },
  }),
}))
vi.mock('@/components/common/ReportModal.vue', () => emptyStub)

const { default: DutyView } = await import('./DutyView.vue')
const { useMyCalendarStore } = await import('@/stores/myCalendar')

type DDay = {
  id: number
  title: string
  date: string
  isPrivate: boolean
  calc: number
}

function makeDDay(overrides: Partial<DDay> = {}): DDay {
  return {
    id: 1,
    title: '기존 제목',
    date: '2030-01-01',
    isPrivate: false,
    calc: 10,
    ...overrides,
  }
}

function makeCalendarDays(year: number, month: number) {
  const firstDay = new Date(year, month - 1, 1)
  const firstVisibleDay = new Date(year, month - 1, 1 - firstDay.getDay())
  return Array.from({ length: 42 }, (_, index) => {
    const date = new Date(firstVisibleDay.getFullYear(), firstVisibleDay.getMonth(), firstVisibleDay.getDate() + index)
    return { year: date.getFullYear(), month: date.getMonth() + 1, day: date.getDate() }
  })
}

function installBrowserGlobals() {
  const values = new Map<string, string>()
  const storage = {
    getItem: (key: string) => values.get(key) ?? null,
    setItem: (key: string, value: string) => values.set(key, value),
    removeItem: (key: string) => values.delete(key),
    clear: () => values.clear(),
  }
  const windowValue = {
    localStorage: storage,
    sessionStorage: storage,
    history: { state: {} },
    addEventListener: vi.fn(),
    removeEventListener: vi.fn(),
    innerWidth: 390,
  }
  Object.defineProperty(globalThis, 'localStorage', { configurable: true, value: storage })
  Object.defineProperty(globalThis, 'sessionStorage', { configurable: true, value: storage })
  Object.defineProperty(globalThis, 'window', { configurable: true, value: windowValue })
}

async function flush() {
  for (let index = 0; index < 6; index += 1) {
    await Promise.resolve()
    await nextTick()
  }
}

async function mountDutyView() {
  installBrowserGlobals()
  const mounted = mountHost(DutyView, {}, [{
    install(app: ReturnType<typeof mountHost>['app']) {
      app.component('RouterLink', defineComponent({ setup: (_, { slots }) => () => h('a', slots.default?.()) }))
    },
  }])
  await flush()
  return mounted
}

function nodeByDataTest(root: HostNode, value: string): HostNode {
  const node = findHostNode(root, candidate => candidate.props['data-test'] === value)
  if (!node) throw new Error(`Could not find ${value}`)
  return node
}

function titleInput(root: HostNode): HostNode {
  const node = findHostNode(root, candidate => candidate.type === 'input' && candidate.props.type === 'text')
  if (!node) throw new Error('Could not find D-Day title input')
  return node
}

function saveButton(root: HostNode): HostNode {
  const node = findHostNode(root, candidate =>
    candidate.type === 'button' && String(candidate.props.class ?? '').includes('text-dp-text-on-dark'))
  if (!node) throw new Error('Could not find D-Day save button')
  return node
}

function inlineError(root: HostNode): string | null {
  const node = findHostNode(root, candidate => candidate.props.role === 'alert')
  return node ? hostText(node).trim() : null
}

function enterTitle(root: HostNode, title: string) {
  triggerHost(titleInput(root), 'onInput', { target: { value: title } })
}

function openAddModal(root: HostNode) {
  triggerHost(nodeByDataTest(root, 'dday-add'), 'onClick')
}

function closeMounted(mounted: { app: { unmount: () => void } }) {
  mounted.app.unmount()
}

beforeEach(() => {
  vi.clearAllMocks()
  setActivePinia(createPinia())
  mocks.route.params = reactive({ id: '1' })
  mocks.authStore.user = { id: 1, name: 'Tester', teamId: null, isAdmin: false }
  mocks.authStore.isLoggedIn = true
  mocks.filterStore.isBlocked.mockReturnValue(false)
  mocks.memberApi.getMyInfo.mockResolvedValue({
    data: {
      id: 1,
      name: 'Tester',
      teamId: null,
      hasProfilePhoto: false,
      profilePhotoVersion: 0,
    },
  })
  mocks.friendApi.getFriends.mockResolvedValue({ data: [] })
  mocks.memberApi.getMemberById.mockImplementation((id: number) => Promise.resolve({ data: { id, name: `Member ${id}`, teamId: null } }))
  mocks.ddayApi.getDDaysByMemberId.mockResolvedValue({ data: [] })
  mocks.todoApi.getBoard.mockResolvedValue({ todo: [], inProgress: [] })
  mocks.dutyApi.getCalendar.mockResolvedValue([])
  mocks.dutyApi.getDuties.mockResolvedValue([])
  mocks.dutyApi.getHolidays.mockResolvedValue([])
  mocks.dutyApi.canManage.mockResolvedValue(false)
  mocks.dutyApi.getOtherDuties.mockResolvedValue([])
  mocks.scheduleApi.getSchedules.mockResolvedValue([])
  mocks.ddayApi.getMyDDays.mockResolvedValue({ data: [] })
  mocks.ddayApi.saveDDay.mockResolvedValue({ data: makeDDay({ id: 10, title: '새 제목' }) })
})

describe('DutyView D-Day saves', () => {
  it('creates a D-Day and sends the edited title to the API', async () => {
    const mounted = await mountDutyView()
    openAddModal(mounted.root)
    await flush()
    enterTitle(mounted.root, '여행')
    triggerHost(saveButton(mounted.root), 'onClick')
    await flush()

    expect(mocks.ddayApi.saveDDay).toHaveBeenCalledOnce()
    expect(mocks.ddayApi.saveDDay).toHaveBeenCalledWith({
      id: undefined,
      title: '여행',
      date: expect.any(String),
      isPrivate: false,
    })
    expect(findHostNode(mounted.root, node => node.type === 'input' && node.props.type === 'text')).toBeNull()
    closeMounted(mounted)
  })

  it('updates an existing D-Day through the same save path', async () => {
    const existing = makeDDay({ id: 7, title: '이전 제목' })
    mocks.ddayApi.getMyDDays.mockResolvedValue({ data: [existing] })
    mocks.ddayApi.saveDDay.mockResolvedValue({ data: makeDDay({ id: 7, title: '새 제목' }) })
    const mounted = await mountDutyView()
    triggerHost(nodeByDataTest(mounted.root, 'dday-open-7'), 'onClick')
    await flush()
    triggerHost(nodeByDataTest(mounted.root, 'dday-edit'), 'onClick')
    await flush()
    enterTitle(mounted.root, '새 제목')
    triggerHost(saveButton(mounted.root), 'onClick')
    await flush()

    expect(mocks.ddayApi.saveDDay).toHaveBeenCalledWith({
      id: 7,
      title: '새 제목',
      date: '2030-01-01',
      isPrivate: false,
    })
    closeMounted(mounted)
  })

  it('blocks public titles before the API call and keeps the modal input', async () => {
    mocks.filterStore.isBlocked.mockReturnValue(true)
    const mounted = await mountDutyView()
    openAddModal(mounted.root)
    await flush()
    enterTitle(mounted.root, '금지')
    triggerHost(saveButton(mounted.root), 'onClick')
    await flush()

    expect(mocks.filterStore.isBlocked).toHaveBeenCalledWith('금지')
    expect(mocks.ddayApi.saveDDay).not.toHaveBeenCalled()
    expect(mocks.showError).not.toHaveBeenCalled()
    expect(inlineError(mounted.root)).toBe('client-filtered-message')
    expect(titleInput(mounted.root).value).toBe('금지')
    closeMounted(mounted)
  })

  it('allows private D-Days without applying the public UGC filter', async () => {
    mocks.filterStore.isBlocked.mockReturnValue(true)
    const mounted = await mountDutyView()
    openAddModal(mounted.root)
    await flush()
    enterTitle(mounted.root, '금지')
    const privateToggle = findHostNode(mounted.root, node =>
      node.type === 'button' && String(node.props.class ?? '').includes('relative inline-flex'))
    if (!privateToggle) throw new Error('Could not find private D-Day toggle')
    triggerHost(privateToggle, 'onClick')
    await flush()
    triggerHost(saveButton(mounted.root), 'onClick')
    await flush()

    expect(mocks.filterStore.isBlocked).not.toHaveBeenCalled()
    expect(mocks.ddayApi.saveDDay).toHaveBeenCalledWith({
      id: undefined,
      title: '금지',
      date: expect.any(String),
      isPrivate: true,
    })
    closeMounted(mounted)
  })

  it('maps a server content-filter error and keeps the entered input after failure', async () => {
    mocks.ddayApi.saveDDay.mockRejectedValue({ status: 400, code: 'contentFilter.blocked' })
    const mounted = await mountDutyView()
    openAddModal(mounted.root)
    await flush()
    enterTitle(mounted.root, '서버 차단')
    triggerHost(saveButton(mounted.root), 'onClick')
    await flush()

    expect(mocks.showError).not.toHaveBeenCalled()
    expect(inlineError(mounted.root)).toBe('server-filtered-message')
    expect(titleInput(mounted.root).value).toBe('서버 차단')
    expect(saveButton(mounted.root).props.disabled).toBe(false)
    closeMounted(mounted)
  })

  it('clears the inline save error on the next edit and on the next attempt', async () => {
    mocks.ddayApi.saveDDay.mockRejectedValueOnce({ status: 400, code: 'contentFilter.blocked' })
    const mounted = await mountDutyView()
    openAddModal(mounted.root)
    await flush()
    enterTitle(mounted.root, '서버 차단')
    triggerHost(saveButton(mounted.root), 'onClick')
    await flush()
    expect(inlineError(mounted.root)).toBe('server-filtered-message')

    enterTitle(mounted.root, '서버 차단 수정')
    await flush()
    expect(inlineError(mounted.root)).toBeNull()

    mocks.ddayApi.saveDDay.mockRejectedValueOnce({ status: 400, code: 'contentFilter.blocked' })
    triggerHost(saveButton(mounted.root), 'onClick')
    await flush()
    expect(inlineError(mounted.root)).toBe('server-filtered-message')
    closeMounted(mounted)
  })

  it('starts a reopened D-Day form without the previous save error', async () => {
    mocks.ddayApi.saveDDay.mockRejectedValueOnce({ status: 400, code: 'contentFilter.blocked' })
    const mounted = await mountDutyView()
    openAddModal(mounted.root)
    await flush()
    enterTitle(mounted.root, '서버 차단')
    triggerHost(saveButton(mounted.root), 'onClick')
    await flush()
    expect(inlineError(mounted.root)).toBe('server-filtered-message')

    const cancel = findHostNode(mounted.root, node =>
      node.type === 'button' && hostText(node).includes('common.actions.cancel'))
    if (!cancel) throw new Error('Could not find the D-Day cancel button')
    triggerHost(cancel, 'onClick')
    await flush()
    openAddModal(mounted.root)
    await flush()
    expect(inlineError(mounted.root)).toBeNull()
    closeMounted(mounted)
  })

  it('prevents a second click while the D-Day request is in flight and restores the button', async () => {
    let resolveRequest!: (value: { data: DDay }) => void
    mocks.ddayApi.saveDDay.mockReturnValue(new Promise(resolve => {
      resolveRequest = resolve
    }))
    const mounted = await mountDutyView()
    openAddModal(mounted.root)
    await flush()
    enterTitle(mounted.root, '중복 방지')
    const button = saveButton(mounted.root)
    triggerHost(button, 'onClick')
    await flush()
    expect(mocks.ddayApi.saveDDay).toHaveBeenCalledOnce()
    expect(button.props.disabled).toBe(true)
    triggerHost(button, 'onClick')
    expect(mocks.ddayApi.saveDDay).toHaveBeenCalledOnce()

    resolveRequest({ data: makeDDay({ id: 11, title: '중복 방지' }) })
    await flush()
    expect(findHostNode(mounted.root, node => node.type === 'input' && node.props.type === 'text')).toBeNull()
    closeMounted(mounted)
  })
})

describe('DutyView date highlight', () => {
  function highlightDay(root: HostNode) {
    return JSON.parse(String(nodeByDataTest(root, 'duty-calendar-content').props['data-highlight-day']))
  }

  function windowListener(event: string) {
    const calls = vi.mocked(window.addEventListener).mock.calls
    return calls.find(([name]) => name === event)![1] as unknown as (event: Event) => void
  }

  it('highlights a search result date and keeps going to this month a pure navigation', async () => {
    const mounted = await mountDutyView()
    expect(highlightDay(mounted.root)).toBeNull()

    triggerHost(nodeByDataTest(mounted.root, 'search-go-to-date'), 'onClick')
    await flush()
    expect(highlightDay(mounted.root)).toEqual({ year: 2026, month: 3, day: 14 })

    triggerHost(nodeByDataTest(mounted.root, 'go-to-this-month'), 'onClick')
    await flush()
    const today = new Date()
    expect(nodeByDataTest(mounted.root, 'duty-calendar-content').props['data-current-month'])
      .toBe(`${today.getFullYear()}-${today.getMonth() + 1}`)
    expect(highlightDay(mounted.root)).toBeNull()
    closeMounted(mounted)
  })

  it('does not highlight today when the footer jumps to this month', async () => {
    const mounted = await mountDutyView()
    triggerHost(nodeByDataTest(mounted.root, 'search-go-to-date'), 'onClick')
    await flush()
    windowListener('duty-go-to-today')(new Event('duty-go-to-today'))
    await flush()
    expect(highlightDay(mounted.root)).toBeNull()
    closeMounted(mounted)
  })
})

describe('DutyView schedule search', () => {
  const closedSearch = {
    isOpen: false,
    query: '',
    results: 0,
    pageInfo: { pageNumber: 0, pageSize: 10, totalPages: 0, totalElements: 0 },
  }

  function searchState(root: HostNode) {
    return JSON.parse(String(nodeByDataTest(root, 'search-modal').props['data-state']))
  }

  function searchPage(page: number) {
    return {
      content: [{ id: `s${page}`, content: `dd ${page}`, startDateTime: '2026-03-14T09:00', endDateTime: '2026-03-14T10:00' }],
      number: page,
      size: 10,
      totalPages: 2,
      totalElements: 11,
    }
  }

  async function search(root: HostNode) {
    triggerHost(nodeByDataTest(root, 'search-submit'), 'onClick')
    await flush()
    expect(searchState(root)).toMatchObject({ isOpen: true, query: 'dd', results: 1 })
  }

  it('starts the next search empty however the search closed', async () => {
    mocks.scheduleApi.searchSchedules.mockImplementation((_id: number, _query: string, page: number) =>
      Promise.resolve(searchPage(page)))
    const mounted = await mountDutyView()

    await search(mounted.root)
    triggerHost(nodeByDataTest(mounted.root, 'search-close'), 'onClick')
    await flush()
    expect(searchState(mounted.root)).toEqual(closedSearch)

    await search(mounted.root)
    triggerHost(nodeByDataTest(mounted.root, 'search-go-to-date'), 'onClick')
    await flush()
    expect(searchState(mounted.root)).toEqual(closedSearch)
    expect(JSON.parse(String(nodeByDataTest(mounted.root, 'duty-calendar-content').props['data-highlight-day'])))
      .toEqual({ year: 2026, month: 3, day: 14 })
    closeMounted(mounted)
  })

  it('keeps a search closed when its answer arrives after closing', async () => {
    let answerLatePage: (value: ReturnType<typeof searchPage>) => void = () => {}
    mocks.scheduleApi.searchSchedules
      .mockResolvedValueOnce(searchPage(0))
      .mockReturnValueOnce(new Promise(resolve => { answerLatePage = resolve }))
    const mounted = await mountDutyView()

    await search(mounted.root)
    triggerHost(nodeByDataTest(mounted.root, 'search-next-page'), 'onClick')
    await flush()
    triggerHost(nodeByDataTest(mounted.root, 'search-close'), 'onClick')
    await flush()
    answerLatePage(searchPage(1))
    await flush()

    expect(searchState(mounted.root)).toEqual(closedSearch)
    closeMounted(mounted)
  })
})

describe('DutyView teamless duty guidance', () => {
  it('explains that duty input requires a team and links to the team menu', async () => {
    const mounted = await mountDutyView()

    const banner = nodeByDataTest(mounted.root, 'teamless-duty-guidance')
    expect(hostText(banner)).toContain('duty.view.teamRequired')

    triggerHost(nodeByDataTest(mounted.root, 'teamless-duty-guidance-action'), 'onClick')
    expect(mocks.router.push).toHaveBeenCalledWith('/team')

    closeMounted(mounted)
  })
})

function deferred<T>() {
  let resolve!: (value: T) => void
  let reject!: (reason: unknown) => void
  const promise = new Promise<T>((yes, no) => { resolve = yes; reject = no })
  return { promise, resolve, reject }
}

describe('DutyView calendar response ordering', () => {
  it.each([21, 0])('keeps the previous duty counts until the new month returns %i working days', async workingDays => {
    const today = new Date()
    const year = today.getFullYear()
    const month = today.getMonth() + 1
    const next = new Date(year, month, 1)
    const nextYear = next.getFullYear()
    const nextMonth = next.getMonth() + 1
    const makeDuties = (y: number, m: number, count: number) => Array.from({ length: count }, (_, index) => ({
      year: y, month: m, day: index + 1, dutyTypeId: 1, dutyType: 'Day', dutyColor: '#123456', isOff: false,
    }))
    mocks.memberApi.getMyInfo.mockResolvedValue({ data: { id: 1, name: 'Tester', teamId: 5 } })
    mocks.dutyApi.getTeam.mockResolvedValue({ dutyTypes: [
      { id: 1, name: 'Day', color: '#123456' },
      { id: null, name: 'Off', color: null },
    ] })
    mocks.dutyApi.getCalendar.mockImplementation((y: number, m: number) => Promise.resolve(makeCalendarDays(y, m)))
    mocks.dutyApi.getDuties.mockResolvedValue(makeDuties(year, month, 20))
    const mounted = await mountDutyView()
    const counts = () => JSON.parse(String(nodeByDataTest(mounted.root, 'duty-loading').props['data-counts']))
      .map((type: { cnt: number }) => type.cnt)
    const oldCounts = [20, new Date(year, month, 0).getDate() - 20]
    expect(counts()).toEqual(oldCounts)

    const calendar = deferred<ReturnType<typeof makeCalendarDays>>()
    const duties = deferred<ReturnType<typeof makeDuties>>()
    mocks.dutyApi.getCalendar.mockReturnValueOnce(calendar.promise)
    mocks.dutyApi.getDuties.mockReturnValueOnce(duties.promise)
    triggerHost(nodeByDataTest(mounted.root, 'next-month'), 'onClick')
    await flush()
    expect(counts()).toEqual(oldCounts)
    calendar.resolve(makeCalendarDays(nextYear, nextMonth))
    await flush()
    expect(counts()).toEqual(oldCounts)
    duties.resolve(makeDuties(nextYear, nextMonth, workingDays))
    await flush()
    expect(counts()).toEqual([workingDays, new Date(nextYear, nextMonth, 0).getDate() - workingDays])
    if (workingDays > 0) {
      const update = deferred<void>()
      const refreshedDuties = deferred<ReturnType<typeof makeDuties>>()
      mocks.dutyApi.updateDuty.mockReturnValueOnce(update.promise)
      mocks.dutyApi.getDuties.mockReturnValueOnce(refreshedDuties.promise)
      triggerHost(nodeByDataTest(mounted.root, 'toggle-batch-edit'), 'onClick')
      await flush()
      triggerHost(nodeByDataTest(mounted.root, 'quick-duty-change'), 'onClick')
      await flush()
      expect(counts()).toEqual([workingDays - 1, new Date(nextYear, nextMonth, 0).getDate() - workingDays + 1])
      const consoleError = vi.spyOn(console, 'error').mockImplementation(() => {})
      update.reject(new Error('update failed'))
      await flush()
      expect(counts()).toEqual([workingDays, new Date(nextYear, nextMonth, 0).getDate() - workingDays])
      refreshedDuties.resolve(makeDuties(nextYear, nextMonth, workingDays))
      await flush()
      consoleError.mockRestore()
    }
    closeMounted(mounted)
  })

  it.each(['display', 'actions'] as const)('waits for current monthly payloads at the %s boundary', async boundary => {
    const today = new Date()
    const year = today.getFullYear()
    const month = today.getMonth() + 1
    function schedule(label: string, y: number, m: number) {
      return [[{ id: label, content: label, year: y, month: m, dayOfMonth: 1,
        startDateTime: `${y}-${String(m).padStart(2, '0')}-01T00:00`, endDateTime: `${y}-${String(m).padStart(2, '0')}-01T00:00`,
        totalDays: 1, daysFromStart: 1, tags: [], attachments: [] }]]
    }
    mocks.dutyApi.getCalendar.mockImplementation((y: number, m: number) => Promise.resolve(makeCalendarDays(y, m)))
    mocks.memberApi.getMyInfo.mockResolvedValue({ data: { id: 1, name: 'Tester', teamId: 5 } })
    mocks.dutyApi.getTeam.mockResolvedValue({ dutyTypes: [] })
    mocks.scheduleApi.getSchedules.mockResolvedValue(schedule('old schedule', year, month))
    mocks.dutyApi.getDuties.mockResolvedValue([{ year, month, day: 1, dutyType: 'old duty', dutyColor: '#123456' }])
    mocks.dutyApi.getHolidays.mockResolvedValue([[{ dateName: 'old holiday' }]])
    const mounted = await mountDutyView()
    mocks.dutyApi.getOtherDuties.mockResolvedValue([{ memberId: 2, name: 'old comparison', duties: [] }])
    triggerHost(nodeByDataTest(mounted.root, 'toggle-comparison'), 'onClick')
    await flush()
    const pending = {
      schedules: deferred<unknown[]>(), duties: deferred<unknown[]>(),
      holidays: deferred<unknown[]>(), comparison: deferred<unknown[]>(),
    }
    mocks.scheduleApi.getSchedules.mockReturnValueOnce(pending.schedules.promise)
    mocks.dutyApi.getDuties.mockReturnValueOnce(pending.duties.promise)
    mocks.dutyApi.getHolidays.mockReturnValueOnce(pending.holidays.promise)
    mocks.dutyApi.getOtherDuties.mockReturnValueOnce(pending.comparison.promise)
    triggerHost(nodeByDataTest(mounted.root, 'next-month'), 'onClick')
    await flush()
    const calendar = () => nodeByDataTest(mounted.root, 'duty-calendar-content')
    const [nextYear, nextMonth] = String(calendar().props['data-current-month']).split('-').map(Number)
    expect(calendar().props['data-calendar-month']).toBe(`${nextYear}-${nextMonth}`)
    expect(calendar().props['data-month-loading']).toBe(true)
    if (boundary === 'display') {
      for (const field of ['schedules', 'duties', 'holidays', 'comparison']) {
        expect(String(calendar().props[`data-${field}`])).not.toContain('old ')
      }
    } else {
      expect(calendar().props['data-calendar-loaded']).toBe(false)
      triggerHost(nodeByDataTest(mounted.root, 'open-calendar-day'), 'onClick')
      expect(nodeByDataTest(mounted.root, 'day-detail').props['data-open']).toBe(false)
      triggerHost(nodeByDataTest(mounted.root, 'toggle-batch-edit'), 'onClick')
      await flush()
      triggerHost(nodeByDataTest(mounted.root, 'change-calendar-duty'), 'onClick')
      triggerHost(nodeByDataTest(mounted.root, 'quick-duty-change'), 'onClick')
      expect(mocks.dutyApi.updateDuty).not.toHaveBeenCalled()
      triggerHost(nodeByDataTest(mounted.root, 'toggle-batch-edit'), 'onClick')
      await flush()
    }
    pending.schedules.resolve(schedule('new schedule', nextYear!, nextMonth!))
    pending.duties.resolve([])
    pending.holidays.resolve([])
    pending.comparison.resolve([])
    await flush()
    expect(calendar().props['data-month-loading']).toBe(false)
    expect(calendar().props['data-calendar-loaded']).toBe(true)
    expect(String(calendar().props['data-schedules'])).toContain('new schedule')
    triggerHost(nodeByDataTest(mounted.root, 'open-calendar-day'), 'onClick')
    await flush()
    expect(nodeByDataTest(mounted.root, 'day-detail').props['data-open']).toBe(true)
    closeMounted(mounted)
  })

  it('clears obsolete duty loading when the replacement calendar fails', async () => {
    mocks.dutyApi.getCalendar.mockImplementation((year: number, month: number) => Promise.resolve(makeCalendarDays(year, month)))
    const mounted = await mountDutyView()
    const pending = deferred<unknown[]>()
    mocks.dutyApi.getDuties.mockReturnValueOnce(pending.promise)
    triggerHost(nodeByDataTest(mounted.root, 'next-month'), 'onClick')
    await flush()
    expect(nodeByDataTest(mounted.root, 'duty-loading').props['data-loading']).toBe(true)
    mocks.dutyApi.getCalendar.mockRejectedValueOnce(new Error('current calendar unavailable'))
    const consoleError = vi.spyOn(console, 'error').mockImplementation(() => {})
    triggerHost(nodeByDataTest(mounted.root, 'prev-month'), 'onClick')
    await flush()
    expect(nodeByDataTest(mounted.root, 'duty-loading').props['data-loading']).toBe(false)
    pending.resolve([])
    await flush()
    consoleError.mockRestore()
    closeMounted(mounted)
  })

  it('keeps the current member when an earlier member profile finishes late', async () => {
    mocks.dutyApi.getCalendar.mockImplementation((year: number, month: number) => Promise.resolve(makeCalendarDays(year, month)))
    const mounted = await mountDutyView()
    const pending = deferred<{ data: { id: number; name: string; teamId: null } }>()
    mocks.memberApi.getMemberById.mockReturnValueOnce(pending.promise)
    mocks.route.params.id = '2'
    await flush()
    mocks.route.params.id = '3'
    await flush()
    expect(hostText(nodeByDataTest(mounted.root, 'calendar-member-name'))).toBe('Member 3')
    pending.resolve({ data: { id: 2, name: 'Stale member 2', teamId: null } })
    await flush()
    expect(hostText(nodeByDataTest(mounted.root, 'calendar-member-name'))).toBe('Member 3')
    closeMounted(mounted)
  })

  it('ignores the old member schedules and D-Days after the route changes', async () => {
    mocks.dutyApi.getCalendar.mockImplementation((year: number, month: number) => Promise.resolve(makeCalendarDays(year, month)))
    const schedules = deferred<unknown[]>()
    const ddays = deferred<{ data: DDay[] }>()
    mocks.scheduleApi.getSchedules.mockReturnValueOnce(schedules.promise)
    mocks.ddayApi.getMyDDays.mockReturnValueOnce(ddays.promise)
    const mounted = await mountDutyView()
    mocks.route.params.id = '2'
    await flush()
    const before = nodeByDataTest(mounted.root, 'duty-calendar-content').props['data-schedules']
    const today = new Date()
    schedules.resolve([[{ id: 'stale', content: 'Stale schedule', year: today.getFullYear(), month: today.getMonth() + 1,
      dayOfMonth: 1, startDateTime: today.toISOString(), endDateTime: today.toISOString(), totalDays: 1, daysFromStart: 1,
      tags: [], attachments: [] }]])
    ddays.resolve({ data: [makeDDay({ id: 99, title: 'Stale D-Day' })] })
    await flush()
    expect(nodeByDataTest(mounted.root, 'duty-calendar-content').props['data-schedules']).toBe(before)
    expect(hostText(mounted.root)).not.toContain('Stale D-Day')
    closeMounted(mounted)
  })

  it.each(['schedules', 'duties', 'holidays'] as const)('ignores late %s after returning to the original month', async loader => {
    mocks.dutyApi.getCalendar.mockImplementation((year: number, month: number) => Promise.resolve(makeCalendarDays(year, month)))
    mocks.memberApi.getMyInfo.mockResolvedValue({ data: { id: 1, name: 'Tester', teamId: 5 } })
    mocks.dutyApi.getTeam.mockResolvedValue({ dutyTypes: [{ id: 1, name: 'Day', color: '#123456' }] })
    const mounted = await mountDutyView()
    const calendar = () => nodeByDataTest(mounted.root, 'duty-calendar-content')
    const originalMonth = calendar().props['data-current-month']
    const pending = deferred<unknown[]>()
    const request = { schedules: mocks.scheduleApi.getSchedules, duties: mocks.dutyApi.getDuties, holidays: mocks.dutyApi.getHolidays }[loader]
    request.mockReturnValueOnce(pending.promise)
    triggerHost(nodeByDataTest(mounted.root, 'next-month'), 'onClick')
    await flush()
    const [year, month] = String(calendar().props['data-current-month']).split('-').map(Number)
    triggerHost(nodeByDataTest(mounted.root, 'prev-month'), 'onClick')
    await flush()
    expect(calendar().props['data-current-month']).toBe(originalMonth)
    const before = calendar().props[`data-${loader}`]
    const countsBefore = nodeByDataTest(mounted.root, 'duty-loading').props['data-counts']
    const late = {
      schedules: [[{ id: 'stale', content: 'stale', year, month, dayOfMonth: 1,
        startDateTime: `${year}-${String(month).padStart(2, '0')}-01T00:00`, endDateTime: `${year}-${String(month).padStart(2, '0')}-01T00:00`,
        daysFromStart: 1, totalDays: 1, visibility: 'PUBLIC', tags: [], attachments: [] }]],
      duties: [{ year, month, day: 1, dutyTypeId: 1, dutyType: 'stale', dutyColor: '#123456' }],
      holidays: [[{ localDate: `${year}${String(month).padStart(2, '0')}01`, dateName: 'stale', isHoliday: true }]],
    }[loader]
    pending.resolve(late)
    await flush()
    expect(calendar().props[`data-${loader}`]).toBe(before)
    expect(nodeByDataTest(mounted.root, 'duty-loading').props['data-counts']).toBe(countsBefore)
    expect(calendar().props['data-month-loading']).toBe(false)
    closeMounted(mounted)
  })

  it('does not accept an earlier calendar response when the same month is requested again', async () => {
    mocks.dutyApi.getCalendar.mockImplementation((year: number, month: number) => Promise.resolve(makeCalendarDays(year, month)))
    const mounted = await mountDutyView()
    const oldCalendar = deferred<ReturnType<typeof makeCalendarDays>>()
    mocks.dutyApi.getCalendar.mockReturnValueOnce(oldCalendar.promise)
    triggerHost(nodeByDataTest(mounted.root, 'next-month'), 'onClick')
    await flush()
    const requestedMonth = nodeByDataTest(mounted.root, 'duty-calendar-content').props['data-current-month']
    triggerHost(nodeByDataTest(mounted.root, 'next-month'), 'onClick')
    await flush()
    const loadedMonth = nodeByDataTest(mounted.root, 'duty-calendar-content').props['data-calendar-month']
    const newestCalendar = deferred<ReturnType<typeof makeCalendarDays>>()
    mocks.dutyApi.getCalendar.mockReturnValueOnce(newestCalendar.promise)
    triggerHost(nodeByDataTest(mounted.root, 'prev-month'), 'onClick')
    await flush()
    const [year, month] = String(requestedMonth).split('-').map(Number)
    oldCalendar.resolve(makeCalendarDays(year!, month!))
    await flush()
    expect(nodeByDataTest(mounted.root, 'duty-calendar-content').props['data-calendar-month']).toBe(loadedMonth)
    newestCalendar.resolve(makeCalendarDays(year!, month!))
    await flush()
    expect(nodeByDataTest(mounted.root, 'duty-calendar-content').props['data-calendar-month']).toBe(requestedMonth)
    closeMounted(mounted)
  })

  it('numbers comparisons in selection order across month changes and reselection', async () => {
    const mounted = await mountDutyView()
    mocks.dutyApi.getOtherDuties.mockImplementation((ids: number[]) =>
      [...ids].reverse().map(memberId => ({ memberId, name: String(memberId), duties: [] })))
    async function click(action: string) {
      triggerHost(nodeByDataTest(mounted.root, action), 'onClick')
      await flush()
    }
    function order() {
      const data = nodeByDataTest(mounted.root, 'duty-calendar-content').props['data-comparison']
      return JSON.parse(String(data)).map((item: { memberId: number }) => item.memberId)
    }
    await click('toggle-third')
    await click('toggle-comparison')
    expect(order()).toEqual([3, 2])
    await click('next-month')
    expect(order()).toEqual([3, 2])
    await click('toggle-third')
    expect(order()).toEqual([2])
    await click('toggle-third')
    expect(order()).toEqual([2, 3])
    closeMounted(mounted)
  })

  it.each(['resolve', 'reject'] as const)('ignores a comparison %s after the comparison is cleared', async outcome => {
    const mounted = await mountDutyView()
    const pending = deferred<unknown[]>()
    mocks.dutyApi.getOtherDuties.mockReturnValueOnce(pending.promise)
    triggerHost(nodeByDataTest(mounted.root, 'toggle-comparison'), 'onClick')
    await flush()
    triggerHost(nodeByDataTest(mounted.root, 'clear-comparison'), 'onClick')
    await flush()
    if (outcome === 'resolve') pending.resolve([{ memberId: 2, name: 'stale', duties: [] }])
    else pending.reject(new Error('stale failure'))
    await flush()
    expect(nodeByDataTest(mounted.root, 'duty-calendar-content').props['data-comparison']).toBe('[]')
    expect(mocks.showError).not.toHaveBeenCalled()
    closeMounted(mounted)
  })
})

describe('DutyView quick duty month changes', () => {
  it('keeps the month height reserved until the aligned schedule response finishes', async () => {
    mocks.dutyApi.getCalendar.mockImplementation((year: number, month: number) => Promise.resolve(makeCalendarDays(year, month)))
    const mounted = await mountDutyView()
    let resolveSchedules!: (value: never[]) => void
    mocks.scheduleApi.getSchedules.mockReturnValueOnce(new Promise<never[]>(resolve => { resolveSchedules = resolve }))
    const calendar = () => nodeByDataTest(mounted.root, 'duty-calendar-content')

    triggerHost(nodeByDataTest(mounted.root, 'next-month'), 'onClick')
    await flush()
    expect(calendar().props['data-calendar-loaded']).toBe(false)
    expect(calendar().props['data-month-loading']).toBe(true)

    resolveSchedules([])
    await flush()
    expect(calendar().props['data-month-loading']).toBe(false)
    expect(calendar().props['data-calendar-loaded']).toBe(true)
    closeMounted(mounted)
  })

  it('keeps the old calendar and skips aligned data requests when the new calendar fails', async () => {
    const today = new Date()
    const initialYear = today.getFullYear()
    const initialMonth = today.getMonth() + 1
    const nextMonthDate = new Date(initialYear, initialMonth, 1)
    const nextYear = nextMonthDate.getFullYear()
    const nextMonth = nextMonthDate.getMonth() + 1
    mocks.dutyApi.getCalendar.mockImplementation((year: number, month: number) => {
      if (year === nextYear && month === nextMonth) return Promise.reject(new Error('calendar unavailable'))
      return Promise.resolve(makeCalendarDays(year, month))
    })
    const mounted = await mountDutyView()
    const calendar = () => nodeByDataTest(mounted.root, 'duty-calendar-content')
    const requestCounts = {
      duties: mocks.dutyApi.getDuties.mock.calls.length,
      schedules: mocks.scheduleApi.getSchedules.mock.calls.length,
      holidays: mocks.dutyApi.getHolidays.mock.calls.length,
      otherDuties: mocks.dutyApi.getOtherDuties.mock.calls.length,
    }
    const consoleError = vi.spyOn(console, 'error').mockImplementation(() => {})

    triggerHost(nodeByDataTest(mounted.root, 'next-month'), 'onClick')
    await flush()

    expect(calendar().props['data-current-month']).toBe(`${nextYear}-${nextMonth}`)
    expect(calendar().props['data-calendar-month']).toBe(`${initialYear}-${initialMonth}`)
    expect(calendar().props['data-calendar-loaded']).toBe(false)
    expect(mocks.dutyApi.getDuties).toHaveBeenCalledTimes(requestCounts.duties)
    expect(mocks.scheduleApi.getSchedules).toHaveBeenCalledTimes(requestCounts.schedules)
    expect(mocks.dutyApi.getHolidays).toHaveBeenCalledTimes(requestCounts.holidays)
    expect(mocks.dutyApi.getOtherDuties).toHaveBeenCalledTimes(requestCounts.otherDuties)

    consoleError.mockRestore()
    closeMounted(mounted)
  })

  it('keeps the loaded month until its newest calendar response arrives', async () => {
    let resolveFirstTarget!: (days: ReturnType<typeof makeCalendarDays>) => void
    let resolveLatestTarget!: (days: ReturnType<typeof makeCalendarDays>) => void
    const firstTargetCalendar = new Promise<ReturnType<typeof makeCalendarDays>>(resolve => { resolveFirstTarget = resolve })
    const latestTargetCalendar = new Promise<ReturnType<typeof makeCalendarDays>>(resolve => { resolveLatestTarget = resolve })
    const today = new Date()
    const initialYear = today.getFullYear()
    const initialMonth = today.getMonth() + 1
    const nextMonthDate = new Date(initialYear, initialMonth, 1)
    const followingMonthDate = new Date(initialYear, initialMonth + 1, 1)
    const nextYear = nextMonthDate.getFullYear()
    const nextMonth = nextMonthDate.getMonth() + 1
    const followingYear = followingMonthDate.getFullYear()
    const followingMonth = followingMonthDate.getMonth() + 1

    mocks.memberApi.getMyInfo.mockResolvedValue({
      data: { id: 1, name: 'Tester', teamId: 5, hasProfilePhoto: false, profilePhotoVersion: 0 },
    })
    mocks.dutyApi.getTeam.mockResolvedValue({ dutyTypes: [] })
    mocks.dutyApi.updateDuty.mockResolvedValue(undefined)

    mocks.dutyApi.getCalendar.mockImplementation((year: number, month: number) => {
      if (year === nextYear && month === nextMonth) return firstTargetCalendar
      if (year === followingYear && month === followingMonth) return latestTargetCalendar
      return Promise.resolve(makeCalendarDays(year, month))
    })

    const mounted = await mountDutyView()
    const calendar = () => nodeByDataTest(mounted.root, 'duty-calendar-content')
    expect(calendar().props['data-calendar-month']).toBe(`${initialYear}-${initialMonth}`)
    triggerHost(nodeByDataTest(mounted.root, 'toggle-batch-edit'), 'onClick')
    await flush()

    triggerHost(nodeByDataTest(mounted.root, 'next-month'), 'onClick')
    await flush()
    expect(calendar().props['data-current-month']).toBe(`${nextYear}-${nextMonth}`)
    expect(calendar().props['data-calendar-month']).toBe(`${initialYear}-${initialMonth}`)
    expect(calendar().props['data-calendar-loaded']).toBe(false)
    triggerHost(nodeByDataTest(mounted.root, 'quick-duty-change'), 'onClick')
    expect(mocks.dutyApi.updateDuty).not.toHaveBeenCalled()

    triggerHost(nodeByDataTest(mounted.root, 'next-month'), 'onClick')
    await flush()
    expect(calendar().props['data-current-month']).toBe(`${followingYear}-${followingMonth}`)
    expect(calendar().props['data-calendar-month']).toBe(`${initialYear}-${initialMonth}`)

    resolveFirstTarget(makeCalendarDays(nextYear, nextMonth))
    await flush()
    expect(calendar().props['data-calendar-month']).toBe(`${initialYear}-${initialMonth}`)
    expect(calendar().props['data-month-loading']).toBe(true)

    resolveLatestTarget(makeCalendarDays(followingYear, followingMonth))
    await flush()
    expect(calendar().props['data-calendar-month']).toBe(`${followingYear}-${followingMonth}`)
    expect(calendar().props['data-calendar-loaded']).toBe(true)
    expect(calendar().props['data-month-loading']).toBe(false)
    triggerHost(nodeByDataTest(mounted.root, 'quick-duty-change'), 'onClick')
    await flush()
    expect(mocks.dutyApi.updateDuty).toHaveBeenCalledWith(1, followingYear, followingMonth, 1, null)
    closeMounted(mounted)
  })

  it('clamps a focused day when moving from a long month to February', async () => {
    const mounted = await mountDutyView()

    triggerHost(nodeByDataTest(mounted.root, 'open-year-month-picker'), 'onClick')
    await flush()
    triggerHost(nodeByDataTest(mounted.root, 'select-january'), 'onClick')
    await flush()

    triggerHost(nodeByDataTest(mounted.root, 'toggle-batch-edit'), 'onClick')
    await flush()
    triggerHost(nodeByDataTest(mounted.root, 'set-focused-day-31'), 'onClick')
    await flush()
    expect(nodeByDataTest(mounted.root, 'focused-day-state').children[0]?.text).toMatch(/-1-31$/)

    triggerHost(nodeByDataTest(mounted.root, 'next-month'), 'onClick')
    await flush()

    expect(nodeByDataTest(mounted.root, 'focused-day-state').children[0]?.text).toMatch(/-2-28$/)
    closeMounted(mounted)
  })
})


describe('DutyView schedule save outcomes', () => {
  it('informs the user when an identical schedule exists without claiming creation', async () => {
    mocks.scheduleApi.saveSchedule.mockResolvedValue({ id: 'existing-id', created: false })
    const mounted = await mountDutyView()
    const initialLoads = mocks.scheduleApi.getSchedules.mock.calls.length
    triggerHost(nodeByDataTest(mounted.root, 'create-schedule'), 'onClick')
    await flush()
    expect(mocks.scheduleApi.saveSchedule).toHaveBeenCalledWith(expect.objectContaining({ content: scheduleData.content }))
    expect(mocks.scheduleApi.getSchedules).toHaveBeenCalledTimes(initialLoads + 1)
    expect(mocks.toastInfo).toHaveBeenCalledWith('duty.schedule.messages.duplicate')
    expect(mocks.toastSuccess).not.toHaveBeenCalled()
    expect(mocks.showError).not.toHaveBeenCalled()
    closeMounted(mounted)
  })

  it.each([{ id: 'new-id', created: true }, { id: 'legacy-id' }])(
    'keeps success feedback for a new schedule or a legacy response %j', async result => {
      mocks.scheduleApi.saveSchedule.mockResolvedValue(result)
      const mounted = await mountDutyView()
      triggerHost(nodeByDataTest(mounted.root, 'create-schedule'), 'onClick')
      await flush()
      expect(mocks.toastSuccess).toHaveBeenCalledWith('duty.schedule.messages.created')
      expect(mocks.toastInfo).not.toHaveBeenCalled()
      closeMounted(mounted)
    },
  )

  it('does not interpret an update response as a duplicate creation', async () => {
    mocks.scheduleApi.saveSchedule.mockResolvedValue({ id: 'existing-id', created: false })
    const mounted = await mountDutyView()
    triggerHost(nodeByDataTest(mounted.root, 'edit-schedule'), 'onClick')
    await flush()
    expect(mocks.scheduleApi.saveSchedule).toHaveBeenCalledWith(expect.objectContaining({ id: 'existing-id' }))
    expect(mocks.toastInfo).not.toHaveBeenCalled()
    expect(mocks.showError).not.toHaveBeenCalled()
    closeMounted(mounted)
  })

  it('still reports an API failure instead of a duplicate message', async () => {
    mocks.scheduleApi.saveSchedule.mockRejectedValue(new Error('network unavailable'))
    const mounted = await mountDutyView()
    triggerHost(nodeByDataTest(mounted.root, 'create-schedule'), 'onClick')
    await flush()
    expect(mocks.scheduleComplete).toHaveBeenCalledWith(false, 'duty.schedule.messages.createFailed')
    expect(mocks.showError).not.toHaveBeenCalled()
    expect(mocks.toastInfo).not.toHaveBeenCalled()
    expect(mocks.toastSuccess).not.toHaveBeenCalled()
    closeMounted(mounted)
  })

  it('tells the editor that a new schedule was saved so it can close', async () => {
    mocks.scheduleApi.saveSchedule.mockResolvedValue({ id: 'new-id', created: true })
    const mounted = await mountDutyView()
    triggerHost(nodeByDataTest(mounted.root, 'create-schedule'), 'onClick')
    await flush()
    expect(mocks.scheduleComplete).toHaveBeenCalledWith(true)
    closeMounted(mounted)
  })

  it.each([
    [409, 'duty.schedule.messages.versionConflict'],
    [500, 'duty.schedule.messages.updateFailed'],
  ])('hands an update failure (%s) to the editor to show inline', async (status, message) => {
    mocks.scheduleApi.saveSchedule.mockRejectedValue({ response: { status } })
    const mounted = await mountDutyView()
    triggerHost(nodeByDataTest(mounted.root, 'edit-schedule'), 'onClick')
    await flush()
    expect(mocks.scheduleComplete).toHaveBeenCalledWith(false, message)
    expect(mocks.showError).not.toHaveBeenCalled()
    closeMounted(mounted)
  })
})

describe('DutyView schedule save guards', () => {
  it('releases the editor when there is no member to create the schedule for', async () => {
    const mounted = await mountDutyView()
    mocks.route.params.id = 'not-a-member'
    await flush()
    triggerHost(nodeByDataTest(mounted.root, 'create-schedule'), 'onClick')
    await flush()
    expect(mocks.scheduleApi.saveSchedule).not.toHaveBeenCalled()
    expect(mocks.scheduleComplete).toHaveBeenCalledWith(false, 'duty.schedule.messages.createFailed')
    closeMounted(mounted)
  })

  it('releases the editor when the edited schedule has no id', async () => {
    const mounted = await mountDutyView()
    triggerHost(nodeByDataTest(mounted.root, 'edit-schedule-without-id'), 'onClick')
    await flush()
    expect(mocks.scheduleApi.saveSchedule).not.toHaveBeenCalled()
    expect(mocks.scheduleComplete).toHaveBeenCalledWith(false, 'duty.schedule.messages.updateFailed')
    closeMounted(mounted)
  })
})

describe('DutyView todo assignment', () => {
  it('keeps the todo in place when an edit changes its assignees', async () => {
    const today = new Date()
    const dueDate = `${today.getFullYear()}-${String(today.getMonth() + 1).padStart(2, '0')}-15`
    const todo = (id: string, title: string) => ({
      id, title, content: '', status: 'TODO', position: 0, dueDate,
      createdDate: '2026-11-01T00:00:00', completedDate: null, isOverdue: false,
      tags: [], assignees: [], isAssignedToMe: false, hasAttachments: false,
    })
    mocks.dutyApi.getCalendar.mockImplementation((y: number, m: number) => Promise.resolve(makeCalendarDays(y, m)))
    mocks.todoApi.getBoard.mockResolvedValue({ todo: [todo('todo-a', 'A'), todo('todo-b', 'B')], inProgress: [] })
    mocks.todoApi.updateTodo.mockResolvedValue({ ...todo('todo-b', 'B'), assignees: [{ id: 2, name: 'Friend' }] })
    const mounted = await mountDutyView()
    const titles = () => (JSON.parse(String(nodeByDataTest(mounted.root, 'duty-calendar-content').props['data-todos'])) as Array<Array<{ title: string }>>)
      .flat().map(item => item.title)
    expect(titles()).toEqual(['A', 'B'])

    triggerHost(nodeByDataTest(mounted.root, 'assign-todo-b'), 'onClick')
    await flush()
    expect(mocks.todoApi.updateTodo).toHaveBeenCalledWith('todo-b', expect.objectContaining({ assigneeIds: [2] }))
    expect(titles()).toEqual(['A', 'B'])
    closeMounted(mounted)
  })
})

describe('DutyView confirmations', () => {
  it('asks which D-Day to delete through the shared confirmation', async () => {
    mocks.ddayApi.getMyDDays.mockResolvedValue({ data: [makeDDay({ id: 7, title: '이전 제목' })] })
    mocks.confirmAction.mockResolvedValue(true)
    mocks.ddayApi.deleteDDay.mockResolvedValue({})
    const mounted = await mountDutyView()
    triggerHost(nodeByDataTest(mounted.root, 'dday-open-7'), 'onClick')
    await flush()
    triggerHost(nodeByDataTest(mounted.root, 'dday-delete'), 'onClick')
    await flush()

    expect(mocks.confirmAction).toHaveBeenCalledWith({
      title: 'duty.dday.messages.deleteTitle',
      message: 'duty.dday.messages.deleteConfirm',
      params: { title: '이전 제목' },
      confirmLabel: 'common.actions.delete',
      destructive: true,
    })
    expect(mocks.confirmDelete).not.toHaveBeenCalled()
    expect(mocks.ddayApi.deleteDDay).toHaveBeenCalledWith(7)
    closeMounted(mounted)
  })

  it('keeps the D-Day when the confirmation is cancelled', async () => {
    mocks.ddayApi.getMyDDays.mockResolvedValue({ data: [makeDDay({ id: 7 })] })
    mocks.confirmAction.mockResolvedValue(false)
    const mounted = await mountDutyView()
    triggerHost(nodeByDataTest(mounted.root, 'dday-open-7'), 'onClick')
    await flush()
    triggerHost(nodeByDataTest(mounted.root, 'dday-delete'), 'onClick')
    await flush()
    expect(mocks.ddayApi.deleteDDay).not.toHaveBeenCalled()
    closeMounted(mounted)
  })
})

describe('DutyView load states', () => {
  it('shows the shared error state with a retry when the view fails to load', async () => {
    const consoleError = vi.spyOn(console, 'error').mockImplementation(() => {})
    mocks.dutyApi.getDuties.mockRejectedValueOnce(new Error('duties unavailable'))
    const mounted = await mountDutyView()

    const alert = findHostNode(mounted.root, node => node.props.role === 'alert')
    expect(alert).not.toBeNull()
    expect(hostText(alert!)).toContain('duty.view.loadDutiesFailed')
    const retry = findHostNode(alert!, node => node.type === 'button')
    expect(retry).not.toBeNull()
    expect(hostText(retry!)).toContain('duty.view.retry')

    const requests = mocks.dutyApi.getDuties.mock.calls.length
    triggerHost(retry!, 'onClick')
    await flush()
    expect(mocks.dutyApi.getDuties).toHaveBeenCalledTimes(requests + 1)
    expect(findHostNode(mounted.root, node => node.props.role === 'alert')).toBeNull()
    consoleError.mockRestore()
    closeMounted(mounted)
  })
})

function apiFailure(status: number, code: string) {
  return new AxiosError('request failed', String(status), undefined, undefined, {
    status,
    data: { status, code },
  } as AxiosResponse)
}

function queryByDataTest(root: HostNode, value: string): HostNode | null {
  return findHostNode(root, candidate => candidate.props['data-test'] === value)
}

describe('DutyView calendar access denied', () => {
  let consoleError: ReturnType<typeof vi.spyOn>
  beforeEach(() => {
    mocks.route.params = reactive({ id: '2' })
    consoleError = vi.spyOn(console, 'error').mockImplementation(() => {})
  })
  afterEach(() => consoleError.mockRestore())

  it('explains a friends-only calendar without retry or private data and offers a friend request', async () => {
    mocks.memberApi.getMemberById.mockRejectedValue(apiFailure(403, 'member.visibility.friendsOnly'))
    const mounted = await mountDutyView()

    const denied = nodeByDataTest(mounted.root, 'calendar-access-denied')
    expect(hostText(denied)).toContain('apiErrors.member.visibility.friendsOnly')
    expect(hostText(mounted.root)).not.toContain('duty.view.retry')
    expect(hostText(mounted.root)).not.toContain('duty.view.loadDataFailed')
    expect(queryByDataTest(mounted.root, 'duty-calendar-content')).toBeNull()
    expect(queryByDataTest(mounted.root, 'calendar-member-name')).toBeNull()
    expect(mocks.dutyApi.getDuties).not.toHaveBeenCalled()
    expect(mocks.scheduleApi.getSchedules).not.toHaveBeenCalled()
    expect(mocks.ddayApi.getDDaysByMemberId).not.toHaveBeenCalled()
    expect(hostText(nodeByDataTest(mounted.root, 'calendar-friend-request'))).toContain('friendSearchModal.requestFriend')

    closeMounted(mounted)
  })

  it('sends one friend request for repeated taps and then shows it as pending', async () => {
    mocks.memberApi.getMemberById.mockRejectedValue(apiFailure(403, 'member.visibility.friendsOnly'))
    const request = deferred<unknown>()
    mocks.friendApi.sendFriendRequest.mockReturnValue(request.promise)
    const mounted = await mountDutyView()

    const button = nodeByDataTest(mounted.root, 'calendar-friend-request')
    triggerHost(button, 'onClick')
    triggerHost(button, 'onClick')
    await flush()
    expect(mocks.friendApi.sendFriendRequest).toHaveBeenCalledTimes(1)
    expect(mocks.friendApi.sendFriendRequest).toHaveBeenCalledWith(2)
    expect(nodeByDataTest(mounted.root, 'calendar-friend-request').props.disabled).toBe(true)

    request.resolve({})
    await flush()
    expect(queryByDataTest(mounted.root, 'calendar-friend-request')).toBeNull()
    expect(hostText(nodeByDataTest(mounted.root, 'calendar-friend-request-sent'))).toContain('friends.labels.sentRequestStatus')
    expect(mocks.showWarning).not.toHaveBeenCalled()

    closeMounted(mounted)
  })

  it('treats an already pending request as sent', async () => {
    mocks.memberApi.getMemberById.mockRejectedValue(apiFailure(403, 'member.visibility.friendsOnly'))
    mocks.friendApi.sendFriendRequest.mockRejectedValue(apiFailure(400, 'friend.request.alreadyRequested'))
    const mounted = await mountDutyView()

    triggerHost(nodeByDataTest(mounted.root, 'calendar-friend-request'), 'onClick')
    await flush()
    expect(queryByDataTest(mounted.root, 'calendar-friend-request-sent')).not.toBeNull()
    expect(mocks.showWarning).not.toHaveBeenCalled()

    closeMounted(mounted)
  })

  it('warns and allows another attempt when the friend request fails', async () => {
    mocks.memberApi.getMemberById.mockRejectedValue(apiFailure(403, 'member.visibility.friendsOnly'))
    mocks.friendApi.sendFriendRequest.mockRejectedValueOnce(new Error('network'))
    const mounted = await mountDutyView()

    triggerHost(nodeByDataTest(mounted.root, 'calendar-friend-request'), 'onClick')
    await flush()
    expect(mocks.showWarning).toHaveBeenCalledWith('friends.messages.friendRequestFailed')
    const button = nodeByDataTest(mounted.root, 'calendar-friend-request')
    expect(button.props.disabled).toBe(false)

    mocks.friendApi.sendFriendRequest.mockResolvedValueOnce({})
    triggerHost(button, 'onClick')
    await flush()
    expect(mocks.friendApi.sendFriendRequest).toHaveBeenCalledTimes(2)
    expect(queryByDataTest(mounted.root, 'calendar-friend-request-sent')).not.toBeNull()

    closeMounted(mounted)
  })

  it.each([
    ['generic forbidden', 'member.visibility.forbidden', true],
    ['friends-only code without a session', 'member.visibility.friendsOnly', false],
  ])('shows a generic denial without a friend request for %s', async (_label, code, loggedIn) => {
    mocks.authStore.isLoggedIn = loggedIn
    if (!loggedIn) mocks.authStore.user = null as unknown as typeof mocks.authStore.user
    mocks.memberApi.getMemberById.mockRejectedValue(apiFailure(403, code))
    const mounted = await mountDutyView()

    const denied = nodeByDataTest(mounted.root, 'calendar-access-denied')
    expect(hostText(denied)).toContain('apiErrors.member.visibility.forbidden')
    expect(hostText(denied)).not.toContain('apiErrors.member.visibility.friendsOnly')
    expect(findHostNode(denied, node => node.props.to === '/')).toBeTruthy()
    const login = findHostNode(denied, node => node.type === 'a' && hostText(node) === 'duty.view.loginToCheck')
    if (loggedIn) expect(login).toBeNull()
    else expect(login?.props.to).toEqual({ name: 'login', query: { redirect: '/duty/2' } })
    expect(queryByDataTest(mounted.root, 'calendar-friend-request')).toBeNull()
    expect(hostText(mounted.root)).not.toContain('duty.view.retry')

    closeMounted(mounted)
  })

  it('switches to the denial when the duty request is refused and drops the member name', async () => {
    mocks.dutyApi.getDuties.mockRejectedValue(apiFailure(403, 'member.visibility.friendsOnly'))
    const mounted = await mountDutyView()

    expect(hostText(nodeByDataTest(mounted.root, 'calendar-access-denied'))).toContain('apiErrors.member.visibility.friendsOnly')
    expect(hostText(mounted.root)).not.toContain('Member 2')
    expect(hostText(mounted.root)).not.toContain('duty.view.loadDutiesFailed')

    closeMounted(mounted)
  })
})

describe('DutyView teamless duty history', () => {
  const today = new Date()
  const year = today.getFullYear()
  const month = today.getMonth() + 1
  const history = [
    { year, month, day: 1, dutyTypeId: 7, dutyType: 'Day', dutyColor: '#123456', isOff: false, source: 'OVERRIDE' },
    { year, month, day: 2, dutyTypeId: null, dutyType: 'Former team off', dutyColor: '#abcdef', isOff: true, source: 'DEFAULT_OFF' },
  ]

  it('shows my past duties read-only after leaving the team', async () => {
    mocks.dutyApi.getCalendar.mockImplementation((y: number, m: number) => Promise.resolve(makeCalendarDays(y, m)))
    mocks.dutyApi.getDuties.mockResolvedValue(history)
    const mounted = await mountDutyView()

    const duties = JSON.parse(String(nodeByDataTest(mounted.root, 'duty-calendar-content').props['data-duties']))
      .filter(Boolean)
    expect(duties.map((duty: { dutyType: string }) => duty.dutyType)).toEqual(['Day', 'Former team off'])
    expect(nodeByDataTest(mounted.root, 'duty-loading').props['data-can-edit']).toBe(false)
    expect(mocks.dutyApi.getTeam).not.toHaveBeenCalled()

    closeMounted(mounted)
  })

  it('does not carry my past duties into another member\'s denied calendar', async () => {
    mocks.dutyApi.getCalendar.mockImplementation((y: number, m: number) => Promise.resolve(makeCalendarDays(y, m)))
    mocks.dutyApi.getDuties.mockResolvedValue(history)
    const mounted = await mountDutyView()
    expect(queryByDataTest(mounted.root, 'calendar-access-denied')).toBeNull()

    mocks.memberApi.getMemberById.mockRejectedValue(apiFailure(403, 'member.visibility.forbidden'))
    mocks.route.params.id = '2'
    await flush()

    expect(queryByDataTest(mounted.root, 'calendar-access-denied')).not.toBeNull()
    expect(queryByDataTest(mounted.root, 'duty-calendar-content')).toBeNull()
    expect(mocks.dutyApi.getDuties).toHaveBeenCalledTimes(1)

    closeMounted(mounted)
  })
})

describe('DutyView Excel upload', () => {
  it('rejects a file over the upload limit before sending it', async () => {
    mocks.memberApi.getMyInfo.mockResolvedValue({ data: { id: 1, name: 'Tester', teamId: 5 } })
    mocks.dutyApi.getTeam.mockResolvedValue({ dutyTypes: [], dutyBatchTemplate: { fileExtensions: ['.xlsx'] } })
    const tooLarge = { name: 'duty.xlsx', size: 10 * 1024 * 1024 - 64 * 1024 + 1 } as File
    mocks.swal.fire.mockResolvedValue({ value: tooLarge })
    const mounted = await mountDutyView()

    triggerHost(nodeByDataTest(mounted.root, 'show-excel-upload'), 'onClick')
    await flush()

    expect(mocks.swal.fire).toHaveBeenCalled()
    expect(mocks.dutyApi.uploadDutyBatch).not.toHaveBeenCalled()
    expect(mocks.showError).toHaveBeenCalledWith('attachmentValidation.tooLargeFile', 'duty.excelUpload.failureTitle')
    closeMounted(mounted)
  })
})

describe('DutyView preloaded own calendar', () => {
  const YEAR = 2026
  const MONTH = 12

  const duty = (dutyType: string, day = 1, month = MONTH) => ({
    year: YEAR, month, day, dutyTypeId: 1, dutyType, dutyColor: '#123456', isOff: false, source: 'OVERRIDE',
  })
  const schedule = (content: string, year = YEAR, month = MONTH) => [[{
    id: content, content, year, month, dayOfMonth: 1, startDateTime: `${year}-${month}-01T00:00`,
    endDateTime: `${year}-${month}-01T00:00`, totalDays: 1, daysFromStart: 1, tags: [], attachments: [],
  }]]
  const todo = (id: string, title: string) => ({
    id, title, content: '', status: 'TODO', position: 0, dueDate: `${YEAR}-${MONTH}-15`,
    createdDate: '2026-11-01T00:00:00', completedDate: null, isOverdue: false,
    tags: [], assignees: [], isAssignedToMe: false, hasAttachments: false,
  })
  const ownRequests = () => ({
    member: mocks.memberApi.getMyInfo.mock.calls.length,
    team: mocks.dutyApi.getTeam.mock.calls.length,
    friends: mocks.friendApi.getFriends.mock.calls.length,
    todos: mocks.todoApi.getBoard.mock.calls.length,
    dDays: mocks.ddayApi.getMyDDays.mock.calls.length,
    calendar: mocks.dutyApi.getCalendar.mock.calls.length,
    duties: mocks.dutyApi.getDuties.mock.calls.length,
    schedules: mocks.scheduleApi.getSchedules.mock.calls.length,
    holidays: mocks.dutyApi.getHolidays.mock.calls.length,
  })
  const once = { member: 1, team: 1, friends: 1, todos: 1, dDays: 1, calendar: 1, duties: 1, schedules: 1, holidays: 1 }

  const calendar = (root: HostNode) => nodeByDataTest(root, 'duty-calendar-content').props
  const dutyTypesBar = (root: HostNode) => nodeByDataTest(root, 'duty-loading').props
  const isLoading = (root: HostNode) => hostText(root).includes('duty.view.loading')
  const hasErrorState = (root: HostNode) => hostText(root).includes('Failed')

  /** Mounts without letting any response in, so only what the first render shows is there. */
  const open = () => mountHost(DutyView)
  const later = () => vi.advanceTimersByTime(5_000)

  async function openPreloaded() {
    await useMyCalendarStore().prefetch()
    later()
    vi.clearAllMocks()
    return open()
  }

  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date', 'setTimeout', 'clearTimeout'], now: new Date(YEAR, MONTH - 1, 15, 12) })
    installBrowserGlobals()
    mocks.memberApi.getMyInfo.mockResolvedValue({ data: { id: 1, name: 'Tester', teamId: 5 } })
    mocks.dutyApi.getTeam.mockResolvedValue({ dutyTypes: [{ id: 1, name: 'Day', color: '#123456' }] })
    mocks.dutyApi.getCalendar.mockImplementation((y: number, m: number) => Promise.resolve(makeCalendarDays(y, m)))
    mocks.dutyApi.getDuties.mockResolvedValue([duty('Day')])
    mocks.dutyApi.getHolidays.mockResolvedValue([[{ dateName: 'Holiday' }]])
    mocks.scheduleApi.getSchedules.mockResolvedValue(schedule('Dentist'))
    mocks.todoApi.getBoard.mockResolvedValue({ todo: [todo('todo-b', 'Buy milk')], inProgress: [] })
    mocks.ddayApi.getMyDDays.mockResolvedValue({ data: [makeDDay({ id: 3, title: 'Trip' })] })
    mocks.ddayApi.getDDaysByMemberId.mockResolvedValue({ data: [] })
    vi.spyOn(console, 'error').mockImplementation(() => {})
  })

  afterEach(() => {
    vi.mocked(console.error).mockRestore()
    vi.useRealTimers()
  })

  it('shows the whole calendar on the first render', async () => {
    localStorage.setItem('selectedDday_1', '3')

    const mounted = await openPreloaded()

    expect(isLoading(mounted.root)).toBe(false)
    expect(calendar(mounted.root)).toMatchObject({
      'data-calendar-month': `${YEAR}-${MONTH}`, 'data-day-count': 42, 'data-calendar-loaded': true, 'data-pinned': 'Trip',
    })
    expect(calendar(mounted.root)['data-duties']).toContain('Day')
    expect(calendar(mounted.root)['data-schedules']).toContain('Dentist')
    expect(calendar(mounted.root)['data-holidays']).toContain('Holiday')
    expect(calendar(mounted.root)['data-todos']).toContain('Buy milk')
    expect(dutyTypesBar(mounted.root)['data-can-edit']).toBe(true)
    expect(JSON.parse(String(dutyTypesBar(mounted.root)['data-counts']))).toMatchObject([{ name: 'Day', cnt: 1 }])
    expect(hostText(nodeByDataTest(mounted.root, 'calendar-member-name'))).toBe('Tester')
    expect(queryByDataTest(mounted.root, 'teamless-duty-guidance')).toBeNull()
    closeMounted(mounted)
  })

  it('joins a running preload instead of repeating its requests', async () => {
    const duties = deferred<unknown[]>()
    mocks.dutyApi.getDuties.mockReturnValueOnce(duties.promise)
    void useMyCalendarStore().prefetch()

    const mounted = open()
    await flush()
    expect(isLoading(mounted.root)).toBe(true)

    duties.resolve([duty('Night')])
    await flush()
    expect(isLoading(mounted.root)).toBe(false)
    expect(calendar(mounted.root)['data-duties']).toContain('Night')
    expect(ownRequests()).toEqual(once)
    closeMounted(mounted)
  })

  it('loads by itself when the joined preload fails', async () => {
    mocks.dutyApi.getHolidays.mockRejectedValueOnce(new Error('unavailable'))
    void useMyCalendarStore().prefetch()

    const mounted = open()
    await flush()
    await flush()

    expect(isLoading(mounted.root)).toBe(false)
    expect(calendar(mounted.root)['data-duties']).toContain('Day')
    closeMounted(mounted)
  })

  it('checks for changes when opened again, and leaves an unchanged calendar alone', async () => {
    const mounted = await openPreloaded()
    mocks.rendered.mockClear()

    await flush()

    // The days of a month never change.
    expect(ownRequests()).toEqual({ ...once, calendar: 0 })
    expect(mocks.rendered).not.toHaveBeenCalled()
    closeMounted(mounted)
  })

  it('does not ask again within five seconds', async () => {
    const first = await openPreloaded()
    await flush()
    closeMounted(first)
    vi.clearAllMocks()

    vi.advanceTimersByTime(4_999)
    const second = open()
    await flush()
    expect(isLoading(second.root)).toBe(false)
    expect(calendar(second.root)['data-duties']).toContain('Day')
    expect(mocks.dutyApi.getDuties).not.toHaveBeenCalled()
    closeMounted(second)

    vi.advanceTimersByTime(1)
    const third = open()
    expect(isLoading(third.root)).toBe(false)
    await flush()
    expect(mocks.dutyApi.getDuties).toHaveBeenCalledTimes(1)
    closeMounted(third)
  })

  it('updates only what changed, without a loading state', async () => {
    const duties = deferred<unknown[]>()
    const mounted = await openPreloaded()
    closeMounted(mounted)
    mocks.dutyApi.getDuties.mockReturnValueOnce(duties.promise)
    const reopened = open()
    await flush()
    const before = { ...calendar(reopened.root) }
    expect(before['data-month-loading']).toBe(false)
    expect(dutyTypesBar(reopened.root)['data-loading']).toBe(false)

    duties.resolve([duty('Night')])
    await flush()

    expect(calendar(reopened.root)['data-duties']).toContain('Night')
    expect({ ...calendar(reopened.root), 'data-duties': before['data-duties'] }).toEqual(before)
    closeMounted(reopened)
  })

  it('follows a changed team, D-Day and profile', async () => {
    localStorage.setItem('selectedDday_1', '3')
    await useMyCalendarStore().prefetch()
    later()
    mocks.memberApi.getMyInfo.mockResolvedValue({ data: { id: 1, name: 'Renamed', teamId: null } })
    mocks.ddayApi.getMyDDays.mockResolvedValue({ data: [makeDDay({ id: 3, title: 'Trip moved' })] })

    const mounted = open()
    expect(calendar(mounted.root)['data-pinned']).toBe('Trip')
    await flush()

    expect(calendar(mounted.root)['data-pinned']).toBe('Trip moved')
    expect(hostText(nodeByDataTest(mounted.root, 'calendar-member-name'))).toBe('Renamed')
    expect(dutyTypesBar(mounted.root)).toMatchObject({ 'data-can-edit': false, 'data-counts': '[]' })
    closeMounted(mounted)
  })

  it('keeps the calendar when the check fails, and checks again next time', async () => {
    await useMyCalendarStore().prefetch()
    later()
    const requests = [
      mocks.memberApi.getMyInfo, mocks.friendApi.getFriends, mocks.todoApi.getBoard, mocks.ddayApi.getMyDDays,
      mocks.dutyApi.getTeam, mocks.dutyApi.getDuties, mocks.dutyApi.getHolidays, mocks.scheduleApi.getSchedules,
    ]
    for (const request of requests) request.mockRejectedValueOnce(new Error('unavailable'))
    const mounted = open()
    const before = { ...calendar(mounted.root) }

    await flush()

    expect(hasErrorState(mounted.root)).toBe(false)
    expect(calendar(mounted.root)).toEqual(before)
    expect(dutyTypesBar(mounted.root)).toMatchObject({ 'data-can-edit': true, 'data-loading': false })
    expect(hostText(nodeByDataTest(mounted.root, 'calendar-member-name'))).toBe('Tester')

    closeMounted(mounted)
    vi.clearAllMocks()
    const reopened = open()
    expect(isLoading(reopened.root)).toBe(false)
    await flush()
    expect(mocks.dutyApi.getDuties).toHaveBeenCalledTimes(1)
    closeMounted(reopened)
  })

  it('never lets an older check overwrite an edit', async () => {
    const stale = {
      duties: deferred<unknown[]>(), schedules: deferred<unknown[]>(),
      todos: deferred<unknown>(), dDays: deferred<unknown>(),
    }
    await useMyCalendarStore().prefetch()
    later()
    mocks.dutyApi.getDuties.mockReturnValueOnce(stale.duties.promise)
    mocks.scheduleApi.getSchedules.mockReturnValueOnce(stale.schedules.promise)
    mocks.todoApi.getBoard.mockReturnValueOnce(stale.todos.promise)
    mocks.ddayApi.getMyDDays.mockReturnValueOnce(stale.dDays.promise)
    const update = deferred<void>()
    mocks.dutyApi.updateDuty.mockReturnValueOnce(update.promise)
    mocks.scheduleApi.saveSchedule.mockResolvedValue({ id: 'new' })
    mocks.todoApi.updateTodo.mockResolvedValue(todo('todo-b', 'Buy bread'))
    mocks.ddayApi.saveDDay.mockResolvedValue({ data: makeDDay({ id: 4, title: 'Exam' }) })
    const mounted = open()
    await flush()

    triggerHost(nodeByDataTest(mounted.root, 'toggle-batch-edit'), 'onClick')
    await flush()
    triggerHost(nodeByDataTest(mounted.root, 'quick-duty-change'), 'onClick')
    triggerHost(nodeByDataTest(mounted.root, 'toggle-batch-edit'), 'onClick')
    mocks.scheduleApi.getSchedules.mockResolvedValue(schedule('Dentist moved'))
    triggerHost(nodeByDataTest(mounted.root, 'create-schedule'), 'onClick')
    triggerHost(nodeByDataTest(mounted.root, 'assign-todo-b'), 'onClick')
    await flush()
    openAddModal(mounted.root)
    await flush()
    enterTitle(mounted.root, 'Exam')
    await flush()
    triggerHost(saveButton(mounted.root), 'onClick')
    await flush()

    stale.duties.resolve([duty('Day')])
    stale.schedules.resolve(schedule('Dentist'))
    stale.todos.resolve({ todo: [todo('todo-b', 'Buy milk')], inProgress: [] })
    stale.dDays.resolve({ data: [makeDDay({ id: 3, title: 'Trip' })] })
    await flush()

    expect(JSON.parse(String(calendar(mounted.root)['data-duties'])).find(Boolean)).toMatchObject({ dutyType: 'OFF' })
    expect(calendar(mounted.root)['data-schedules']).toContain('Dentist moved')
    expect(calendar(mounted.root)['data-todos']).toContain('Buy bread')
    expect(queryByDataTest(mounted.root, 'dday-open-4')).not.toBeNull()
    expect(dutyTypesBar(mounted.root)['data-loading']).toBe(false)
    closeMounted(mounted)
  })

  it('opens again with the edits made here', async () => {
    mocks.todoApi.updateTodo.mockResolvedValue(todo('todo-b', 'Buy bread'))
    mocks.dutyApi.updateDuty.mockResolvedValue(undefined)
    const mounted = await openPreloaded()
    await flush()
    triggerHost(nodeByDataTest(mounted.root, 'assign-todo-b'), 'onClick')
    mocks.dutyApi.getDuties.mockResolvedValue([duty('Night')])
    triggerHost(nodeByDataTest(mounted.root, 'change-calendar-duty'), 'onClick')
    await flush()
    closeMounted(mounted)

    const reopened = open()
    expect(isLoading(reopened.root)).toBe(false)
    expect(calendar(reopened.root)['data-todos']).toContain('Buy bread')
    expect(calendar(reopened.root)['data-duties']).toContain('Night')
    closeMounted(reopened)
  })

  it('does not keep a calendar whose edit was still being saved', async () => {
    const update = deferred<void>()
    mocks.dutyApi.updateDuty.mockReturnValueOnce(update.promise)
    const mounted = await openPreloaded()
    await flush()
    triggerHost(nodeByDataTest(mounted.root, 'change-calendar-duty'), 'onClick')
    closeMounted(mounted)
    expect(useMyCalendarStore().take()).toBeNull()

    // Another screen may preload again before the save is through.
    await useMyCalendarStore().prefetch()
    mocks.dutyApi.getDuties.mockResolvedValue([duty('Night')])
    update.resolve()
    await flush()

    const reopened = open()
    expect(isLoading(reopened.root)).toBe(false)
    expect(calendar(reopened.root)['data-duties']).toContain('Night')
    closeMounted(reopened)
  })

  it('does not keep a calendar whose reload after an edit is not through', async () => {
    const mounted = await openPreloaded()
    await flush()
    mocks.dutyApi.updateDuty.mockResolvedValue(undefined)
    mocks.dutyApi.getDuties.mockReturnValueOnce(new Promise(() => {}))
    triggerHost(nodeByDataTest(mounted.root, 'change-calendar-duty'), 'onClick')
    await flush()
    closeMounted(mounted)

    expect(useMyCalendarStore().take()).toBeNull()
  })

  it('never shows last month as the current one', async () => {
    await useMyCalendarStore().prefetch()
    vi.setSystemTime(new Date(YEAR + 1, 0, 1, 0, 1))

    const mounted = open()
    expect(queryByDataTest(mounted.root, 'duty-calendar-content')?.props['data-day-count'] ?? 0).toBe(0)
    await flush()

    expect(calendar(mounted.root)['data-calendar-month']).toBe(`${YEAR + 1}-1`)
    expect(mocks.dutyApi.getDuties).toHaveBeenLastCalledWith(1, YEAR + 1, 1)
    closeMounted(mounted)
  })

  it('opens at the current month after leaving from another one', async () => {
    const mounted = await openPreloaded()
    await flush()
    mocks.dutyApi.getDuties.mockResolvedValue([duty('Other month', 1, 11)])
    triggerHost(nodeByDataTest(mounted.root, 'prev-month'), 'onClick')
    await flush()
    expect(calendar(mounted.root)['data-calendar-month']).toBe(`${YEAR}-11`)
    closeMounted(mounted)
    mocks.dutyApi.getDuties.mockResolvedValue([duty('Day')])

    const reopened = open()
    await flush()
    expect(calendar(reopened.root)).toMatchObject({ 'data-calendar-month': `${YEAR}-${MONTH}`, 'data-month-loading': false })
    expect(calendar(reopened.root)['data-duties']).toContain('Day')
    closeMounted(reopened)
  })

  it('leaves another member\'s calendar as it was and keeps mine for the way back', async () => {
    const mounted = await openPreloaded()
    await flush()
    vi.clearAllMocks()
    const profile = deferred<unknown>()
    mocks.memberApi.getMemberById.mockReturnValueOnce(profile.promise)
    mocks.dutyApi.getDuties.mockResolvedValue([duty('Friend duty')])

    mocks.route.params.id = '2'
    await flush()
    expect(isLoading(mounted.root)).toBe(true)
    // A refused profile must stop the other requests from being sent.
    expect(mocks.dutyApi.getDuties).not.toHaveBeenCalled()
    profile.resolve({ data: { id: 2, name: 'Friend', teamId: null } })
    await flush()
    expect(calendar(mounted.root)['data-duties']).toContain('Friend duty')
    expect(mocks.dutyApi.canManage).toHaveBeenCalledWith(2)
    expect(mocks.memberApi.getMyInfo).not.toHaveBeenCalled()

    mocks.dutyApi.getDuties.mockReturnValue(new Promise(() => {}))
    mocks.route.params.id = '1'
    await nextTick()
    expect(isLoading(mounted.root)).toBe(false)
    expect(hostText(nodeByDataTest(mounted.root, 'calendar-member-name'))).toBe('Tester')
    expect(JSON.parse(String(calendar(mounted.root)['data-duties'])).find(Boolean)).toMatchObject({ dutyType: 'Day' })
    closeMounted(mounted)
  })

  it('opens from another month of another member without dimming', async () => {
    const mounted = await openPreloaded()
    await flush()
    mocks.memberApi.getMemberById.mockResolvedValue({ data: { id: 2, name: 'Friend', teamId: null } })
    mocks.route.params.id = '2'
    await flush()
    triggerHost(nodeByDataTest(mounted.root, 'prev-month'), 'onClick')
    await flush()
    expect(calendar(mounted.root)['data-calendar-month']).toBe(`${YEAR}-11`)
    vi.clearAllMocks()

    mocks.route.params.id = '1'
    await nextTick()

    expect(calendar(mounted.root)).toMatchObject({ 'data-calendar-month': `${YEAR}-${MONTH}`, 'data-month-loading': false })
    expect(calendar(mounted.root)['data-duties']).toContain('Day')
    await flush()
    // The own calendar was loaded less than five seconds ago.
    expect(mocks.dutyApi.getCalendar).not.toHaveBeenCalled()
    expect(mocks.dutyApi.getDuties).not.toHaveBeenCalled()
    closeMounted(mounted)
  })

  it('counts a month without duties by its own days', async () => {
    mocks.dutyApi.getTeam.mockResolvedValue({ dutyTypes: [{ id: null, name: 'OFF', color: '#ffffff' }] })
    mocks.dutyApi.getDuties.mockResolvedValue([])
    const mounted = await openPreloaded()
    await flush()
    expect(JSON.parse(String(dutyTypesBar(mounted.root)['data-counts']))).toMatchObject([{ cnt: 31 }])

    triggerHost(nodeByDataTest(mounted.root, 'prev-month'), 'onClick')
    await flush()

    expect(JSON.parse(String(dutyTypesBar(mounted.root)['data-counts']))).toMatchObject([{ cnt: 30 }])
    closeMounted(mounted)
  })

  it('highlights the notified date and checks for the change it is about', async () => {
    await useMyCalendarStore().prefetch()
    vi.clearAllMocks()
    sessionStorage.setItem('dutyHighlightDate', JSON.stringify({ year: YEAR, month: MONTH, day: 20 }))
    mocks.scheduleApi.getSchedules.mockResolvedValue(schedule('Just added'))

    const mounted = open()
    expect(isLoading(mounted.root)).toBe(false)
    await flush()

    expect(JSON.parse(String(calendar(mounted.root)['data-highlight-day']))).toEqual({ year: YEAR, month: MONTH, day: 20 })
    expect(calendar(mounted.root)['data-schedules']).toContain('Just added')
    expect(sessionStorage.getItem('dutyHighlightDate')).toBeNull()
    closeMounted(mounted)
  })

  it('opens a notified date in another month without showing this month first', async () => {
    await useMyCalendarStore().prefetch()
    sessionStorage.setItem('dutyHighlightDate', JSON.stringify({ year: YEAR, month: 11, day: 20 }))

    const mounted = open()
    expect(queryByDataTest(mounted.root, 'duty-calendar-content')?.props['data-day-count'] ?? 0).toBe(0)
    await flush()
    await flush()

    expect(calendar(mounted.root)['data-calendar-month']).toBe(`${YEAR}-11`)
    expect(JSON.parse(String(calendar(mounted.root)['data-highlight-day']))).toEqual({ year: YEAR, month: 11, day: 20 })
    closeMounted(mounted)
  })

  it.each([
    ['this month', MONTH],
    ['another month', 11],
  ])('opens a date in %s notified while another member\'s calendar is open', async (_label, month) => {
    mocks.memberApi.getMemberById.mockResolvedValue({ data: { id: 2, name: 'Friend', teamId: null } })
    mocks.route.params.id = '2'
    const mounted = await openPreloaded()
    await flush()

    sessionStorage.setItem('dutyHighlightDate', JSON.stringify({ year: YEAR, month, day: 20 }))
    mocks.route.params.id = '1'
    await flush()
    await flush()

    expect(calendar(mounted.root)['data-calendar-month']).toBe(`${YEAR}-${month}`)
    expect(JSON.parse(String(calendar(mounted.root)['data-highlight-day']))).toEqual({ year: YEAR, month, day: 20 })
    // A date left behind would open in the next calendar, whoever it belongs to.
    expect(sessionStorage.getItem('dutyHighlightDate')).toBeNull()
    closeMounted(mounted)
  })

  it('does not wait for the profile to request the rest without a preload', async () => {
    mocks.memberApi.getMyInfo.mockReturnValueOnce(new Promise(() => {}))
    mocks.dutyApi.getCalendar.mockReturnValueOnce(new Promise(() => {}))

    const mounted = open()
    await flush()

    expect(isLoading(mounted.root)).toBe(true)
    expect(ownRequests()).toEqual({ ...once, team: 0, schedules: 0, holidays: 0 })
    closeMounted(mounted)
  })
})
