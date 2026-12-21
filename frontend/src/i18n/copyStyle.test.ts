import { describe, expect, it } from 'vitest'
import ko from './messages/ko'

// The copy style of every web and iOS string. Both apps are generated from shared/i18n/messages,
// so checking the source covers the web bundles and every iOS catalog.

type Entry = { ko: string; en: string }
type Rule = { rule: string; pattern: RegExp; bad: string[]; good: string[] }

const files = import.meta.glob('../../../shared/i18n/messages/*.json', { import: 'default', eager: true }) as Record<
  string,
  Record<string, Entry>
>
const entries = Object.values(files).flatMap(file => Object.entries(file))

// Placeholder names are code, not copy: `{todoTitle}` must not count as "todo".
const copyOf = (text: string) => text.replace(/\{\w+(?::\w+)?\}/g, '{}')
const breaks = ({ pattern }: Rule, text: string) => pattern.test(copyOf(text))

const bothRules: Rule[] = [
  {
    rule: 'use the single ellipsis character …',
    pattern: /\.\.\./,
    bad: ['Loading...'],
    good: ['Loading…'],
  },
  {
    rule: 'use straight quotes and apostrophes',
    pattern: /[“”‘’「」]/,
    bad: ['“{name}”', 'Couldn’t save'],
    good: ['"{name}"', "Couldn't save"],
  },
  {
    rule: 'quote names with straight double quotes, not brackets',
    pattern: /\[\{\}\]/,
    bad: ['[{name}]'],
    good: ['"{name}"'],
  },
]

const koRules: Rule[] = [
  ...bothRules,
  {
    rule: 'confirm with ~할까요?',
    pattern: /시겠습니까/,
    bad: ['삭제하시겠습니까?'],
    good: ['삭제할까요?'],
  },
  {
    rule: 'write 해 주세요 and 해 보세요 with a space',
    pattern: /[가-힣]주세요|해보세요/,
    bad: ['확인해주세요', '알려주세요', '시도해보세요'],
    good: ['확인해 주세요', '알려 주세요', '시도해 보세요'],
  },
  {
    rule: 'use the standard spacing',
    pattern: /할일|진행중|로딩중|이번달|전체공개|변경사항|친구관리/,
    bad: ['할일', '진행중', '로딩중', '이번달', '전체공개', '변경사항', '친구관리'],
    good: ['할 일', '진행 중', '로딩 중', '이번 달', '전체 공개', '변경 사항', '친구 관리'],
  },
  {
    rule: 'say 할 일, not TODO',
    pattern: /to-?do/i,
    bad: ['TODO 추가', 'To-do 추가'],
    good: ['"{todoTitle}" 할 일'],
  },
  {
    rule: 'attach 님 to the name',
    pattern: /\{\} 님/,
    bad: ['{name} 님'],
    good: ['{name}님'],
  },
]

const enRules: Rule[] = [
  ...bothRules,
  {
    rule: 'write to-do',
    pattern: /\btodos?\b|\bto dos\b|^to do$/i,
    bad: ['Add Todo', 'todos', 'To dos', 'To do'],
    good: ['Add to-do', 'To-do', 'to-dos', 'What to do next', '"{todoTitle}"'],
  },
  {
    rule: "write errors as Couldn't …",
    pattern: /\b(?:failed to|unable to|could not)\b/i,
    bad: ['Failed to save', 'Unable to save', 'Could not save'],
    good: ["Couldn't save"],
  },
  {
    rule: 'write sign in and sign out',
    pattern: /\blog(?:ged|ging)?[ -]?(?:in|out)\b/i,
    bad: ['Log in', 'Login', 'Logged out'],
    good: ['Sign in', 'Sign-in method', 'Signed out'],
  },
]

describe('copy style', () => {
  it('reads every message file', () => {
    expect(entries.length).toBeGreaterThan(2000)
  })

  describe.each([
    ['ko', koRules],
    ['en', enRules],
  ] as const)('%s', (locale, rules) => {
    it.each(rules)('$rule', (rule) => {
      const broken = entries.filter(([, entry]) => breaks(rule, entry[locale])).map(([id, entry]) => `${id}: ${entry[locale]}`)
      expect(broken).toEqual([])
    })

    it.each(rules)('detects: $rule', (rule) => {
      expect(rule.bad.filter(text => !breaks(rule, text))).toEqual([])
      expect(rule.good.filter(text => breaks(rule, text))).toEqual([])
    })
  })

  it('names the discard confirmation with spaced 변경 사항', () => {
    expect(ko.common.unsavedChanges).toEqual({
      title: '변경 사항을 버릴까요?',
      message: '저장하지 않은 변경 사항이 사라집니다.',
      discard: '변경 사항 버리기',
    })
  })
})
