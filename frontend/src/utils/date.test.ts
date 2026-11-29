import { describe, expect, it, vi } from 'vitest'
import {
  formatDateNumeric,
  formatDateOnly,
  formatDateRange,
  formatDateTime,
  formatDisplayDate,
  formatDisplayDateRange,
  formatDisplayDateTime,
  formatDisplayTime,
  parseDateOnly,
} from './date'

describe('date utils', () => {
  it('formats local dates as YYYY-MM-DD without UTC conversion', () => {
    const date = new Date(2026, 3, 6, 8, 30)

    expect(formatDateOnly(date)).toBe('2026-04-06')
  })

  it('parses date-only strings at local midnight', () => {
    const date = parseDateOnly('2026-04-06')

    expect(date.getFullYear()).toBe(2026)
    expect(date.getMonth()).toBe(3)
    expect(date.getDate()).toBe(6)
    expect(date.getHours()).toBe(0)
    expect(date.getMinutes()).toBe(0)
  })

  it('formats date-only strings without UTC drift in numeric form', () => {
    expect(formatDateNumeric('2026-04-06')).toBe('2026/4/6')
  })

  it('omits midnight from date-only schedule ranges', () => {
    const formatted = formatDateRange('2026-08-22T00:00', '2026-08-22T00:00')

    expect(formatted).not.toContain('00:00')
    expect(formatted).toContain('2026')
  })

  it('keeps a specified start time in schedule ranges', () => {
    const start = '2026-08-22T09:30'
    const formatted = formatDateRange(start, '2026-08-22T00:00')

    expect(formatted).toBe(formatDateTime(start))
  })

  it('treats an input midnight as midnight when Intl formats it as 24:00', () => {
    const nativeDateTimeFormat = Intl.DateTimeFormat
    const dateTimeFormat = vi.spyOn(Intl, 'DateTimeFormat')

    dateTimeFormat.mockImplementation(function (locales, options) {
      if (options?.hour === '2-digit' && options.minute === '2-digit' && !options.year) {
        return { format: () => '24:00' } as unknown as Intl.DateTimeFormat
      }

      return new nativeDateTimeFormat(locales, options)
    } as typeof Intl.DateTimeFormat)

    try {
      const start = '2026-08-22T09:30'

      expect(formatDateRange(start, '2026-08-22T00:00')).toBe(formatDateTime(start))
    } finally {
      dateTimeFormat.mockRestore()
    }
  })
})

describe('display date formats (A7)', () => {
  it('shows a date with the weekday in the given language', () => {
    expect(formatDisplayDate('2026-04-08', 'ko')).toBe('2026.04.08 (수)')
    expect(formatDisplayDate('2026-04-08', 'en')).toBe('2026.04.08 (Wed)')
    expect(formatDisplayDate(new Date(2026, 0, 4, 23, 30), 'ko')).toBe('2026.01.04 (일)')
  })

  it('reads date-only strings as local days and datetimes in local time', () => {
    expect(formatDisplayDate('2026-12-31', 'en')).toBe('2026.12.31 (Thu)')
    expect(formatDisplayDate('2026-04-08T23:59', 'ko')).toBe('2026.04.08 (수)')
  })

  it('shows times as hours and minutes, never seconds', () => {
    expect(formatDisplayTime('2026-04-08T09:05:30')).toBe('09:05')
    expect(formatDisplayTime(new Date(2026, 3, 8, 21, 7, 45))).toBe('21:07')
    expect(formatDisplayTime('09:00:00')).toBe('09:00')
  })

  it('joins the date and the time', () => {
    expect(formatDisplayDateTime('2026-04-08T09:00:00', 'ko')).toBe('2026.04.08 (수) 09:00')
    expect(formatDisplayDateTime(new Date(2026, 3, 8, 18, 30), 'en')).toBe('2026.04.08 (Wed) 18:30')
  })

  it('never shows an unparseable value raw', () => {
    expect(formatDisplayDate('', 'ko')).toBe('')
    expect(formatDisplayDate('not-a-date', 'ko')).toBe('')
    expect(formatDisplayTime('later')).toBe('')
    expect(formatDisplayDateTime('2026-99-99Tnope', 'ko')).toBe('')
  })

  describe('formatDisplayDateRange', () => {
    it('shows one date for a single day or a missing end', () => {
      expect(formatDisplayDateRange('2026-04-08', '2026-04-08', { locale: 'ko' })).toBe('2026.04.08 (수)')
      expect(formatDisplayDateRange('2026-04-08', undefined, { locale: 'ko' })).toBe('2026.04.08 (수)')
    })

    it('spans days with both dates', () => {
      expect(formatDisplayDateRange('2026-04-08', '2026-04-10', { locale: 'ko' }))
        .toBe('2026.04.08 (수) ~ 2026.04.10 (금)')
    })

    it('keeps the date once and only the end time on the same day', () => {
      expect(formatDisplayDateRange('2026-04-08T09:00', '2026-04-08T10:30', { locale: 'ko' }))
        .toBe('2026.04.08 (수) 09:00 ~ 10:30')
    })

    it('shows both datetimes across days', () => {
      expect(formatDisplayDateRange('2026-04-08T22:00', '2026-04-09T06:00', { locale: 'en' }))
        .toBe('2026.04.08 (Wed) 22:00 ~ 2026.04.09 (Thu) 06:00')
    })

    it('treats midnight as no time, the way schedules store it', () => {
      expect(formatDisplayDateRange('2026-04-08T00:00', '2026-04-08T00:00', { locale: 'ko' })).toBe('2026.04.08 (수)')
      expect(formatDisplayDateRange('2026-04-08T00:00', '2026-04-10T00:00', { locale: 'ko' }))
        .toBe('2026.04.08 (수) ~ 2026.04.10 (금)')
      expect(formatDisplayDateRange('2026-04-08T09:00', '2026-04-08T00:00', { locale: 'ko' })).toBe('2026.04.08 (수) 09:00')
    })

    it('shows a start time with no end time once', () => {
      expect(formatDisplayDateRange('2026-04-08T09:00', '2026-04-08T09:00', { locale: 'ko' })).toBe('2026.04.08 (수) 09:00')
    })

    it('drops every time for an all-day range', () => {
      expect(formatDisplayDateRange('2026-04-08T09:00', '2026-04-08T18:00', { allDay: true, locale: 'ko' }))
        .toBe('2026.04.08 (수)')
      expect(formatDisplayDateRange('2026-04-08T09:00', '2026-04-09T18:00', { allDay: true, locale: 'en' }))
        .toBe('2026.04.08 (Wed) ~ 2026.04.09 (Thu)')
    })
  })
})
