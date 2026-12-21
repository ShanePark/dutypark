/**
 * The day detail lists only schedules; the cell itself already shows the duty, holidays, D-Days and
 * to-dos. So a reader who cannot edit would open an empty modal on a day without schedules, while
 * an editor needs every day in order to add one.
 */
export function canOpenCalendarDay(canEdit: boolean, scheduleCount: number): boolean {
  return canEdit || scheduleCount > 0
}
