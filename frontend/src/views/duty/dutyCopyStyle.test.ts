import { describe, expect, it } from 'vitest'
import en from '@/i18n/messages/en'
import ko from '@/i18n/messages/ko'

describe('duty copy style', () => {
  it.each(Object.entries({ ko, en }))('%s confirmations ask a question that names the target', (_locale, messages) => {
    const duty = (messages as unknown as { duty: Record<string, any> }).duty
    for (const title of [
      duty.dday.messages.deleteTitle,
      duty.schedule.messages.deleteTitle,
      duty.untagConfirm.title,
      duty.todo.messages.deleteTitle,
      duty.todo.messages.untagTitle,
    ]) {
      expect(title).toEqual(expect.stringMatching(/\?$/))
    }
    for (const message of [
      duty.dday.messages.deleteConfirm,
      duty.schedule.messages.deleteConfirm,
      duty.untagConfirm.message,
      duty.todo.messages.deleteConfirm,
      duty.todo.messages.untagConfirm,
    ]) {
      expect(message).toContain('"{title}"')
    }
  })
})
