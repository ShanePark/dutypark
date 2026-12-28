import { formatDateOnly, formatDisplayDate, parseDateOnly } from '@/utils/date'

export interface DatePickerDay {
  /** ISO `YYYY-MM-DD`. */
  date: string
  day: number
  isCurrentMonth: boolean
}

export interface DatePickerMonth {
  year: number
  /** 1-12. */
  month: number
}

/** Every grid is six Sunday-first weeks, so the popover keeps one height all year. */
export const WEEKS_PER_GRID = 6
export const DAYS_PER_WEEK = 7

export const POPOVER_VIEWPORT_MARGIN = 8
export const POPOVER_ANCHOR_GAP = 6

const ISO_DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/

/** The round trip through the calendar rejects overflow dates such as `2026-02-30`. */
export function isIsoDate(value: string | null | undefined): value is string {
  if (!value || !ISO_DATE_PATTERN.test(value)) {
    return false
  }
  return formatDateOnly(parseDateOnly(value)) === value
}

/** Adds days without UTC or DST drift by staying in local calendar time. */
export function addDaysIso(iso: string, amount: number): string {
  const date = parseDateOnly(iso)
  date.setDate(date.getDate() + amount)
  return formatDateOnly(date)
}

/** Adds months, clamping the day to the last day of a shorter target month. */
export function addMonthsIso(iso: string, amount: number): string {
  const date = parseDateOnly(iso)
  const day = date.getDate()
  date.setDate(1)
  date.setMonth(date.getMonth() + amount)
  date.setDate(Math.min(day, daysInMonth(date.getFullYear(), date.getMonth() + 1)))
  return formatDateOnly(date)
}

export function startOfWeekIso(iso: string): string {
  return addDaysIso(iso, -parseDateOnly(iso).getDay())
}

export function endOfWeekIso(iso: string): string {
  return addDaysIso(iso, DAYS_PER_WEEK - 1 - parseDateOnly(iso).getDay())
}

export function daysInMonth(year: number, month: number): number {
  return new Date(year, month, 0).getDate()
}

export function toMonth(iso: string): DatePickerMonth {
  const date = parseDateOnly(iso)
  return { year: date.getFullYear(), month: date.getMonth() + 1 }
}

export function buildMonthGrid(year: number, month: number): DatePickerDay[] {
  const firstOfMonth = new Date(year, month - 1, 1)
  const gridStart = addDaysIso(formatDateOnly(firstOfMonth), -firstOfMonth.getDay())

  return Array.from({ length: WEEKS_PER_GRID * DAYS_PER_WEEK }, (_, index) => {
    const date = addDaysIso(gridStart, index)
    const parsed = parseDateOnly(date)
    return {
      date,
      day: parsed.getDate(),
      isCurrentMonth: parsed.getFullYear() === year && parsed.getMonth() + 1 === month,
    }
  })
}

/** ISO dates sort lexicographically, so the bounds compare as plain strings. */
export function isDateDisabled(iso: string, min?: string, max?: string): boolean {
  if (!ISO_DATE_PATTERN.test(iso)) return true
  if (isIsoDate(min) && iso < min) {
    return true
  }
  return isIsoDate(max) && iso > max
}

export function clampIsoToRange(iso: string, min?: string, max?: string): string {
  if (isIsoDate(min) && iso < min) {
    return min
  }
  if (isIsoDate(max) && iso > max) {
    return max
  }
  return iso
}

export type RangeDayState = 'none' | 'start' | 'middle' | 'end' | 'single'

/** The later of `min` and the range anchor; an unusable bound is ignored. */
export function resolveRangeMin(
  min: string | undefined,
  rangeStart: string | undefined,
): string | undefined {
  const floor = isIsoDate(min) ? min : undefined
  if (!isIsoDate(rangeStart)) {
    return floor
  }
  return floor !== undefined && floor > rangeStart ? floor : rangeStart
}

export function buildYearOptions(year: number, min?: string, max?: string): number[] {
  const first = Math.max(year - 50, isIsoDate(min) ? toMonth(min).year : 1000)
  const last = Math.min(year + 50, isIsoDate(max) ? toMonth(max).year : 9999)
  return Array.from({ length: last - first + 1 }, (_, index) => first + index)
}

export function buildMonthOptions(year: number, locale: string, min?: string, max?: string) {
  const formatter = getFormatter(locale, { month: 'short' })
  const first = isIsoDate(min) ? min.slice(0, 7) : ''
  const last = isIsoDate(max) ? max.slice(0, 7) : ''
  return Array.from({ length: 12 }, (_, index) => {
    const date = new Date(year, index, 1)
    const month = formatDateOnly(date).slice(0, 7)
    return {
      value: index + 1,
      label: formatter.format(date),
      disabled: month < first || (last !== '' && month > last),
    }
  })
}

/** The focused cell can belong to a neighbouring month, so measure from it, not the header. */
export function resolveMonthFocus(iso: string, target: DatePickerMonth, min?: string, max?: string) {
  const from = toMonth(iso)
  const delta = (target.year - from.year) * 12 + target.month - from.month
  return clampIsoToRange(addMonthsIso(iso, delta), min, max)
}

