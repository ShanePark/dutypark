import { afterEach, describe, expect, it } from 'vitest'
import { parseNotificationTimestamp } from './notificationTime'

const originalTimezone = process.env.TZ

afterEach(() => {
  if (originalTimezone === undefined) delete process.env.TZ
  else process.env.TZ = originalTimezone
})

describe('parseNotificationTimestamp', () => {
  it.each(['UTC', 'America/Los_Angeles', 'Asia/Seoul'])(
    'reads an offsetless value as Asia/Seoul wall time when the client is in %s',
    timezone => {
      process.env.TZ = timezone
      expect(parseNotificationTimestamp('2026-12-13T09:00:00').toISOString()).toBe('2026-12-13T00:00:00.000Z')
      expect(parseNotificationTimestamp('2026-12-13T09:00:00.123456').toISOString()).toBe('2026-12-13T00:00:00.123Z')
      expect(parseNotificationTimestamp('2026-12-13T09:00').toISOString()).toBe('2026-12-13T00:00:00.000Z')
    },
  )

  it('preserves an explicit offset', () => {
    process.env.TZ = 'America/Los_Angeles'
    expect(parseNotificationTimestamp('2026-12-13T09:00:00Z').toISOString()).toBe('2026-12-13T09:00:00.000Z')
    expect(parseNotificationTimestamp('2026-12-13T09:00:00.5z').toISOString()).toBe('2026-12-13T09:00:00.500Z')
    expect(parseNotificationTimestamp('2026-12-13T09:00:00+01:00').toISOString()).toBe('2026-12-13T08:00:00.000Z')
    expect(parseNotificationTimestamp('2026-12-13T09:00:00-0500').toISOString()).toBe('2026-12-13T14:00:00.000Z')
  })
})
