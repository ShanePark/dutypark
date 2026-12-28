<script setup lang="ts">
import { ref, computed, onBeforeUnmount, onMounted, onUnmounted, watch, type Ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import Swal from 'sweetalert2'
import { AxiosError } from 'axios'
import { Loader2 } from '@lucide/vue'
import { useSwal } from '@/composables/useSwal'
import { useNavigateBack } from '@/composables/useNavigateBack'
import { extractApiError, resolveApiCodeMessage, resolveApiErrorMessage } from '@/utils/resolveApiError'
import { buildDutyTypeCounts } from '@/utils/dutyTypeCounts'
import { isOwnedCalendarSchedule } from '@/utils/schedulePermissions'
import { buildLoginRoute } from '@/utils/redirect'

import DayDetailModal from '@/components/duty/DayDetailModal.vue'
import TodoDetailModal from '@/components/duty/TodoDetailModal.vue'
import DDayModal from '@/components/duty/DDayModal.vue'
import DDayDetailModal from '@/components/duty/DDayDetailModal.vue'
import SearchResultModal from '@/components/duty/SearchResultModal.vue'
import OtherDutiesModal from '@/components/duty/OtherDutiesModal.vue'
import DutyHeaderControls from '@/components/duty/DutyHeaderControls.vue'
import DutyTypesBar from '@/components/duty/DutyTypesBar.vue'
import DutyCalendarContent from '@/components/duty/DutyCalendarContent.vue'
import DDayList from '@/components/duty/DDayList.vue'
import YearMonthPicker from '@/components/common/YearMonthPicker.vue'
import ReportModal from '@/components/common/ReportModal.vue'
import LoadingState from '@/components/common/LoadingState.vue'
import ErrorState from '@/components/common/ErrorState.vue'

import { todoApi } from '@/api/todo'
import { dutyApi } from '@/api/duty'
import { ddayApi, memberApi, friendApi } from '@/api/member'
import { scheduleApi, type ScheduleDto } from '@/api/schedule'
import { reportApi } from '@/api/report'
import { blockApi } from '@/api/block'
import { validateFile } from '@/api/attachment'
import type { ReportSubmission, ReportTarget } from '@/types/report'
import type { DutyCalendarDay, TeamDto, DDaySaveDto, HolidayDto, TaggableFriend, Todo as TodoDto, TodoStatus } from '@/types'
import { compareDDays } from '@/utils/ddaySort'
import type { LocalTodo, DutyType, Schedule, LocalDDay, CalendarDay, OtherDuty, DutyTypeWithCount, DutyDay, TodoDueItem } from './dutyViewTypes'

import { useAuthStore } from '@/stores/auth'
import { useContentFilterStore } from '@/stores/contentFilter'
import { useMyCalendarStore, type MyCalendarSnapshot } from '@/stores/myCalendar'

const route = useRoute()
const router = useRouter()
const authStore = useAuthStore()
const { showError, showWarning, confirmAction, toastSuccess, toastInfo } = useSwal()
const contentFilterStore = useContentFilterStore()
const myCalendarStore = useMyCalendarStore()
const { goBack } = useNavigateBack()
const { t } = useI18n()

const today = new Date()
const currentYear = ref(today.getFullYear())
const currentMonth = ref(today.getMonth() + 1)
const isMonthLoading = ref(false)
const memberName = ref('')
const memberHasProfilePhoto = ref(false)
const memberProfilePhotoVersion = ref(0)
const memberId = computed(() => {
  return parseInt(route.params.id as string)
})
let calendarContextRevision = 0
let memberContextRevision = 0

function calendarRequestContext() {
  const revision = calendarContextRevision
  return {
    memberId: memberId.value, year: currentYear.value, month: currentMonth.value,
    // A return to the same month is still a new context for pending responses.
    isCurrent: () => revision === calendarContextRevision,
  }
}

function memberRequestContext() {
  const revision = memberContextRevision
  return { memberId: memberId.value, isCurrent: () => revision === memberContextRevision }
}

/** Leaves an unchanged value alone, so a check that finds nothing new does not render again. */
function assignIfChanged<T>(target: Ref<T>, next: T) {
  if (JSON.stringify(target.value) !== JSON.stringify(next)) target.value = next
}

const MY_CALENDAR_PARTS = [
  'member', 'team', 'friends', 'todos', 'dDays', 'days', 'duties', 'schedules', 'holidays',
] as const
type MyCalendarPart = (typeof MY_CALENDAR_PARTS)[number]

/** The own calendar while it is open. What it shows goes back to the store when it closes. */
let myCalendar: { openedUnder: number; pendingEdits: number; needsCheck: boolean } | null = null
/** When each part that is shown was requested. A part that is missing or being reloaded has no entry. */
const loadedAt = new Map<MyCalendarPart, number>()
/** The days of a month stay as new as anything loaded beside them. */
const DAYS_NEVER_CHANGE = Infinity

const teamId = ref<number | null>(null)

const isMyCalendar = computed(() => {
  const loggedInUserId = authStore.user?.id
  return loggedInUserId !== undefined && loggedInUserId === memberId.value
})
const loggedInMemberId = computed(() => authStore.user?.id ?? null)
const amIManager = ref(false)
const isLoggedIn = computed(() => authStore.isLoggedIn)

const canEdit = computed(() => isMyCalendar.value || amIManager.value)
const canEditMyCalendar = computed(() => canEdit.value && isMyCalendar.value)
// Duty entries need a team's duty types; teamless members can still manage schedules and D-Days.
const canEditDuty = computed(() => canEdit.value && (!isMyCalendar.value || teamId.value !== null))
const canEditMyDutyCalendar = computed(() => canEditDuty.value && isMyCalendar.value)

const canSearch = canEdit

const isLoading = ref(false)
const isLoadingDuties = ref(false)
const loadError = ref<string | null>(null)
// A refused calendar is a final answer, not a failed load: it gets no retry and keeps no data.
const accessDenied = ref<'friendsOnly' | 'forbidden' | null>(null)
const friendRequestState = ref<'idle' | 'sending' | 'sent'>('idle')

const batchEditMode = ref(false)
const focusedDay = ref<number | null>(null)  // Focused day for quick duty input (1~lastDay)
const searchQuery = ref('')

const lastDayInMonth = computed(() => new Date(currentYear.value, currentMonth.value, 0).getDate())

const isDayDetailModalOpen = ref(false)
const isTodoDetailModalOpen = ref(false)
const isDDayModalOpen = ref(false)
const isDDayDetailModalOpen = ref(false)
const isDDayEditFromDetail = ref(false)
const isSavingDDay = ref(false)
// A failed D-Day save is shown inline in the modal, which keeps the user's input.
const ddaySaveError = ref<string | null>(null)
const isSearchResultModalOpen = ref(false)
const isOtherDutiesModalOpen = ref(false)

// The day to highlight after a search or a notification leads here.
const searchDay = ref<{ year: number; month: number; day: number } | null>(null)
const isYearMonthPickerOpen = ref(false)

function handleYearMonthSelect(year: number, month: number) {
  searchDay.value = null
  currentYear.value = year
  currentMonth.value = month
  isYearMonthPickerOpen.value = false
}

const selectedDay = ref<CalendarDay | null>(null)
const selectedTodo = ref<LocalTodo | null>(null)
const selectedDDay = ref<LocalDDay | null>(null)
const pinnedDDay = ref<LocalDDay | null>(null)

const todos = ref<LocalTodo[]>([])
const pendingTodoStatusIds = ref<Set<string>>(new Set())

const todosDueByDays = computed(() => {
  if (!isMyCalendar.value || !calendarDays.value.length) return []

  const todoMap = new Map<string, TodoDueItem[]>()
  todos.value.forEach((todo) => {
    if (!todo.dueDate) return

    const key = todo.dueDate
    if (!todoMap.has(key)) {
      todoMap.set(key, [])
    }
    todoMap.get(key)!.push({
      id: todo.id,
      title: todo.title,
      status: todo.status,
    })
  })

  return calendarDays.value.map((day) => {
    const key = `${day.year}-${String(day.month).padStart(2, '0')}-${String(day.day).padStart(2, '0')}`
    return todoMap.get(key) || []
  })
})

function handleTodoBubbleClick(todo: LocalTodo | { id: string }) {
  const fullTodo = todos.value.find(t => t.id === todo.id)
  if (fullTodo) {
    openTodoDetail(fullTodo)
  }
}

function mapToLocalTodo(apiTodo: MyCalendarSnapshot['todos'][number]): LocalTodo {
  return {
    id: apiTodo.id,
    title: apiTodo.title,
    content: apiTodo.content,
    position: apiTodo.position,
    status: apiTodo.status,
    createdDate: apiTodo.createdDate,
    completedDate: apiTodo.completedDate,
    dueDate: apiTodo.dueDate,
    isOverdue: apiTodo.isOverdue,
    isTagged: apiTodo.isTagged,
    owner: apiTodo.owner,
    taggedByMember: apiTodo.taggedByMember ?? null,
    tags: apiTodo.tags,
    assignees: apiTodo.assignees ?? [],
    isAssignedToMe: apiTodo.isAssignedToMe ?? false,
    hasAttachments: apiTodo.hasAttachments ?? false,
    attachments: [],
  }
}

function applyTodoUpdate(apiTodo: TodoDto) {
  todoLoadSequence++
  const localTodo = mapToLocalTodo(apiTodo)
  const index = todos.value.findIndex((t) => t.id === apiTodo.id)

  if (apiTodo.status === 'DONE') {
    if (index >= 0) todos.value.splice(index, 1)
  } else if (index >= 0) {
    // Replace in place so an edit or assignee change keeps the list order.
    todos.value.splice(index, 1, localTodo)
  } else {
    todos.value.unshift(localTodo)
  }

  if (selectedTodo.value?.id === apiTodo.id) {
    selectedTodo.value = localTodo
  }
}

function mapToLocalDDay(apiDDay: MyCalendarSnapshot['dDays'][number]): LocalDDay {
  const dDayText = apiDDay.calc === 0 ? 'D-Day' : apiDDay.calc < 0 ? `D+${Math.abs(apiDDay.calc)}` : `D-${apiDDay.calc}`
  return {
    id: apiDDay.id,
    title: apiDDay.title,
    date: apiDDay.date,
    isPrivate: apiDDay.isPrivate,
    calc: apiDDay.calc,
    dDayText,
  }
}

// Also bumped by an edit, so a response requested before it is dropped.
let todoLoadSequence = 0

async function loadTodos() {
  if (!isMyCalendar.value) return
  const context = memberRequestContext()
  const sequence = ++todoLoadSequence
  const isCurrent = () => context.isCurrent() && sequence === todoLoadSequence
  const requestedAt = Date.now()

  try {
    const board = await todoApi.getBoard()
    if (!isCurrent()) return
    assignIfChanged(todos, [...board.todo, ...board.inProgress].map(mapToLocalTodo))
    loadedAt.set('todos', requestedAt)
  } catch (error) {
    if (!isCurrent()) return
    console.error('Failed to load todos:', error)
  }
}

function sortDDays() {
  dDays.value.sort(compareDDays)
}

// Also bumped by an edit, so a response requested before it is dropped.
let dDayLoadSequence = 0

async function loadDDays() {
  const context = memberRequestContext()
  const sequence = ++dDayLoadSequence
  const isCurrent = () => context.isCurrent() && sequence === dDayLoadSequence
  const requestedAt = Date.now()
  isLoadingDDays.value = true
  try {
    let apiDDays: MyCalendarSnapshot['dDays']
    if (isMyCalendar.value) {
      apiDDays = (await ddayApi.getMyDDays()).data
    } else {
      apiDDays = (await ddayApi.getDDaysByMemberId(context.memberId)).data
    }
    if (!isCurrent()) return
    assignIfChanged(dDays, apiDDays.map(mapToLocalDDay).sort(compareDDays))
    loadedAt.set('dDays', requestedAt)
  } catch (error) {
    if (!isCurrent()) return
    console.error('Failed to load D-Days:', error)
  } finally {
    if (context.isCurrent()) isLoadingDDays.value = false
  }
}

function mapToSchedule(dto: ScheduleDto): Schedule {
  const taggedByMember = dto.isTagged && dto.taggedByMember?.id != null
    ? {
      id: dto.taggedByMember.id,
      name: dto.taggedByMember.name,
      hasProfilePhoto: dto.taggedByMember.hasProfilePhoto ?? false,
      profilePhotoVersion: dto.taggedByMember.profilePhotoVersion ?? 0,
    }
    : undefined

  return {
    id: dto.id,
    ownerMemberId: dto.ownerMemberId,
    canEdit: dto.canEdit,
    canReport: dto.canReport,
    canBlockWithReport: dto.canBlockWithReport,
    version: dto.version,
    createdBy: dto.createdBy,
    lastEditedBy: dto.lastEditedBy,
    lastEditedAt: dto.lastEditedAt,
    content: dto.content,
    contentWithoutTime: dto.content, // API doesn't provide this separately
    description: dto.description,
    startDateTime: dto.startDateTime,
    endDateTime: dto.endDateTime,
    visibility: dto.visibility || 'FRIENDS',
    isMine: isOwnedCalendarSchedule(isMyCalendar.value, dto.isTagged),
    isTagged: dto.isTagged,
    owner: dto.owner,
    taggedBy: taggedByMember?.name ?? (dto.isTagged ? dto.owner : undefined),
    taggedByMember,
    attachments: dto.attachments.map((a) => ({
      id: a.id,
      originalFilename: a.originalFilename,
      contentType: a.contentType,
      size: a.size,
      thumbnailUrl: a.thumbnailUrl ?? undefined,
      hasThumbnail: a.hasThumbnail,
    })),
    tags: dto.tags.flatMap((tag) => tag.id == null ? [] : [{
      id: tag.id,
      name: tag.name,
      hasProfilePhoto: tag.hasProfilePhoto ?? false,
      profilePhotoVersion: tag.profilePhotoVersion ?? 0,
    }]),
    daysFromStart: dto.daysFromStart,
    totalDays: dto.totalDays,
  }
}

const isLoadingSchedules = ref(false)
let scheduleLoadSequence = 0

// As received, for the snapshot.
let scheduleResponse: ScheduleDto[][] = []

function showSchedules(response: ScheduleDto[][]) {
  const schedulesMap = new Map<string, Schedule[]>()

  response.forEach((daySchedules) => {
    daySchedules.forEach((dto) => {
      const key = `${dto.year}-${dto.month}-${dto.dayOfMonth}`
      if (!schedulesMap.has(key)) {
        schedulesMap.set(key, [])
      }
      schedulesMap.get(key)!.push(mapToSchedule(dto))
    })
  })

  scheduleResponse = response
  assignIfChanged(schedulesByDays, calendarDays.value.map((day) => {
    const key = `${day.year}-${day.month}-${day.day}`
    return schedulesMap.get(key) || []
  }))
}

async function loadSchedules({ inBackground = false } = {}) {
  if (!memberId.value) return
  const context = calendarRequestContext()
  const sequence = ++scheduleLoadSequence
  const isCurrent = () => context.isCurrent() && sequence === scheduleLoadSequence
  const requestedAt = Date.now()
  if (!inBackground) loadedAt.delete('schedules')

  isLoadingSchedules.value = true
  try {
    const response = await scheduleApi.getSchedules(
      context.memberId,
      context.year,
      context.month
    )
    if (!isCurrent()) return
    showSchedules(response)
    loadedAt.set('schedules', requestedAt)
  } catch (error) {
    if (!isCurrent()) return
    console.error('Failed to load schedules:', error)
  } finally {
    if (isCurrent()) isLoadingSchedules.value = false
  }
}

async function loadHolidays({ inBackground = false } = {}) {
  const context = calendarRequestContext()
  const requestedAt = Date.now()
  try {
    const holidays = await dutyApi.getHolidays(
      context.year,
      context.month
    )
    if (!context.isCurrent()) return
    assignIfChanged(holidaysByDays, holidays)
    loadedAt.set('holidays', requestedAt)
  } catch (error) {
    if (!context.isCurrent()) return
    console.error('Failed to load holidays:', error)
    if (!inBackground) holidaysByDays.value = []
  }
}

const team = ref<TeamDto | null>(null)
const dutyTypes = ref<DutyType[]>([])
const teamHasDutyBatchTemplate = computed(() => !!team.value?.dutyBatchTemplate)

const rawDuties = ref<DutyCalendarDay[]>([])
const countedDuties = ref({
  year: currentYear.value,
  month: currentMonth.value,
  duties: rawDuties.value,
})

// Keep the last loaded month's counts while its replacement is in flight.
const dutyTypesWithCount = computed<DutyTypeWithCount[]>(() => {
  return buildDutyTypeCounts(
    dutyTypes.value,
    countedDuties.value.duties,
    countedDuties.value.year,
    countedDuties.value.month,
  )
})

const dDays = ref<LocalDDay[]>([])
const isLoadingDDays = ref(false)

const friends = ref<TaggableFriend[]>([])
const isLoadingFriends = ref(false)

const selectedFriendIds = ref<number[]>([])
const showMyDuties = ref(false)
const otherDutyCount = computed(() => selectedFriendIds.value.length + (showMyDuties.value ? 1 : 0))
const isOtherDutyActive = computed(() => otherDutyCount.value > 0)

const otherDuties = ref<OtherDuty[]>([])

const schedulesByDays = ref<Schedule[][]>([])

const holidaysByDays = ref<HolidayDto[][]>([])

const rawCalendarDays = ref<Array<{ year: number; month: number; day: number }>>([])
const calendarDataYear = ref(currentYear.value)
const calendarDataMonth = ref(currentMonth.value)
const isCalendarMonthLoaded = computed(() =>
  !isMonthLoading.value &&
  calendarDataYear.value === currentYear.value &&
  calendarDataMonth.value === currentMonth.value &&
  rawCalendarDays.value.length > 0,
)

const searchResults = ref<any[]>([])
const emptySearchPageInfo = () => ({
  pageNumber: 0,
  pageSize: 10,
  totalPages: 0,
  totalElements: 0,
})
const searchPageInfo = ref(emptySearchPageInfo())
// Bumped when the search closes, so an answer to a search from before then is dropped.
let searchGeneration = 0

async function loadCalendar(): Promise<boolean> {
  const context = calendarRequestContext()
  const { year, month } = context
  try {
    const days = await dutyApi.getCalendar(year, month)
    if (!context.isCurrent()) return false

    if (calendarDataYear.value !== year || calendarDataMonth.value !== month) {
      // Daily arrays belong to the displayed grid until its replacement arrives.
      schedulesByDays.value = []
      rawDuties.value = []
      holidaysByDays.value = []
      otherDuties.value = []
    }
    rawCalendarDays.value = days
    calendarDataYear.value = year
    calendarDataMonth.value = month
    loadedAt.set('days', DAYS_NEVER_CHANGE)
    return true
  } catch (error) {
    if (!context.isCurrent()) return false
    console.error('Failed to load calendar:', error)
    return false
  }
}

const calendarDays = computed(() => {
  const today = new Date()

  return rawCalendarDays.value.map((raw) => {
    const isCurrentMonth = raw.year === calendarDataYear.value && raw.month === calendarDataMonth.value
    const isToday =
      raw.day === today.getDate() &&
      raw.month === today.getMonth() + 1 &&
      raw.year === today.getFullYear()

    return {
      year: raw.year,
      month: raw.month,
      day: raw.day,
      isCurrentMonth,
      isPrev: raw.month < calendarDataMonth.value || (raw.month === 12 && calendarDataMonth.value === 1),
      isNext: raw.month > calendarDataMonth.value || (raw.month === 1 && calendarDataMonth.value === 12),
      isToday,
    } as CalendarDay
  })
})

const duties = computed<Array<DutyDay | null>>(() => {
  return calendarDays.value.map((day) => {
    const duty = rawDuties.value.find(
      (d) => d.year === day.year && d.month === day.month && d.day === day.day
    )
    if (!duty) return null

    return {
      dutyType: duty.dutyType || 'OFF',
      dutyAbbreviation: duty.dutyAbbreviation,
      dutyColor: duty.dutyColor || 'var(--dp-duty-fallback)',
      dutyTypeId: duty.dutyTypeId,
      source: duty.source,
    }
  })
})

const selectedDayDuty = computed<DutyDay | undefined>(() => {
  const day = selectedDay.value
  if (!day) return undefined

  const dayIndex = calendarDays.value.findIndex(
    (calendarDay) =>
      calendarDay.year === day.year &&
      calendarDay.month === day.month &&
      calendarDay.day === day.day
  )

  if (dayIndex === -1) return undefined
  return duties.value[dayIndex] ?? undefined
})

const selectedDaySchedules = computed(() => {
  const day = selectedDay.value
  if (!day) return []

  const dayIndex = calendarDays.value.findIndex(
    (calendarDay) =>
      calendarDay.year === day.year &&
      calendarDay.month === day.month &&
      calendarDay.day === day.day
  )

  if (dayIndex === -1) return []
  return schedulesByDays.value[dayIndex] ?? []
})

const focusedDayDuty = computed(() => {
  if (!focusedDay.value) return null
  const dayIndex = calendarDays.value.findIndex(d => d.day === focusedDay.value && d.isCurrentMonth)
  if (dayIndex === -1) return null
  return duties.value[dayIndex]
})
const focusedDayDutyType = computed(() => focusedDayDuty.value?.dutyType ?? null)

function getDutyColorForDay(day: CalendarDay): string | null {
  const idx = calendarDays.value.findIndex(
    (d) => d.year === day.year && d.month === day.month && d.day === day.day
  )
  return duties.value[idx]?.dutyColor ?? null
}

function showTeam(next: TeamDto | null) {
  assignIfChanged(team, next)
  assignIfChanged(dutyTypes, (next?.dutyTypes ?? []).filter((dt) => !dt.hidden).map((dt) => ({
    id: dt.id,
    name: dt.name,
    color: dt.color,
    abbreviation: dt.abbreviation,
    shortName: dt.shortName,
  })))
}

async function loadTeam() {
  const context = memberRequestContext()
  const requestedTeamId = teamId.value
  const requestedAt = Date.now()

  try {
    const loadedTeam = requestedTeamId ? await dutyApi.getTeam(requestedTeamId) : null
    if (!context.isCurrent() || requestedTeamId !== teamId.value) return
    showTeam(loadedTeam)
    loadedAt.set('team', requestedAt)
  } catch (error) {
    if (!context.isCurrent()) return
    console.error('Failed to load team:', error)
  }
}

function denyCalendarAccess(error: unknown): boolean {
  if (isMyCalendar.value || !(error instanceof AxiosError) || error.response?.status !== 403) return false
  // Only a signed-in viewer can act on a friends-only answer; every other refusal stays generic.
  const friendsOnly = isLoggedIn.value && extractApiError(error)?.code === 'member.visibility.friendsOnly'
  accessDenied.value = friendsOnly ? 'friendsOnly' : 'forbidden'
  loadError.value = null
  clearDeniedCalendar()
  return true
}

// Requests running beside the refused one may still answer, so this also runs after they settle.
function clearDeniedCalendar() {
  memberName.value = ''
  memberHasProfilePhoto.value = false
  memberProfilePhotoVersion.value = 0
  teamId.value = null
  team.value = null
  dutyTypes.value = []
  rawDuties.value = []
  countedDuties.value = { year: currentYear.value, month: currentMonth.value, duties: rawDuties.value }
  schedulesByDays.value = []
  otherDuties.value = []
  todos.value = []
  dDays.value = []
  pinnedDDay.value = null
  amIManager.value = false
}

async function sendCalendarFriendRequest() {
  if (accessDenied.value !== 'friendsOnly' || friendRequestState.value !== 'idle') return
  const context = memberRequestContext()
  friendRequestState.value = 'sending'
  try {
    await friendApi.sendFriendRequest(context.memberId)
    if (context.isCurrent()) friendRequestState.value = 'sent'
  } catch (error) {
    if (!context.isCurrent()) return
    if (extractApiError(error)?.code === 'friend.request.alreadyRequested') {
      friendRequestState.value = 'sent'
      return
    }
    console.error('Failed to send friend request:', error)
    friendRequestState.value = 'idle'
    showWarning(resolveApiErrorMessage(error, { fallbackKey: 'friends.messages.friendRequestFailed' }))
  }
}

function showDuties(next: DutyCalendarDay[]) {
  assignIfChanged(rawDuties, next)
  // The counts share the array with the grid, so an edit in place reaches both.
  if (countedDuties.value.duties !== rawDuties.value) {
    countedDuties.value = { year: currentYear.value, month: currentMonth.value, duties: rawDuties.value }
  }
}

let dutyLoadSequence = 0
async function loadDuties({ inBackground = false } = {}) {
  if (!memberId.value) return
  const context = calendarRequestContext()
  const sequence = ++dutyLoadSequence
  const isCurrent = () => context.isCurrent() && sequence === dutyLoadSequence
  const requestedAt = Date.now()

  if (!inBackground) {
    loadedAt.delete('duties')
    isLoadingDuties.value = true
  }
  try {
    const duties = await dutyApi.getDuties(
      context.memberId,
      context.year,
      context.month
    )
    if (!isCurrent()) return
    showDuties(duties)
    loadedAt.set('duties', requestedAt)
    loadError.value = null
  } catch (error) {
    if (!isCurrent()) return
    console.error('Failed to load duties:', error)
    if (denyCalendarAccess(error) || inBackground) return
    loadError.value = t('duty.view.loadDutiesFailed')
  } finally {
    if (isCurrent()) isLoadingDuties.value = false
  }
}

async function checkCanManage() {
  amIManager.value = false
  if (!authStore.user?.id || !memberId.value) return

  const context = memberRequestContext()

  try {
    const canManage = await dutyApi.canManage(context.memberId)
    if (context.isCurrent()) {
      amIManager.value = canManage
    }
  } catch (error) {
    if (!context.isCurrent()) return
    console.error('Failed to check management permission:', error)
  }
}

function showMember(member: MyCalendarSnapshot['member']) {
  memberName.value = member.name
  teamId.value = member.teamId
  memberHasProfilePhoto.value = member.hasProfilePhoto ?? false
  memberProfilePhotoVersion.value = member.profilePhotoVersion ?? 0
}

async function loadMemberInfo({ inBackground = false } = {}) {
  const context = memberRequestContext()
  const requestedAt = Date.now()
  try {
    const response = isMyCalendar.value
      ? await memberApi.getMyInfo()
      : await memberApi.getMemberById(context.memberId)
    if (!context.isCurrent()) return
    showMember(response.data)
    loadedAt.set('member', requestedAt)
  } catch (error) {
    if (!context.isCurrent()) return
    console.error('Failed to load member info:', error)
    if (denyCalendarAccess(error)) return
    if (isMyCalendar.value && authStore.user && !inBackground) {
      showMember({ name: authStore.user.name, teamId: authStore.user.teamId })
    }
  }
}

function restorePinnedDDay() {
  const storedDDay = localStorage.getItem(`selectedDday_${memberId.value}`)
  if (storedDDay) {
    const id = parseInt(storedDDay)
    pinnedDDay.value = dDays.value.find((d) => d.id === id) || null
  }
}

/** In the background, what is shown stays until a response differs, also when a request fails. */
async function loadMyCalendar({ inBackground = false } = {}) {
  const context = memberRequestContext()

  async function loadMonth() {
    // The per-day arrays, such as holidays, line up with the calendar days by index.
    if (!inBackground) await loadCalendar()
    if (context.isCurrent()) await Promise.all([loadSchedules({ inBackground }), loadHolidays({ inBackground })])
  }

  async function loadMemberAndTeam() {
    await loadMemberInfo({ inBackground })
    if (context.isCurrent()) await loadTeam()
  }

  await Promise.all([
    loadMonth(),
    loadMemberAndTeam(),
    loadDuties({ inBackground }),
    loadTodos(),
    loadDDays(),
    loadFriends(),
  ])
  if (context.isCurrent()) restorePinnedDDay()
}

/** Shows the preloaded own calendar, if there is one. Returns whether it did. */
function showPreloadedCalendar(): boolean {
  if (!isMyCalendar.value) return false
  const highlight = JSON.parse(sessionStorage.getItem('dutyHighlightDate') ?? 'null')
  // This month would only flash by on the way to the notified one.
  if (highlight && (highlight.year !== currentYear.value || highlight.month !== currentMonth.value)) return false

  const openedUnder = myCalendarStore.session()
  const snapshot = myCalendarStore.take()
  if (!snapshot) return false

  // A notification is about a change that a recent snapshot can still lack.
  myCalendar = { openedUnder, pendingEdits: 0, needsCheck: !!highlight || !myCalendarStore.isFresh(snapshot) }
  showMember(snapshot.member)
  showTeam(snapshot.team)
  friends.value = snapshot.friends
  todos.value = snapshot.todos.map(mapToLocalTodo)
  dDays.value = snapshot.dDays.map(mapToLocalDDay).sort(compareDDays)
  restorePinnedDDay()
  rawCalendarDays.value = snapshot.days
  showDuties(snapshot.duties)
  showSchedules(snapshot.schedules)
  holidaysByDays.value = snapshot.holidays
  MY_CALENDAR_PARTS.forEach((part) => loadedAt.set(part, snapshot.requestedAt))
  loadedAt.set('days', DAYS_NEVER_CHANGE)
  return true
}

async function checkPreloadedCalendar() {
  if (!myCalendar?.needsCheck) return
  myCalendar.needsCheck = false
  await loadMyCalendar({ inBackground: true })
}

/** Keeps what the own calendar shows for the next visit, unless part of it is missing or outdated. */
function closeMyCalendar() {
  const closing = myCalendar
  if (!closing) return
  myCalendar = null

  const isComplete = closing.pendingEdits === 0 && MY_CALENDAR_PARTS.every((part) => loadedAt.has(part))
  const requestedAt = Math.min(...loadedAt.values())
  myCalendarStore.save(closing.openedUnder, isComplete ? {
    year: calendarDataYear.value,
    month: calendarDataMonth.value,
    requestedAt,
    completedAt: requestedAt,
    member: {
      name: memberName.value,
      teamId: teamId.value,
      hasProfilePhoto: memberHasProfilePhoto.value,
      profilePhotoVersion: memberProfilePhotoVersion.value,
    },
    team: team.value,
    todos: todos.value,
    dDays: dDays.value,
    friends: friends.value,
    days: rawCalendarDays.value,
    duties: rawDuties.value,
    schedules: scheduleResponse,
    holidays: holidaysByDays.value,
  } : null)
}

/** An edit still being saved when the calendar closes outdates anything loaded before it settles. */
async function trackEdit<T>(request: Promise<T>): Promise<T> {
  const edited = myCalendar
  if (!edited) return request
  edited.pendingEdits++
  try {
    return await request
  } finally {
    edited.pendingEdits--
    if (edited !== myCalendar) {
      myCalendarStore.save(edited.openedUnder, null)
      void myCalendarStore.prefetch()
    }
  }
}

/** The first load of the routed member's calendar. */
async function loadRoutedCalendar() {
  const context = memberRequestContext()
  if (isMyCalendar.value) {
    await myCalendarStore.pending()
    if (!context.isCurrent() || showPreloadedCalendar()) return
  }
  if (isMyCalendar.value) {
    myCalendar = { openedUnder: myCalendarStore.session(), pendingEdits: 0, needsCheck: false }
    return loadMyCalendar()
  }

  await loadCalendar()
  if (!context.isCurrent()) return

  // A refused profile stops the requests below.
  await loadMemberInfo()
  if (!context.isCurrent() || accessDenied.value) return

  await Promise.all([loadDuties(), loadDDays(), loadSchedules(), checkCanManage(), loadHolidays()])
  if (!context.isCurrent()) return
  if (accessDenied.value) return clearDeniedCalendar()

  if (teamId.value) {
    await loadTeam()
  }
  if (context.isCurrent()) restorePinnedDDay()
}

/** Takes the date a notification left behind on its way to this calendar. */
function takeNotifiedDate(): { year: number; month: number; day: number } | null {
  const notified = JSON.parse(sessionStorage.getItem('dutyHighlightDate') ?? 'null')
  sessionStorage.removeItem('dutyHighlightDate')
  return notified?.year && notified.month && notified.day ? notified : null
}

// Before the first render, so a preloaded calendar opens without a loading state.
const isPreloaded = showPreloadedCalendar()

onMounted(async () => {
  const context = memberRequestContext()
  isLoading.value = !isPreloaded
  loadError.value = null

  window.addEventListener('duty-go-to-today', goToToday)
  window.addEventListener('duty-go-to-date', handleGoToDate)

  try {
    if (!isPreloaded) await loadRoutedCalendar()
    if (!context.isCurrent() || accessDenied.value) return

    const notified = takeNotifiedDate()
    if (notified) await goToDate(notified)
  } catch (error) {
    if (!context.isCurrent()) return
    console.error('Failed to initialize duty view:', error)
    loadError.value = t('duty.view.loadDataFailed')
  } finally {
    if (context.isCurrent()) isLoading.value = false
  }
  if (context.isCurrent()) await checkPreloadedCalendar()
})

onBeforeUnmount(closeMyCalendar)
onUnmounted(() => {
  calendarContextRevision++
  memberContextRevision++
  window.removeEventListener('duty-go-to-today', goToToday)
  window.removeEventListener('duty-go-to-date', handleGoToDate)
})

let monthLoadSequence = 0

watch([memberId, currentYear, currentMonth], ([nextMemberId], [previousMemberId]) => {
  if (nextMemberId !== previousMemberId) {
    closeMyCalendar()
    loadedAt.clear()
  }
  for (const part of ['days', 'duties', 'schedules', 'holidays'] as const) loadedAt.delete(part)
  calendarContextRevision++
  isLoadingDuties.value = false
  isLoadingSchedules.value = false
}, { flush: 'sync' })
watch(memberId, () => {
  memberContextRevision++
  monthLoadSequence++
  isMonthLoading.value = false
  isLoadingDDays.value = false
  isLoadingFriends.value = false
}, { flush: 'sync' })

watch(
  () => [currentYear.value, currentMonth.value],
  async () => {
    // Moving from a 31-day month to February must not leave an impossible day focused.
    if (focusedDay.value !== null) {
      focusedDay.value = Math.min(focusedDay.value, lastDayInMonth.value)
    }
    // The month came with the preloaded calendar.
    if (loadedAt.has('duties')) return

    const sequence = ++monthLoadSequence
    isMonthLoading.value = true
    try {
      const calendarLoaded = await loadCalendar()
      if (!calendarLoaded) return
      await Promise.all([loadDuties(), loadSchedules(), loadOtherDuties(), loadHolidays()])
      if (accessDenied.value) clearDeniedCalendar()
    } finally {
      if (sequence === monthLoadSequence) isMonthLoading.value = false
    }
  }
)

watch(batchEditMode, (newVal) => {
  if (newVal) {
    focusedDay.value = 1
  } else {
    focusedDay.value = null
  }
})

watch(
  () => route.params.id,
  async () => {
    const context = memberRequestContext()
    loadError.value = null
    accessDenied.value = null
    friendRequestState.value = 'idle'

    const now = new Date()
    currentYear.value = now.getFullYear()
    currentMonth.value = now.getMonth() + 1
    todos.value = []
    dDays.value = []
    rawDuties.value = []
    countedDuties.value = { year: currentYear.value, month: currentMonth.value, duties: rawDuties.value }
    schedulesByDays.value = []
    holidaysByDays.value = []
    rawCalendarDays.value = []
    calendarDataYear.value = currentYear.value
    calendarDataMonth.value = currentMonth.value
    dutyTypes.value = []
    team.value = null
    teamId.value = null
    pinnedDDay.value = null
    friends.value = []
    selectedFriendIds.value = []
    showMyDuties.value = false
    otherDuties.value = []
    memberName.value = ''
    memberHasProfilePhoto.value = false
    memberProfilePhotoVersion.value = 0
    amIManager.value = false
    isLoading.value = !showPreloadedCalendar()

    try {
      if (isLoading.value) await loadRoutedCalendar()
      if (!context.isCurrent() || accessDenied.value) return
      const notified = takeNotifiedDate()
      if (notified) await goToDate(notified)
    } catch (error) {
      if (!context.isCurrent()) return
      console.error('Failed to reload duty view:', error)
      loadError.value = t('duty.view.loadDataFailed')
    } finally {
      if (context.isCurrent()) isLoading.value = false
    }
    if (context.isCurrent()) await checkPreloadedCalendar()
  }
)

function prevMonth() {
  searchDay.value = null
  if (currentMonth.value === 1) {
    currentMonth.value = 12
    currentYear.value--
  } else {
    currentMonth.value--
  }
}

function nextMonth() {
  searchDay.value = null
  if (currentMonth.value === 12) {
    currentMonth.value = 1
    currentYear.value++
  } else {
    currentMonth.value++
  }
}

function goToToday() {
  searchDay.value = null
  const today = new Date()
  currentYear.value = today.getFullYear()
  currentMonth.value = today.getMonth() + 1
}

function goToTeam() {
  router.push('/team')
}

async function handleGoToDate(event: Event) {
  await goToDate((event as CustomEvent<{ year: number; month: number; day: number }>).detail)
}

async function goToDate({ year, month, day }: { year: number; month: number; day: number }) {
  const needsReload = year !== currentYear.value || month !== currentMonth.value
  currentYear.value = year
  currentMonth.value = month
  searchDay.value = { year, month, day }
  if (needsReload) {
    await loadCalendar()
    await Promise.all([loadDuties(), loadSchedules(), loadOtherDuties(), loadHolidays()])
  }
}

function handleDayClick(day: CalendarDay, _index: number) {
  if (!isCalendarMonthLoaded.value) return

  if (batchEditMode.value) {
    if (day.isCurrentMonth) {
      focusedDay.value = day.day
    }
    return
  }

  selectedDay.value = day
  isDayDetailModalOpen.value = true
}

async function handleBatchDutyChange(day: CalendarDay, dutyTypeId: number | null) {
  if (!isCalendarMonthLoaded.value) return
  if (!memberId.value) return
  if (!canEditDuty.value) return

  const { year, month, day: dayNum } = day

  try {
    await trackEdit(dutyApi.updateDuty(memberId.value, year, month, dayNum, dutyTypeId))
    await loadDuties()
  } catch (error) {
    console.error('Failed to change duty type:', error)
    await loadDuties()
    showError(resolveApiErrorMessage(error, { fallbackKey: 'duty.view.changeDutyFailed' }, t))
  }
}

let dutyReloadTimeout: ReturnType<typeof setTimeout> | null = null
function debouncedLoadDuties() {
  if (dutyReloadTimeout) clearTimeout(dutyReloadTimeout)
  dutyReloadTimeout = setTimeout(() => {
    loadDuties()
  }, 300)
}

function handleQuickDutyChange(dutyTypeId: number | null) {
  if (!isCalendarMonthLoaded.value) return
  if (!focusedDay.value || !memberId.value || !canEditDuty.value) return

  const currentDay = focusedDay.value
  const year = currentYear.value
  const month = currentMonth.value

  const lastDay = lastDayInMonth.value
  if (focusedDay.value < lastDay) {
    focusedDay.value++
  }

  const dutyType = dutyTypes.value.find(dt => dt.id === dutyTypeId)
  const newDutyType = dutyType?.name || null
  const newDutyColor = dutyType?.color || null

  const dutyIndex = rawDuties.value.findIndex(
    d => d.year === year && d.month === month && d.day === currentDay
  )
  const existingDuty = dutyIndex !== -1 ? rawDuties.value[dutyIndex] : null
  const previousDuty = existingDuty ? {
    year: existingDuty.year,
    month: existingDuty.month,
    day: existingDuty.day,
    dutyType: existingDuty.dutyType,
    dutyColor: existingDuty.dutyColor,
    isOff: existingDuty.isOff,
    dutyTypeId: existingDuty.dutyTypeId,
    source: existingDuty.source,
  } : null

  // The input shows at once, so a response requested before it must not bring the old duty back.
  dutyLoadSequence++
  isLoadingDuties.value = false
  if (dutyIndex !== -1 && existingDuty) {
    rawDuties.value[dutyIndex] = {
      year: existingDuty.year,
      month: existingDuty.month,
      day: existingDuty.day,
      dutyType: newDutyType,
      dutyColor: newDutyColor,
      isOff: dutyTypeId === null,
      dutyTypeId,
      source: 'OVERRIDE',
    }
  }

  trackEdit(dutyApi.updateDuty(memberId.value, year, month, currentDay, dutyTypeId))
    .then(() => debouncedLoadDuties())
    .catch((error) => {
      console.error('Failed to change duty type:', error)
      if (previousDuty && dutyIndex !== -1) {
        rawDuties.value[dutyIndex] = previousDuty
      }
      void loadDuties()
      showError(resolveApiErrorMessage(error, { fallbackKey: 'duty.view.changeDutyFailed' }, t))
    })
}

function togglePinnedDDay(dday: LocalDDay) {
  if (pinnedDDay.value?.id === dday.id) {
    pinnedDDay.value = null
    localStorage.removeItem(`selectedDday_${memberId.value}`)
  } else {
    pinnedDDay.value = dday
    localStorage.setItem(`selectedDday_${memberId.value}`, String(dday.id))
  }
}

function openDDayDetail(dday: LocalDDay) {
  selectedDDay.value = dday
  isDDayDetailModalOpen.value = true
}

function openDDayModal(dday?: LocalDDay) {
  selectedDDay.value = dday || null
  ddaySaveError.value = null
  isDDayModalOpen.value = true
}

function handleDDayEdit(dday: LocalDDay) {
  isDDayDetailModalOpen.value = false
  isDDayEditFromDetail.value = true
  openDDayModal(dday)
}

async function handleDDayDeleteFromDetail(dday: LocalDDay) {
  isDDayDetailModalOpen.value = false
  await deleteDDay(dday)
}

function handleDDayTogglePin(dday: LocalDDay) {
  togglePinnedDDay(dday)
}

async function handleDDaySave(dday: { id?: number; title: string; date: string; isPrivate: boolean }) {
  if (isSavingDDay.value) return
  ddaySaveError.value = null

  // Private D-Days are not shared content, so they skip this check; the API repeats it for public
  // ones.
  if (!dday.isPrivate && contentFilterStore.isBlocked(dday.title)) {
    ddaySaveError.value = t('contentFilter.blocked')
    return
  }

  isSavingDDay.value = true
  let succeeded = false
  try {
    const saveDto: DDaySaveDto = {
      id: dday.id,
      title: dday.title,
      date: dday.date,
      isPrivate: dday.isPrivate,
    }
    const savedDDay = (await trackEdit(ddayApi.saveDDay(saveDto))).data
    const localDDay = mapToLocalDDay(savedDDay)
    dDayLoadSequence++

    if (dday.id) {
      const idx = dDays.value.findIndex((d) => d.id === dday.id)
      if (idx >= 0) {
        dDays.value[idx] = localDDay
      }
      if (pinnedDDay.value?.id === dday.id) {
        pinnedDDay.value = localDDay
      }
      selectedDDay.value = localDDay
    } else {
      dDays.value.push(localDDay)
    }
    sortDDays()
    succeeded = true
  } catch (error) {
    console.error('Failed to save D-Day:', error)
    ddaySaveError.value = resolveApiErrorMessage(error, {
      fallbackKey: 'duty.dday.messages.saveFailed',
    }, t)
  } finally {
    isSavingDDay.value = false
  }

  if (!succeeded) return

  isDDayModalOpen.value = false
  if (isDDayEditFromDetail.value) {
    isDDayDetailModalOpen.value = true
    isDDayEditFromDetail.value = false
  }
}

async function deleteDDay(dday: LocalDDay) {
  if (!await confirmAction({
    title: 'duty.dday.messages.deleteTitle',
    message: 'duty.dday.messages.deleteConfirm',
    params: { title: dday.title },
    confirmLabel: 'common.actions.delete',
    destructive: true,
  })) return

  try {
    await trackEdit(ddayApi.deleteDDay(dday.id))
    dDayLoadSequence++
    dDays.value = dDays.value.filter((d) => d.id !== dday.id)
    if (pinnedDDay.value?.id === dday.id) {
      pinnedDDay.value = null
      localStorage.removeItem(`selectedDday_${memberId.value}`)
    }
  } catch (error) {
    console.error('Failed to delete D-Day:', error)
    showError(t('duty.dday.messages.deleteFailed'))
  }
}

function openTodoDetail(todo: LocalTodo) {
  selectedTodo.value = todo
  isTodoDetailModalOpen.value = true
}

async function handleTodoUpdate(data: {
  id: string
  title: string
  content: string
  status: TodoStatus
  dueDate?: string | null
  tagFriendIds?: number[]
  assigneeIds?: number[]
  attachmentSessionId?: string
  orderedAttachmentIds?: string[]
}) {
  if (contentFilterStore.isBlocked(data.title, data.content)) {
    showError(t('contentFilter.blocked'))
    return
  }

  if (pendingTodoStatusIds.value.has(data.id)) return
  pendingTodoStatusIds.value.add(data.id)
  try {
    const updatedTodo = await trackEdit(todoApi.updateTodo(data.id, {
      title: data.title,
      content: data.content,
      status: data.status,
      dueDate: data.dueDate,
      tagFriendIds: data.tagFriendIds,
      assigneeIds: data.assigneeIds,
      attachmentSessionId: data.attachmentSessionId,
      orderedAttachmentIds: data.orderedAttachmentIds,
    }))
    applyTodoUpdate(updatedTodo)
  } catch (error) {
    console.error('Failed to update todo:', error)
    showError(t('duty.todo.messages.updateFailed'))
  } finally {
    pendingTodoStatusIds.value.delete(data.id)
  }
}

async function handleTodoStatusChange(status: TodoStatus) {
  const todo = selectedTodo.value
  if (!todo || todo.status === status || pendingTodoStatusIds.value.has(todo.id)) return

  pendingTodoStatusIds.value.add(todo.id)
  try {
    const updatedTodo = await trackEdit(todoApi.changeStatus(todo.id, { status }))
    applyTodoUpdate(updatedTodo)
    toastSuccess(t('duty.todo.messages.statusChanged'))
  } catch (error) {
    console.error('Failed to change todo status:', error)
    showError(t('duty.todo.messages.statusChangeFailed'))
  } finally {
    pendingTodoStatusIds.value.delete(todo.id)
  }
}

async function handleTodoDelete(todo: Pick<LocalTodo, 'id' | 'title'>) {
  if (pendingTodoStatusIds.value.has(todo.id)) return
  if (!await confirmAction({
    title: 'duty.todo.messages.deleteTitle',
    message: 'duty.todo.messages.deleteConfirm',
    params: { title: todo.title },
    confirmLabel: 'common.actions.delete',
    destructive: true,
  })) return
  if (pendingTodoStatusIds.value.has(todo.id)) return
  const fromDetailModal = isTodoDetailModalOpen.value
  pendingTodoStatusIds.value.add(todo.id)
  try {
    await trackEdit(todoApi.deleteTodo(todo.id))
    todoLoadSequence++
    todos.value = todos.value.filter((t) => t.id !== todo.id)
  } catch (error) {
    console.error('Failed to delete todo:', error)
    showError(t('duty.todo.messages.deleteFailed'))
  } finally {
    pendingTodoStatusIds.value.delete(todo.id)
  }
  if (fromDetailModal) {
    isTodoDetailModalOpen.value = false
  }
}

async function handleTodoUntagSelf(todo: Pick<LocalTodo, 'id' | 'title'>) {
  if (pendingTodoStatusIds.value.has(todo.id)) return
  if (!await confirmAction({
    title: 'duty.todo.messages.untagTitle',
    message: 'duty.todo.messages.untagConfirm',
    params: { title: todo.title },
    confirmLabel: 'duty.todo.messages.untagAction',
    destructive: true,
  })) return
  if (pendingTodoStatusIds.value.has(todo.id)) return

  pendingTodoStatusIds.value.add(todo.id)
  try {
    await trackEdit(todoApi.untagSelf(todo.id))
    todoLoadSequence++
    todos.value = todos.value.filter((item) => item.id !== todo.id)
    isTodoDetailModalOpen.value = false
    toastSuccess(t('duty.todo.messages.untagged'))
  } catch (error) {
    console.error('Failed to untag todo:', error)
    showError(t('duty.todo.messages.untagFailed'))
  } finally {
    pendingTodoStatusIds.value.delete(todo.id)
  }
}

function handleTodoBackToList() {
  isTodoDetailModalOpen.value = false
  router.push('/todo')
}

const isSearching = ref(false)

function openSearchModal() {
  isSearchResultModalOpen.value = true
}

async function handleSearch(page: number = 0) {
  if (!searchQuery.value.trim() || !memberId.value) return

  const generation = searchGeneration
  isSearching.value = true
  try {
    const response = await scheduleApi.searchSchedules(
      memberId.value,
      searchQuery.value.trim(),
      page,
      searchPageInfo.value.pageSize
    )
    if (generation !== searchGeneration) return
    searchResults.value = response.content.map((result) => ({
      id: result.id,
      content: result.content,
      description: result.description,
      startDateTime: result.startDateTime,
      endDateTime: result.endDateTime,
      hasAttachments: result.hasAttachments,
    }))
    searchPageInfo.value = {
      pageNumber: response.number,
      pageSize: response.size,
      totalPages: response.totalPages,
      totalElements: response.totalElements,
    }
    isSearchResultModalOpen.value = true
  } catch (error) {
    if (generation !== searchGeneration) return
    console.error('Failed to search schedules:', error)
    showError(t('duty.search.failed'))
  } finally {
    if (generation === searchGeneration) isSearching.value = false
  }
}

// Every way out of the search, including picking a result, starts the next one empty.
function closeSearchModal() {
  searchGeneration += 1
  isSearchResultModalOpen.value = false
  isSearching.value = false
  searchQuery.value = ''
  searchResults.value = []
  searchPageInfo.value = emptySearchPageInfo()
}

function handleSearchPageChange(page: number) {
  handleSearch(page)
}

function handleSearchFromModal(query: string) {
  searchQuery.value = query
  handleSearch(0)
}

function handleSearchGoToDate(result: any) {
  const date = new Date(result.startDateTime)
  currentYear.value = date.getFullYear()
  currentMonth.value = date.getMonth() + 1
  searchDay.value = {
    year: date.getFullYear(),
    month: date.getMonth() + 1,
    day: date.getDate(),
  }
  closeSearchModal()
}

async function handleFriendToggle(friendId: number) {
  const idx = selectedFriendIds.value.indexOf(friendId)
  if (idx >= 0) {
    selectedFriendIds.value.splice(idx, 1)
  } else {
    selectedFriendIds.value.push(friendId)
  }
  await loadOtherDuties()
}

async function handleOtherDutiesClear() {
  if (selectedFriendIds.value.length === 0 && !showMyDuties.value) {
    return
  }

  selectedFriendIds.value = []
  showMyDuties.value = false
  await loadOtherDuties()
}

async function handleMyDutiesToggle() {
  showMyDuties.value = !showMyDuties.value
  await loadOtherDuties()
}

async function handleToggleOtherDuties() {
  if (isMyCalendar.value) {
    isOtherDutiesModalOpen.value = true
  } else {
    await handleMyDutiesToggle()
  }
}

let otherDutiesLoadSequence = 0
async function loadOtherDuties() {
  const context = calendarRequestContext()
  const sequence = ++otherDutiesLoadSequence
  const isCurrent = () => context.isCurrent() && sequence === otherDutiesLoadSequence
  const memberIdsToFetch = [...selectedFriendIds.value]
  if (showMyDuties.value && authStore.user?.id) {
    memberIdsToFetch.push(authStore.user.id)
  }

  if (memberIdsToFetch.length === 0) {
    otherDuties.value = []
    return
  }

  try {
    const response = await dutyApi.getOtherDuties(
      memberIdsToFetch,
      context.year,
      context.month
    )
    if (!isCurrent()) return
    const byMember = new Map(response.map(item => [item.memberId, item]))
    otherDuties.value = memberIdsToFetch
      .map(id => byMember.get(id))
      .filter(item => item !== undefined)
      .map(item => ({
        memberId: item.memberId,
        memberName: item.name,
        hasProfilePhoto: item.hasProfilePhoto ?? false,
        profilePhotoVersion: item.profilePhotoVersion ?? 0,
        duties: item.duties.map((d) => ({
          dutyType: d.dutyType || t('duty.common.off'),
          dutyColor: d.dutyColor || 'var(--dp-duty-fallback)',
        })),
      }))
  } catch (error) {
    if (!isCurrent()) return
    console.error('Failed to load other duties:', error)
    showError(t('duty.view.loadOtherDutiesFailed'))
  }
}

let friendLoadSequence = 0
async function loadFriends() {
  if (!isMyCalendar.value) return
  const context = memberRequestContext()
  const sequence = ++friendLoadSequence
  const isCurrent = () => context.isCurrent() && sequence === friendLoadSequence
  const requestedAt = Date.now()

  isLoadingFriends.value = true
  try {
    const response = await friendApi.getFriends()
    if (!isCurrent()) return
    assignIfChanged(friends, response.data)
    loadedAt.set('friends', requestedAt)
  } catch (error) {
    if (!isCurrent()) return
    console.error('Failed to load friends:', error)
  } finally {
    if (context.isCurrent()) isLoadingFriends.value = false
  }
}

interface ScheduleSaveData {
  ownerMemberId?: number
  expectedVersion?: number
  /** Settles the editor: it closes on success and shows `errorMessage` inline on failure. */
  complete?: (saved: boolean, errorMessage?: string) => void
  id?: string
  content: string
  description: string
  startDateTime: string
  endDateTime: string
  visibility: 'PUBLIC' | 'FRIENDS' | 'FAMILY' | 'PRIVATE'
  tagFriendIds?: number[]
  attachmentSessionId?: string | null
  orderedAttachmentIds?: string[]
  aiTimeParsingRequested: boolean
}

async function handleCreateSchedule(data: ScheduleSaveData) {
  if (!memberId.value) {
    data.complete?.(false, t('duty.schedule.messages.createFailed'))
    return
  }

  try {
    const result = await trackEdit(scheduleApi.saveSchedule({
      memberId: memberId.value,
      content: data.content,
      description: data.description || undefined,
      startDateTime: data.startDateTime,
      endDateTime: data.endDateTime,
      visibility: data.visibility,
      tagFriendIds: data.tagFriendIds,
      attachmentSessionId: data.attachmentSessionId || undefined,
      orderedAttachmentIds: data.orderedAttachmentIds,
      aiTimeParsingRequested: data.aiTimeParsingRequested,
    }))
    await loadSchedules()
    data.complete?.(true)
    if (result.created === false) {
      toastInfo(t('duty.schedule.messages.duplicate'))
    } else {
      toastSuccess(t('duty.schedule.messages.created'))
    }
  } catch (error) {
    console.error('Failed to create schedule:', error)
    data.complete?.(false, t('duty.schedule.messages.createFailed'))
  }
}

async function handleEditSchedule(data: ScheduleSaveData) {
  if (!memberId.value || !data.id) {
    data.complete?.(false, t('duty.schedule.messages.updateFailed'))
    return
  }

  try {
    await trackEdit(scheduleApi.saveSchedule({
      id: data.id,
      expectedVersion: data.expectedVersion,
      memberId: data.ownerMemberId ?? memberId.value,
      content: data.content,
      description: data.description || undefined,
      startDateTime: data.startDateTime,
      endDateTime: data.endDateTime,
      visibility: data.visibility,
      tagFriendIds: data.tagFriendIds,
      attachmentSessionId: data.attachmentSessionId || undefined,
      orderedAttachmentIds: data.orderedAttachmentIds,
      aiTimeParsingRequested: data.aiTimeParsingRequested,
    }))
    await loadSchedules()
    data.complete?.(true)
  } catch (error) {
    const status = (error as { response?: { status?: number } }).response?.status
    if (status === 409) await loadSchedules()
    data.complete?.(false, t(status === 409 ? 'duty.schedule.messages.versionConflict' : 'duty.schedule.messages.updateFailed'))
  }
}

async function handleDeleteSchedule(schedule: Pick<Schedule, 'id' | 'content'>) {
  if (!await confirmAction({
    title: 'duty.schedule.messages.deleteTitle',
    message: 'duty.schedule.messages.deleteConfirm',
    params: { title: schedule.content },
    confirmLabel: 'common.actions.delete',
    destructive: true,
  })) return

  try {
    await trackEdit(scheduleApi.deleteSchedule(schedule.id))
    await loadSchedules()
    toastSuccess(t('duty.schedule.messages.deleted'))
  } catch (error) {
    console.error('Failed to delete schedule:', error)
    showError(t('duty.schedule.messages.deleteFailed'))
  }
}

async function handleReorderSchedules(scheduleIds: string[]) {
  try {
    await trackEdit(scheduleApi.reorderSchedulePositions(scheduleIds))
    await loadSchedules()
    toastSuccess(t('duty.schedule.messages.reordered'))
  } catch (error) {
    console.error('Failed to reorder schedules:', error)
    showError(t('duty.schedule.messages.reorderFailed'))
  }
}

async function handleUntagSelf(schedule: Pick<Schedule, 'id' | 'content'>) {
  try {
    await trackEdit(scheduleApi.untagSelf(schedule.id))
    await loadSchedules()
    toastSuccess(t('duty.schedule.messages.untagged'))
  } catch (error) {
    console.error('Failed to untag self:', error)
    showError(t('duty.schedule.messages.untagFailed'))
  }
}

const reportTarget = ref<ReportTarget | null>(null)
const isSubmittingReport = ref(false)

// On my own calendar, a to-do is someone else's content exactly when it was tagged onto me.
const canReportSelectedTodo = computed(
  () => isLoggedIn.value && (!isMyCalendar.value || !!selectedTodo.value?.isTagged)
)

/** Guests can see the report entry points; tapping one sends them to login and back. */
async function requireLogin(): Promise<boolean> {
  if (isLoggedIn.value) return true

  if (await confirmAction({
    title: 'report.login.title',
    message: 'report.login.message',
    confirmLabel: 'report.login.confirm',
  })) {
    router.push(buildLoginRoute(route.fullPath))
  }
  return false
}

async function openMemberReport() {
  if (!await requireLogin()) return
  reportTarget.value = {
    targetType: 'MEMBER',
    targetId: String(memberId.value),
    targetName: memberName.value,
  }
}

async function openScheduleReport(schedule: Pick<Schedule, 'id' | 'content'>) {
  if (!await requireLogin()) return
  reportTarget.value = {
    targetType: 'SCHEDULE',
    targetId: schedule.id,
    targetName: schedule.content,
    scheduleVersion: selectedDaySchedules.value.find(item => item.id === schedule.id)?.version,
    canBlockWithReport: selectedDaySchedules.value.find(item => item.id === schedule.id)?.canBlockWithReport,
  }
}

async function openTodoReport(todo: Pick<LocalTodo, 'id' | 'title'>) {
  if (!await requireLogin()) return
  if (pendingTodoStatusIds.value.has(todo.id)) return
  reportTarget.value = {
    targetType: 'TODO',
    targetId: todo.id,
    targetName: todo.title,
  }
}

async function handleReportSubmit(submission: ReportSubmission) {
  const target = reportTarget.value
  if (!target || isSubmittingReport.value) return
  const todoMutationId = target.targetType === 'TODO' ? target.targetId : null
  if (todoMutationId && pendingTodoStatusIds.value.has(todoMutationId)) return

  isSubmittingReport.value = true
  if (todoMutationId) {
    pendingTodoStatusIds.value.add(todoMutationId)
  }
  try {
    // A duplicate open report answers 200 instead of 201; both mean the report is on file.
    await trackEdit(reportApi.createReport({
      targetType: target.targetType,
      targetId: target.targetId,
      scheduleVersion: target.scheduleVersion,
      reason: submission.reason,
      detail: submission.detail || undefined,
      alsoBlock: submission.alsoBlock,
    }))
    reportTarget.value = null
    toastSuccess(t('report.messages.submitted'))
    if (submission.alsoBlock) {
      if (isMyCalendar.value) {
        await refreshAfterBlock()
      } else {
        goBack('/')
      }
    }
  } catch (error) {
    console.error('Failed to submit report:', error)
    showError(resolveApiErrorMessage(error, { fallbackKey: 'report.messages.submitFailed' }, t))
  } finally {
    if (todoMutationId) {
      pendingTodoStatusIds.value.delete(todoMutationId)
    }
    isSubmittingReport.value = false
  }
}

/** Blocking also ends the friendship: tagged content, friends and overlaid duties are stale. */
async function refreshAfterBlock() {
  for (const part of ['friends', 'schedules', 'todos'] as const) loadedAt.delete(part)
  await loadFriends()
  const remainingFriendIds = new Set(friends.value.map((friend) => friend.id))
  selectedFriendIds.value = selectedFriendIds.value.filter((id) => remainingFriendIds.has(id))
  await Promise.all([loadSchedules(), loadTodos(), loadOtherDuties()])
}

async function handleBlockMember() {
  if (!isLoggedIn.value || isMyCalendar.value) return
  if (!await confirmAction({
    title: 'report.block.title',
    message: 'report.block.message',
    confirmLabel: 'report.block.confirm',
    destructive: true,
  })) return

  try {
    await blockApi.block(memberId.value)
    toastSuccess(t('report.block.success', { name: memberName.value }))
    // The calendar is no longer visible to either side, so leave it right away.
    goBack('/')
  } catch (error) {
    console.error('Failed to block member:', error)
    showError(resolveApiErrorMessage(error, { fallbackKey: 'report.block.failed' }, t))
  }
}

async function handleChangeDutyType(dutyTypeId: number | null) {
  if (!memberId.value || !selectedDay.value) return
  if (!canEditDuty.value) return

  const { year, month, day } = selectedDay.value

  try {
    await trackEdit(dutyApi.updateDuty(memberId.value, year, month, day, dutyTypeId))
    await loadDuties()
  } catch (error) {
    console.error('Failed to change duty type:', error)
    await loadDuties()
    showError(resolveApiErrorMessage(error, { fallbackKey: 'duty.view.changeDutyFailed' }, t))
  }
}

async function showExcelUploadModal() {
  if (!memberId.value || !canEditDuty.value || !team.value?.dutyBatchTemplate) return

  const fileExtensions = team.value.dutyBatchTemplate.fileExtensions || ['.xlsx', '.xls']

  const { value: file } = await Swal.fire({
    title: t('duty.excelUpload.title'),
    input: 'file',
    html: `${t('duty.excelUpload.description1')}<br/>${t('duty.excelUpload.description2', { year: currentYear.value, month: currentMonth.value })}`,
    inputAttributes: {
      accept: fileExtensions.join(','),
      'aria-label': t('duty.excelUpload.ariaLabel'),
    },
    confirmButtonText: t('duty.excelUpload.confirm'),
    showCancelButton: true,
    cancelButtonText: t('common.actions.cancel'),
  })

  if (!file) return
  const validation = validateFile(file)
  if (!validation.valid) {
    showError(validation.message ?? t('duty.excelUpload.failed'), t('duty.excelUpload.failureTitle'))
    return
  }

  try {
    const result = await trackEdit(dutyApi.uploadDutyBatch(
      memberId.value,
      currentYear.value,
      currentMonth.value,
      file
    ))

    if (!result.result) {
      showError(
        resolveApiCodeMessage(result, { fallbackKey: 'duty.excelUpload.failed' }, t),
        t('duty.excelUpload.failureTitle'),
      )
      return
    }

    await Swal.fire({
      icon: 'success',
      title: t('duty.excelUpload.successTitle'),
      html: t('duty.excelUpload.successSummary', {
        startDate: result.startDate,
        endDate: result.endDate,
        totalDays: result.workingDays + result.offDays,
        workingDays: result.workingDays,
        offDays: result.offDays,
      }),
      confirmButtonText: t('common.actions.confirm'),
    })

    await loadDuties()
  } catch (error) {
    console.error('Failed to upload duty batch:', error)
    showError(
      resolveApiErrorMessage(error, { fallbackKey: 'duty.excelUpload.failed' }, t),
      t('duty.excelUpload.failureTitle'),
    )
  }
}
</script>

<template>
  <div class="max-w-4xl mx-auto px-2 sm:px-4 py-2 sm:py-4">
    <LoadingState v-if="isLoading" :label="t('duty.view.loading')" />

    <div v-else-if="accessDenied" data-test="calendar-access-denied" class="flex flex-col items-center pb-20">
      <ErrorState
        size="section"
        :message="t(accessDenied === 'friendsOnly'
          ? 'apiErrors.member.visibility.friendsOnly'
          : 'apiErrors.member.visibility.forbidden')"
      />
      <template v-if="accessDenied === 'friendsOnly'">
        <p
          v-if="friendRequestState === 'sent'"
          data-test="calendar-friend-request-sent"
          role="status"
          class="text-sm font-semibold text-dp-text-secondary"
        >
          {{ t('friends.labels.sentRequestStatus', { type: t('friends.labels.friendRequest') }) }}
        </p>
        <button
          v-else
          type="button"
          data-test="calendar-friend-request"
          class="btn btn-primary m-btn m-btn-primary gap-1.5 text-sm cursor-pointer"
          :disabled="friendRequestState === 'sending'"
          @click="sendCalendarFriendRequest"
        >
          <Loader2 v-if="friendRequestState === 'sending'" class="w-4 h-4 animate-spin" aria-hidden="true" />
          <span>{{ t('friendSearchModal.requestFriend') }}</span>
        </button>
      </template>
      <RouterLink
        v-if="!isLoggedIn"
        :to="buildLoginRoute(route.fullPath)"
        class="btn btn-primary m-btn m-btn-primary min-h-11 text-sm"
      >
        {{ t('duty.view.loginToCheck') }}
      </RouterLink>
      <RouterLink to="/" class="mt-2 inline-flex min-h-11 items-center px-4 text-sm text-dp-text-secondary hover:underline">
        {{ t('common.navigation.backHome') }}
      </RouterLink>
    </div>

    <ErrorState
      v-else-if="loadError"
      :message="loadError"
      :retry-label="t('duty.view.retry')"
      :retrying="isLoadingDuties"
      @retry="loadDuties"
    />

    <template v-else>
    <DutyHeaderControls
      :member-id="memberId"
      :member-name="memberName"
      :member-has-profile-photo="memberHasProfilePhoto"
      :member-profile-photo-version="memberProfilePhotoVersion"
      :current-year="currentYear"
      :current-month="currentMonth"
      :can-search="canSearch"
      :show-back="!isMyCalendar"
      :show-member-menu="!isMyCalendar"
      :show-block="isLoggedIn && !isMyCalendar"
      v-model:searchQuery="searchQuery"
      @back="goBack('/')"
      @prev-month="prevMonth"
      @next-month="nextMonth"
      @open-year-month-picker="isYearMonthPickerOpen = true"
      @go-to-this-month="goToToday"
      @search="handleSearch()"
      @open-search-modal="openSearchModal"
      @report-member="openMemberReport"
      @block-member="handleBlockMember"
    />

    <div
      v-if="isMyCalendar && teamId === null"
      data-test="teamless-duty-guidance"
      role="status"
      class="mb-3 flex flex-col gap-3 rounded-xl border border-dp-warning-border bg-dp-warning-soft px-4 py-3 shadow-sm sm:flex-row sm:items-center sm:justify-between"
    >
      <div class="min-w-0">
        <p class="font-bold text-dp-text-primary">{{ t('duty.view.teamRequired') }}</p>
        <p class="mt-0.5 text-sm leading-relaxed text-dp-text-secondary">
          {{ t('duty.view.teamRequiredDescription') }}
        </p>
      </div>
      <button
        type="button"
        data-test="teamless-duty-guidance-action"
        class="flex min-h-[44px] shrink-0 items-center justify-center rounded-lg bg-dp-accent px-4 py-2 text-sm font-bold transition hover:bg-dp-accent-hover focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-dp-accent cursor-pointer"
        :style="{ color: 'var(--dp-text-on-dark)' }"
        @click="goToTeam"
      >
        {{ t('duty.view.goToTeam') }}
      </button>
    </div>

    <DutyTypesBar
      :batch-edit-mode="batchEditMode"
      :duty-types="dutyTypes"
      :duty-types-with-count="dutyTypesWithCount"
      :is-loading-duties="isLoadingDuties"
      :focused-day="focusedDay"
      :focused-day-duty-type="focusedDayDutyType"
      :current-year="currentYear"
      :current-month="currentMonth"
      :last-day-in-month="lastDayInMonth"
      :is-calendar-month-loaded="isCalendarMonthLoaded"
      :can-edit="canEditDuty"
      :can-edit-my-calendar="canEditMyDutyCalendar"
      :other-duty-count="otherDutyCount"
      :is-other-duty-active="isOtherDutyActive"
      :team-has-duty-batch-template="teamHasDutyBatchTemplate"
      @toggle-other-duties="handleToggleOtherDuties"
      @clear-other-duties="handleOtherDutiesClear"
      @toggle-batch-edit="batchEditMode = $event"
      @show-excel-upload-modal="showExcelUploadModal"
      @quick-duty-change="handleQuickDutyChange"
      @update:focusedDay="focusedDay = $event"
    />

    <DutyCalendarContent
      :days="calendarDays"
      :current-year="currentYear"
      :current-month="currentMonth"
      :calendar-data-year="calendarDataYear"
      :calendar-data-month="calendarDataMonth"
      :is-calendar-month-loaded="isCalendarMonthLoaded"
      :is-month-loading="isMonthLoading"
      :holidays="holidaysByDays"
      :get-duty-color-for-day="getDutyColorForDay"
      :highlight-day="searchDay"
      :batch-edit-mode="batchEditMode"
      :focused-day="focusedDay"
      :can-edit="canEdit"
      :duties="duties"
      :duty-types="dutyTypes"
      :other-duties="otherDuties"
      :schedules-by-days="schedulesByDays"
      :d-days="dDays"
      :pinned-d-day="pinnedDDay"
      :todos-due-by-days="todosDueByDays"
      :is-my-calendar="isMyCalendar"
      :member-id="memberId"
      @day-click="handleDayClick"
      @batch-duty-change="handleBatchDutyChange"
      @dday-click="openDDayDetail"
      @todo-click="handleTodoBubbleClick"
      @prev-month="prevMonth"
      @next-month="nextMonth"
    >
      <DDayList
        v-if="!batchEditMode"
        :d-days="dDays"
        :pinned-d-day-id="pinnedDDay?.id ?? null"
        :is-my-calendar="isMyCalendar"
        @open-detail="openDDayDetail"
        @toggle-pin="togglePinnedDDay"
        @add="openDDayModal()"
      />
    </DutyCalendarContent>

    <DayDetailModal
      :is-open="isDayDetailModalOpen"
      :date="selectedDay || { year: currentYear, month: currentMonth, day: 1 }"
      :duty="selectedDayDuty"
      :schedules="selectedDaySchedules"
      :duty-types="dutyTypes"
      :can-edit="canEdit"
      :can-edit-duty="canEditDuty"
      :friends="friends"
      :member-id="memberId"
      :is-my-calendar="isMyCalendar"
      :is-logged-in="isLoggedIn"
      :viewer-member-id="authStore.user?.id ?? null"
      @close="isDayDetailModalOpen = false"
      @create-schedule="handleCreateSchedule"
      @edit-schedule="handleEditSchedule"
      @delete-schedule="handleDeleteSchedule"
      @reorder-schedules="handleReorderSchedules"
      @untag-self="handleUntagSelf"
      @report-schedule="openScheduleReport"
      @change-duty-type="handleChangeDutyType"
    />

    <TodoDetailModal
      :is-open="isTodoDetailModalOpen"
      :todo="selectedTodo"
      :friends="friends"
      :can-report="canReportSelectedTodo"
      :can-change-status="isMyCalendar"
      :status-change-pending="selectedTodo ? pendingTodoStatusIds.has(selectedTodo.id) : false"
      :current-member-id="loggedInMemberId"
      :current-member-has-profile-photo="isMyCalendar && memberHasProfilePhoto"
      :current-member-profile-photo-version="isMyCalendar ? memberProfilePhotoVersion : 0"
      @close="isTodoDetailModalOpen = false"
      @update="handleTodoUpdate"
      @status-change="handleTodoStatusChange"
      @delete="handleTodoDelete"
      @untag-self="handleTodoUntagSelf"
      @report="openTodoReport"
      @back-to-list="handleTodoBackToList"
      @assignees-updated="applyTodoUpdate"
    />

    <DDayModal
      :is-open="isDDayModalOpen"
      :dday="selectedDDay"
      :is-submitting="isSavingDDay"
      :error="ddaySaveError"
      @close="isDDayModalOpen = false; if (isDDayEditFromDetail) { isDDayDetailModalOpen = true; isDDayEditFromDetail = false; }"
      @save="handleDDaySave"
    />

    <DDayDetailModal
      :is-open="isDDayDetailModalOpen"
      :dday="selectedDDay"
      :is-pinned="pinnedDDay?.id === selectedDDay?.id"
      :can-edit="isMyCalendar"
      @close="isDDayDetailModalOpen = false"
      @edit="handleDDayEdit"
      @delete="handleDDayDeleteFromDetail"
      @toggle-pin="handleDDayTogglePin"
    />

    <SearchResultModal
      :is-open="isSearchResultModalOpen"
      :query="searchQuery"
      :results="searchResults"
      :page-info="searchPageInfo"
      :is-searching="isSearching"
      @close="closeSearchModal"
      @go-to-date="handleSearchGoToDate"
      @change-page="handleSearchPageChange"
      @search="handleSearchFromModal"
    />

    <OtherDutiesModal
      :is-open="isOtherDutiesModalOpen"
      :friends="friends"
      :selected-friend-ids="selectedFriendIds"
      @close="isOtherDutiesModalOpen = false"
      @clear="handleOtherDutiesClear"
      @toggle="handleFriendToggle"
    />

    </template>

    <ReportModal
      :is-open="!!reportTarget"
      :target="reportTarget"
      :is-submitting="isSubmittingReport"
      @close="reportTarget = null"
      @submit="handleReportSubmit"
    />

    <YearMonthPicker
      :is-open="isYearMonthPickerOpen"
      :current-year="currentYear"
      :current-month="currentMonth"
      @close="isYearMonthPickerOpen = false"
      @select="handleYearMonthSelect"
      @go-to-this-month="goToToday(); isYearMonthPickerOpen = false"
    />
  </div>
</template>
