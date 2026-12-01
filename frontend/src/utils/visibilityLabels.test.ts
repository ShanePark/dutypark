import { describe, expect, it } from 'vitest'
import ko from '@/i18n/messages/ko'
import en from '@/i18n/messages/en'

/**
 * Calendar visibility (My info) and schedule visibility name the same four audiences,
 * so both selectors show the same labels in every language.
 */
const EXPECTED = {
  ko: { public: '전체 공개', friends: '친구 공개', family: '가족 공개', private: '비공개' },
  en: { public: 'Public', friends: 'Friends', family: 'Family', private: 'Private' },
} as const

describe.each([
  { locale: 'ko', messages: ko },
  { locale: 'en', messages: en },
] as const)('visibility labels ($locale)', ({ locale, messages }) => {
  it.each(['public', 'friends', 'family', 'private'] as const)('%s matches across calendar and schedule visibility', (option) => {
    expect(messages.visibility.labels[option]).toBe(EXPECTED[locale][option])
    expect(messages.member.visibility.options[option].label).toBe(EXPECTED[locale][option])
  })
})
