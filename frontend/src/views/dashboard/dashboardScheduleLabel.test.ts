import { describe, expect, it } from 'vitest'
import dashboardView from './DashboardView.vue?raw'

const script = dashboardView.slice(0, dashboardView.indexOf('<template>'))

// Multi-day schedules read "제목 (2/3)" on home, matching the day-detail schedule list.
describe('dashboard multi-day schedule label', () => {
  it('shows the day position in parentheses', () => {
    expect(script).toContain('text = `${text} (${schedule.daysFromStart}/${schedule.totalDays})`')
    expect(script).not.toContain('[${schedule.daysFromStart}/${schedule.totalDays}]')
  })
})

// A7: the home card shows today as `2026.11.29 (일)` and schedule times as `09:00`.
describe('dashboard display dates', () => {
  it('formats today and schedule times with the shared display format', () => {
    expect(script).toMatch(/import \{[^}]*formatDisplayDate[^}]*\} from '@\/utils\/date'/)
    expect(script).toContain('formatDisplayDate(new Date(), locale.value)')
    expect(script).toContain('formatDisplayTime(date)')
    expect(script).not.toContain('toLocaleDateString(locale.value')
    expect(script).not.toContain('toLocaleTimeString(')
  })
})
