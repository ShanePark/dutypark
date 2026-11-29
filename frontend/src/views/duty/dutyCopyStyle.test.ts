import { describe, expect, it } from 'vitest'
import en from '@/i18n/messages/en'
import ko from '@/i18n/messages/ko'

// Stream A's namespaces follow the shared copy style (docs/design/shared-i18n.md).
const namespaces = ['duty', 'report', 'visibility', 'dutyAbbreviation'] as const

function collect(value: unknown, path: string, out: Array<[string, string]>) {
  if (typeof value === 'string') {
    out.push([path, value])
  } else if (value && typeof value === 'object') {
    for (const [key, child] of Object.entries(value)) collect(child, `${path}.${key}`, out)
  }
}

function strings(messages: Record<string, unknown>): Array<[string, string]> {
  const out: Array<[string, string]> = []
  for (const namespace of namespaces) collect(messages[namespace], namespace, out)
  return out
}

const koRules: Array<[RegExp, string]> = [
  [/하시겠습니까\?/, 'use ~할까요?'],
  [/해주세요|알려주세요/, 'use 해 주세요'],
  [/할일|진행중|전체공개|변경사항/, 'use the standard spacing'],
  [/\.\.\./, 'use the single ellipsis character'],
  [/[“”]/, 'quote names with straight double quotes'],
]

describe('duty copy style', () => {
  it('ko strings follow the shared copy style', () => {
    for (const [path, value] of strings(ko as Record<string, unknown>)) {
      for (const [pattern, rule] of koRules) {
        expect(value, `${path}: ${rule}`).not.toMatch(pattern)
      }
    }
  })

  it('en strings use the single ellipsis and straight quotes', () => {
    for (const [path, value] of strings(en as Record<string, unknown>)) {
      expect(value, `${path}: use the single ellipsis character`).not.toMatch(/\.\.\./)
      expect(value, `${path}: quote names with straight double quotes`).not.toMatch(/[“”]/)
    }
  })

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
