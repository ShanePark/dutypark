// Mirrors the server limit, which counts UTF-16 code units — the same unit as String.length.
export const SCHEDULE_DESCRIPTION_MAX_LENGTH = 5000

export function isScheduleDescriptionTooLong(description: string): boolean {
  return description.length > SCHEDULE_DESCRIPTION_MAX_LENGTH
}
