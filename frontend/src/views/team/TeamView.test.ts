import { describe, expect, it } from 'vitest'
import teamView from './TeamView.vue?raw'

describe('team self-service creation', () => {
  it('offers a create-team action from the no-team state', () => {
    expect(teamView).toContain("t('team.view.emptyDescription')")
    expect(teamView).toContain('@click="openCreateTeamModal"')
    expect(teamView).toContain("t('team.view.actions.createTeam')")
  })

  it('checks the name before creating a member-owned team', () => {
    expect(teamView).toContain('await teamApi.checkTeamName(requestedName)')
    expect(teamView).toContain('await teamApi.createTeam(createDto)')
    expect(teamView).toContain('await authStore.checkAuth()')
    expect(teamView).toContain("error)?.code === 'team.name.duplicated'")
    expect(teamView).toContain("nameDuplicated")
    expect(teamView).toContain('router.push(`/team/manage/${response.data.id}`)')
  })

  it('keeps the server auth refresh authoritative after team creation', () => {
    const createFlow = teamView.slice(
      teamView.indexOf('async function handleCreateTeam()'),
      teamView.indexOf('function goToMemberDuty('),
    )
    const refreshFlowStart = createFlow.indexOf('try {\n      await authStore.checkAuth()')
    const refreshFlowEnd = createFlow.indexOf('toastSuccess(', refreshFlowStart)
    const refreshFlow = createFlow.slice(refreshFlowStart, refreshFlowEnd)

    expect(createFlow).toContain('const memberBeforeRefresh = authStore.user')
    expect(createFlow).not.toContain('authStore.user?.teamId !== createdTeamId')
    expect(refreshFlow).not.toContain('memberBeforeRefresh')
    expect(refreshFlow).not.toContain('authStore.setUser(')
  })

  it('associates the create-team dialog and its controls for assistive technology', () => {
    const createModal = teamView.slice(
      teamView.indexOf('<BaseModal\n      :is-open="showCreateTeamModal"'),
      teamView.indexOf('<BaseModal\n      :is-open="showScheduleModal"'),
    )

    expect(createModal).toContain(':aria-labelledby="createTeamModalTitleId"')
    expect(createModal).toContain('<h2 :id="createTeamModalTitleId">')
    expect(createModal).toContain(':aria-label="t(\'common.actions.close\')"')
    expect(createModal).toContain('for="new-team-name"')
    expect(createModal).toContain('id="new-team-name"')
    expect(createModal).toContain('for="new-team-description"')
    expect(createModal).toContain('id="new-team-description"')
  })

  it('shows every single-day team schedule of a day in its calendar cell', () => {
    const dayContent = teamView.slice(
      teamView.indexOf('<template #day-content'),
      teamView.indexOf('</CalendarGrid>'),
    )

    expect(teamView).toContain('schedules.filter(schedule => (schedule.totalDays ?? 0) <= 1)')
    expect(dayContent).toContain('v-for="schedule in teamCellSchedules[index]"')
    expect(dayContent).not.toMatch(/teamCellSchedules\[index\]\.slice\(/)
    expect(dayContent).not.toMatch(/\+\{\{ teamCellSchedules\[index\]\.length/)
  })

  it('draws multi-day team schedules as week bands without a day counter', () => {
    expect(teamView).toContain(':span-lanes="teamSpanLanes"')
    expect(teamView).toContain('assignCalendarSpanLanes(teamSchedules.value, schedule => JSON.stringify([schedule.teamId, schedule.id]))')
    expect(teamView).toMatch(/<template #span="\{ segment \}">\s*<span class="calendar-span__title">\{\{ segment\.item\.content \}\}<\/span>/)
    expect(teamView).not.toContain('calendar-item__part')
    expect(teamView).not.toContain('calendar-item--span')
  })

  it('does not expose a join-request action', () => {
    expect(teamView).not.toContain("t('team.view.actions.requestJoin')")
  })

  it('lets a non-lead member leave the team after confirmation', () => {
    const leaveFlow = teamView.slice(
      teamView.indexOf('async function leaveTeam()'),
      teamView.indexOf('function goToMemberDuty('),
    )
    expect(leaveFlow).toContain("title: 'team.view.leave.title',")
    expect(leaveFlow).toContain("message: 'team.view.leave.confirm',")
    expect(leaveFlow).toContain('params: { name: team.value.name },')
    expect(leaveFlow).toContain("confirmLabel: 'team.view.leave.confirmAction',")
    expect(leaveFlow).toContain('destructive: true,')
    expect(leaveFlow).toContain('await teamApi.leaveTeam()')
    expect(leaveFlow).toContain('await authStore.checkAuth()')
    expect(leaveFlow).toContain("toastSuccess(t('team.view.leave.success'))")
    expect(leaveFlow).toContain('await fetchTeamSummary()')
    expect(leaveFlow).toContain("showError(resolveApiErrorMessage(error, { fallbackKey: 'team.view.leave.failed' }, t))")
    expect(leaveFlow).toContain('await confirmAction({')
    expect(leaveFlow.indexOf('confirmAction(')).toBeLessThan(leaveFlow.indexOf('teamApi.leaveTeam()'))
    expect(teamView).toContain('const canLeaveTeam = computed(() => team.value != null && team.value.adminId !== loginMemberId.value)')
    expect(teamView).toMatch(/v-if="canLeaveTeam"[\s\S]*?@click="leaveTeam"[\s\S]*?t\('team\.view\.leave\.action'\)/)
  })
})

describe('team calendar on phones', () => {
  it('keeps the icon-only management button named and touch sized', () => {
    const button = teamView.match(/<button[^>]*@click="goToTeamManage"[^>]*>/)?.[0]
    expect(button).toContain(`:aria-label="t('team.view.actions.manage')"`)
    expect(button).toContain('max-sm:min-h-11')
    expect(button).toContain('max-sm:min-w-11')
  })

  it('uses the widest date label for both rows without narrowing the text fields', () => {
    const mobile = teamView.split('@media (max-width: 639px)')[1]!
    expect(mobile).toMatch(/\.team-schedule-form__dates\s*\{[^}]*grid-template-columns: max-content minmax\(0, 1fr\)/)
    expect(mobile).toMatch(/\.team-schedule-form__dates > \.team-schedule-form__row\s*\{[^}]*grid-template-columns: subgrid/)
    expect(mobile).not.toContain('--team-schedule-label-width')
  })
})
