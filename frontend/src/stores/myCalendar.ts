import { defineStore } from 'pinia'
import { watch } from 'vue'
import apiClient from '@/api/client'
import { dutyApi } from '@/api/duty'
import { ddayApi, friendApi, memberApi } from '@/api/member'
import { scheduleApi, type ScheduleDto } from '@/api/schedule'
import { todoApi } from '@/api/todo'
import { useAuthStore } from '@/stores/auth'
import type { DDayDto, DutyCalendarDay, FriendDto, HolidayDto, MemberDto, TeamDay, TeamDto, Todo } from '@/types'

const FRESH_FOR_MS = 5_000

/** Everything the own calendar shows for one month. */
export interface MyCalendarSnapshot {
  year: number
  month: number
  /** When its oldest request was sent. */
  requestedAt: number
  completedAt: number
  member: Pick<MemberDto, 'name' | 'teamId' | 'hasProfilePhoto' | 'profilePhotoVersion'>
  team: TeamDto | null
  todos: Omit<Todo, 'attachments'>[]
  dDays: Omit<DDayDto, 'daysLeft'>[]
  friends: FriendDto[]
  days: TeamDay[]
  duties: DutyCalendarDay[]
  schedules: ScheduleDto[][]
  holidays: HolidayDto[][]
}

function isThisMonth({ year, month }: MyCalendarSnapshot): boolean {
  const now = new Date()
  return year === now.getFullYear() && month === now.getMonth() + 1
}

async function loadMemberAndTeam(memberId: number) {
  const { data: member } = await memberApi.getMyInfo()
  // The session cookie can already belong to another account while a switch is in progress.
  if (member.id !== memberId) throw new Error('The session belongs to another member')
  return { member, team: member.teamId ? await dutyApi.getTeam(member.teamId) : null }
}

async function loadSnapshot(memberId: number): Promise<MyCalendarSnapshot> {
  const now = new Date()
  const year = now.getFullYear()
  const month = now.getMonth() + 1
  const [{ member, team }, board, dDays, friends, days, duties, schedules, holidays] = await Promise.all([
    loadMemberAndTeam(memberId),
    todoApi.getBoard(),
    ddayApi.getMyDDays(),
    friendApi.getFriends(),
    dutyApi.getCalendar(year, month),
    dutyApi.getDuties(memberId, year, month),
    scheduleApi.getSchedules(memberId, year, month),
    dutyApi.getHolidays(year, month),
  ])
  return {
    year,
    month,
    requestedAt: now.getTime(),
    completedAt: Date.now(),
    member,
    team,
    todos: [...board.todo, ...board.inProgress],
    dDays: dDays.data,
    friends: friends.data,
    days,
    duties,
    schedules,
    holidays,
  }
}

/**
 * The logged-in member's calendar for the current month, kept in memory only so it can open without
 * a loading state. The open calendar owns the data: it takes the snapshot and saves it back when it
 * closes, so an edit there never leaves an older copy behind.
 */
export const useMyCalendarStore = defineStore('myCalendar', () => {
  const authStore = useAuthStore()
  let snapshot: MyCalendarSnapshot | null = null
  let inFlight: Promise<void> | null = null
  // Bumped when a running prefetch is no longer wanted, so its answer is dropped.
  let prefetchRevision = 0
  let identityRevision = 0
  let lastWriteAt = 0

  function replaceSnapshot(next: MyCalendarSnapshot | null) {
    prefetchRevision++
    inFlight = null
    snapshot = next
  }

  watch(
    [
      () => authStore.user?.id,
      () => authStore.user?.isImpersonating,
      () => authStore.user?.originalMemberId,
    ],
    () => {
      identityRevision++
      replaceSnapshot(null)
    },
    { flush: 'sync' },
  )

  // An edit on any screen can outdate what was requested before it.
  apiClient.interceptors.response.use((response) => {
    if (response.config.method !== 'get') lastWriteAt = Date.now()
    return response
  })

  /** Does nothing while there is a snapshot: opening the calendar brings it up to date. */
  function prefetch(): Promise<void> {
    const memberId = authStore.user?.id
    // Until the startup check completes, `user` is only the member cached by the last visit.
    if (!authStore.isInitialized || !memberId) return Promise.resolve()
    if (inFlight) return inFlight
    if (snapshot && isThisMonth(snapshot)) return Promise.resolve()

    const revision = ++prefetchRevision
    inFlight = loadSnapshot(memberId)
      .then((loaded) => {
        if (revision === prefetchRevision) snapshot = loaded
      })
      .catch(() => {
        // The calendar loads itself when it opens, and reports a failure then.
      })
      .finally(() => {
        if (revision === prefetchRevision) inFlight = null
      })
    return inFlight
  }

  /** Settles with the running prefetch, if any. */
  function pending(): Promise<void> {
    return inFlight ?? Promise.resolve()
  }

  /** Hands over the current month, if it is complete. */
  function take(): MyCalendarSnapshot | null {
    const taken = snapshot && isThisMonth(snapshot) ? snapshot : null
    snapshot = null
    return taken
  }

  function isFresh({ requestedAt, completedAt }: MyCalendarSnapshot): boolean {
    return requestedAt > lastWriteAt && Date.now() - completedAt < FRESH_FOR_MS
  }

  /** Identifies the account a calendar was opened under; see `save`. */
  function session(): number {
    return identityRevision
  }

  /** Keeps what a closing calendar showed, or forgets it with `null`. */
  function save(openedUnder: number, next: MyCalendarSnapshot | null) {
    if (openedUnder === identityRevision) replaceSnapshot(next)
  }

  return { prefetch, pending, take, isFresh, session, save }
})
