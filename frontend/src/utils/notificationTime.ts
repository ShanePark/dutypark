const EXPLICIT_OFFSET = /(?:[zZ]|[+-]\d{2}:?\d{2})$/

/**
 * The server stores and exposes notification times as Asia/Seoul wall time without an offset,
 * so pin offsetless values to +09:00 instead of letting the client's timezone reinterpret them.
 */
export function parseNotificationTimestamp(value: string): Date {
  return new Date(EXPLICIT_OFFSET.test(value) ? value : `${value}+09:00`)
}
