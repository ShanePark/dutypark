import { describe, expect, it } from 'vitest'
import en from '@/i18n/messages/en'
import ko from '@/i18n/messages/ko'

// Stream F's namespaces follow the shared copy style (docs/design/shared-i18n.md).
const namespaces = ['common', 'errors'] as const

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
  [/할일|진행중|변경사항|이번달|로딩중/, 'use the standard spacing'],
  [/\.\.\./, 'use the single ellipsis character'],
  [/[“”‘’]/, 'quote names with straight double quotes'],
  [/\[\{\w+\}\]/, 'quote names with straight double quotes'],
]

describe('common and errors copy style', () => {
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
      expect(value, `${path}: quote names with straight double quotes`).not.toMatch(/[“”‘’]|\[\{\w+\}\]/)
    }
  })

  it('names the discard confirmation with spaced 변경 사항', () => {
    expect(ko.common.unsavedChanges).toEqual({
      title: '변경 사항을 버릴까요?',
      message: '저장하지 않은 변경 사항이 사라집니다.',
      discard: '변경 사항 버리기',
    })
  })
})
