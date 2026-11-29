import { getCurrentLocale } from '@/i18n'

/**
 * Extract date part from ISO datetime string (YYYY-MM-DD)
 */
export function extractDatePart(dateTimeStr: string): string {
  return dateTimeStr.split('T')[0] ?? dateTimeStr
}

/**
 * Format a Date as a local YYYY-MM-DD string.
 */
export function formatDateOnly(date: Date): string {
  const year = date.getFullYear()
  const month = String(date.getMonth() + 1).padStart(2, '0')
  const day = String(date.getDate()).padStart(2, '0')
  return `${year}-${month}-${day}`
}

/**
 * Format a date-only value as YYYY/M/D without UTC drift.
 */
export function formatDateNumeric(dateStr: string): string {
  const date = /^\d{4}-\d{2}-\d{2}$/.test(dateStr)
    ? parseDateOnly(dateStr)
    : new Date(dateStr)

  return `${date.getFullYear()}/${date.getMonth() + 1}/${date.getDate()}`
}

/**
 * Parse a YYYY-MM-DD string as a local date to avoid UTC drift.
 */
export function parseDateOnly(dateStr: string): Date {
  const [yearPart = '0', monthPart = '1', dayPart = '1'] = dateStr.split('-')
  const year = Number(yearPart)
  const month = Number(monthPart)
  const day = Number(dayPart)
  return new Date(year, month - 1, day)
}

function getLocale() {
  return getCurrentLocale()
}

const formatters = new Map<string, Intl.DateTimeFormat>()

function formatWithLocale(date: Date, options: Intl.DateTimeFormatOptions): string {
  const locale = getLocale()
  const key = `${locale}:${JSON.stringify(options)}`
  let formatter = formatters.get(key)
  if (!formatter) {
    // Reuse the few display styles within a render, then release them so later
    // renders pick up changes to the system's default timezone as well.
    if (formatters.size === 0) queueMicrotask(() => formatters.clear())
    formatter = new Intl.DateTimeFormat(locale, options)
    formatters.set(key, formatter)
  }
  return formatter.format(date)
}

/**
 * Format datetime to ISO-like format (YYYY-MM-DD HH:mm)
 */
export function formatDateTime(dateTimeStr: string): string {
  const date = new Date(dateTimeStr)
  return formatWithLocale(date, {
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  })
}

/**
 * Format a datetime for display, omitting midnight because it represents no time.
 */
function formatDateTimeOrDate(dateTimeStr: string): string {
  const time = (dateTimeStr.split('T')[1] ?? '').slice(0, 5)
  if (!time || time === '00:00') {
    return formatWithLocale(new Date(dateTimeStr), {
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
    })
  }
  return formatDateTime(dateTimeStr)
}

/**
 * Format date range for display.
 * If a datetime has no time, its date is shown without a midnight time.
 */
export function formatDateRange(start: string, end: string): string {
  const startDate = new Date(start)
  const endDate = new Date(end)

  const startStr = formatDateTimeOrDate(start)

  if (startDate.toDateString() === endDate.toDateString()) {
    const endInputTime = (end.split('T')[1] ?? '').slice(0, 5)
    if (!endInputTime || endInputTime === '00:00') {
      return startStr
    }

    const endTime = formatWithLocale(endDate, {
      hour: '2-digit',
      minute: '2-digit',
      hour12: false,
    })
    return `${startStr} ~ ${endTime}`
  }

  return `${startStr} ~ ${formatDateTimeOrDate(end)}`
}

/**
 * Format a date with the active locale.
 * Optionally includes time if the input contains time information.
 */
export function formatDateKorean(dateStr: string): string {
  // Date-only values should not show time.
  // This avoids timezone drift where UTC midnight becomes local morning time.
  if (/^\d{4}-\d{2}-\d{2}$/.test(dateStr)) {
    return formatWithLocale(parseDateOnly(dateStr), {
      year: 'numeric',
      month: 'long',
      day: 'numeric',
    })
  }

  const date = new Date(dateStr)
  const hours = date.getHours()
  const minutes = date.getMinutes()

  if (hours === 0 && minutes === 0) {
    return formatWithLocale(date, {
      year: 'numeric',
      month: 'long',
      day: 'numeric',
    })
  }
  return formatWithLocale(date, {
    year: 'numeric',
    month: 'long',
    day: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  })
}