/** The ends may come in either order, so an end before the anchor still paints a span. */
export function resolveRangeDayState(date: string, anchor: string, end: string): RangeDayState {
  if (!isIsoDate(anchor) || !isIsoDate(end)) {
    return 'none'
  }
  const from = anchor <= end ? anchor : end
  const to = anchor <= end ? end : anchor
  if (date < from || date > to) {
    return 'none'
  }
  if (from === to) {
    return 'single'
  }
  if (date === from) {
    return 'start'
  }
  return date === to ? 'end' : 'middle'
}

/**
 * Counts both ends. Compared in UTC because a local span across a DST switch is not a whole number of
 * days.
 */
export function countDaysInclusive(from: string, to: string): number {
  if (!isIsoDate(from) || !isIsoDate(to)) {
    return 0
  }
  const start = parseDateOnly(from)
  const end = parseDateOnly(to)
  const startUtc = Date.UTC(start.getFullYear(), start.getMonth(), start.getDate())
  const endUtc = Date.UTC(end.getFullYear(), end.getMonth(), end.getDate())
  return Math.abs(endUtc - startUtc) / 86_400_000 + 1
}

/** The selected day's month, otherwise today's, clamped to the bounds so it opens somewhere selectable. */
export function resolveInitialMonth(
  modelValue: string,
  min: string | undefined,
  max: string | undefined,
  todayIso: string,
): DatePickerMonth {
  if (isIsoDate(modelValue)) {
    return toMonth(modelValue)
  }
  return toMonth(clampIsoToRange(todayIso, min, max))
}

// Building an Intl formatter is far more expensive than using one, and a month grid formats 42 labels.
const formatterCache = new Map<string, Intl.DateTimeFormat>()

function getFormatter(locale: string, options: Intl.DateTimeFormatOptions): Intl.DateTimeFormat {
  const key = `${locale}|${JSON.stringify(options)}`
  let formatter = formatterCache.get(key)
  if (!formatter) {
    formatter = new Intl.DateTimeFormat(locale, options)
    formatterCache.set(key, formatter)
  }
  return formatter
}

function formatWith(iso: string, locale: string, options: Intl.DateTimeFormatOptions): string {
  return getFormatter(locale, options).format(parseDateOnly(iso))
}

/** Sunday-first weekday names, matching the app's calendar grid. */
export function buildWeekdayLabels(locale: string): string[] {
  const formatter = getFormatter(locale, { weekday: 'short' })
  // 2024-01-07 is a Sunday.
  return Array.from({ length: DAYS_PER_WEEK }, (_, index) =>
    formatter.format(new Date(2024, 0, 7 + index)),
  )
}

export function formatMonthLabel(year: number, month: number, locale: string): string {
  return getFormatter(locale, { year: 'numeric', month: 'long' }).format(
    new Date(year, month - 1, 1),
  )
}

export function formatMonthDayLabel(year: number, month: number, day: number, locale: string): string {
  return getFormatter(locale, { month: 'short', day: 'numeric' }).format(
    new Date(year, month - 1, day),
  )
}

/** Empty for an unset or unparseable value. */
export function formatFieldValue(modelValue: string, locale: string): string {
  if (!isIsoDate(modelValue)) {
    return ''
  }
  return formatDisplayDate(modelValue, locale)
}

/** The accessible name of a day button, so a screen reader reads more than a bare number. */
export function formatDayLabel(iso: string, locale: string): string {
  return formatWith(iso, locale, {
    year: 'numeric',
    month: 'long',
    day: 'numeric',
    weekday: 'long',
  })
}

export interface AnchorRect {
  top: number
  bottom: number
  left: number
  width: number
}

export interface PopoverSize {
  width: number
  height: number
}

export interface ViewportSize {
  width: number
  height: number
}

export interface PopoverPosition {
  top: number
  left: number
  placement: 'below' | 'above'
}

export function maxPopoverWidth(viewportWidth: number): number {
  return viewportWidth - POPOVER_VIEWPORT_MARGIN * 2
}

/** In viewport (fixed) coordinates; flips above the field when the space below is too small. */
export function resolvePopoverPosition(
  anchor: AnchorRect,
  popover: PopoverSize,
  viewport: ViewportSize,
): PopoverPosition {
  const rightmostLeft = viewport.width - popover.width - POPOVER_VIEWPORT_MARGIN
  const left = Math.max(POPOVER_VIEWPORT_MARGIN, Math.min(anchor.left, rightmostLeft))

  const belowTop = anchor.bottom + POPOVER_ANCHOR_GAP
  const aboveTop = anchor.top - POPOVER_ANCHOR_GAP - popover.height
  const fitsBelow = belowTop + popover.height <= viewport.height - POPOVER_VIEWPORT_MARGIN
  const fitsAbove = aboveTop >= POPOVER_VIEWPORT_MARGIN

  if (!fitsBelow && fitsAbove) {
    return { top: aboveTop, left, placement: 'above' }
  }

  const lowestTop = viewport.height - POPOVER_VIEWPORT_MARGIN - popover.height
  return {
    top: Math.max(POPOVER_VIEWPORT_MARGIN, Math.min(belowTop, lowestTop)),
    left,
    placement: 'below',
  }
}