const DATE_ONLY_PATTERN = /^\d{4}-\d{2}-\d{2}$/
const TIME_ONLY_PATTERN = /^(\d{2}):(\d{2})(?::\d{2}(?:\.\d+)?)?$/

type DisplayValue = string | Date

function toDisplayDate(value: DisplayValue): Date | null {
  if (value instanceof Date) return Number.isNaN(value.getTime()) ? null : value
  if (!value) return null
  const date = DATE_ONLY_PATTERN.test(value) ? parseDateOnly(value) : new Date(value)
  return Number.isNaN(date.getTime()) ? null : date
}

function pad2(value: number): string {
  return String(value).padStart(2, '0')
}

const weekdayFormatters = new Map<string, Intl.DateTimeFormat>()

// The weekday comes from the local day number and is formatted in UTC, so a cached
// formatter can never disagree with getDate() after the default timezone changes.
function formatWeekday(date: Date, locale: string): string {
  let formatter = weekdayFormatters.get(locale)
  if (!formatter) {
    formatter = new Intl.DateTimeFormat(locale, { weekday: 'short', timeZone: 'UTC' })
    weekdayFormatters.set(locale, formatter)
  }
  // 2024-01-07 is a Sunday, matching getDay() === 0.
  return formatter.format(new Date(Date.UTC(2024, 0, 7 + date.getDay())))
}

/**
 * The app's display date (A7): `2026.04.08 (수)` / `2026.04.08 (Wed)`. The weekday follows
 * the app language; an unparseable value shows nothing rather than the raw string.
 */
export function formatDisplayDate(value: DisplayValue, locale: string = getLocale()): string {
  const date = toDisplayDate(value)
  if (!date) return ''
  const day = `${date.getFullYear()}.${pad2(date.getMonth() + 1)}.${pad2(date.getDate())}`
  return `${day} (${formatWeekday(date, locale)})`
}

/** The app's display time: `09:00`, never seconds. Also accepts a bare `HH:mm[:ss]` value. */
export function formatDisplayTime(value: DisplayValue): string {
  if (typeof value === 'string') {
    const timeOnly = TIME_ONLY_PATTERN.exec(value)
    if (timeOnly) return `${timeOnly[1]}:${timeOnly[2]}`
  }
  const date = toDisplayDate(value)
  if (!date) return ''
  return `${pad2(date.getHours())}:${pad2(date.getMinutes())}`
}

/** `2026.04.08 (수) 09:00`. */
export function formatDisplayDateTime(value: DisplayValue, locale: string = getLocale()): string {
  const date = toDisplayDate(value)
  if (!date) return ''
  return `${formatDisplayDate(date, locale)} ${formatDisplayTime(date)}`
}

function hasDisplayTime(value: DisplayValue, date: Date): boolean {
  if (typeof value === 'string' && DATE_ONLY_PATTERN.test(value)) return false
  // A schedule has no "has a time" flag: midnight means it carries no time at all.
  return date.getHours() !== 0 || date.getMinutes() !== 0
}

/**
 * A display range: one date for a single day, the end time alone when it shares the start's
 * day, and both ends otherwise. Midnight reads as "no time", and `allDay` drops every time.
 */
export function formatDisplayDateRange(
  start: DisplayValue,
  end?: DisplayValue | null,
  options: { allDay?: boolean; locale?: string } = {},
): string {
  const locale = options.locale ?? getLocale()
  const startDate = toDisplayDate(start)
  if (!startDate) return ''

  const startHasTime = !options.allDay && hasDisplayTime(start, startDate)
  const startText = startHasTime
    ? formatDisplayDateTime(startDate, locale)
    : formatDisplayDate(startDate, locale)

  const endDate = end == null ? null : toDisplayDate(end)
  if (!endDate || endDate.getTime() === startDate.getTime()) return startText

  const endHasTime = !options.allDay && hasDisplayTime(end!, endDate)
  if (startDate.toDateString() === endDate.toDateString()) {
    return endHasTime ? `${startText} ~ ${formatDisplayTime(endDate)}` : startText
  }

  const endText = endHasTime
    ? formatDisplayDateTime(endDate, locale)
    : formatDisplayDate(endDate, locale)
  return `${startText} ~ ${endText}`
}
