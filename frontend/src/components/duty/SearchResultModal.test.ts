import { describe, expect, it } from 'vitest'
import searchResultModalSource from './SearchResultModal.vue?raw'
import ko from '@/i18n/messages/ko'
import en from '@/i18n/messages/en'

describe('SearchResultModal', () => {
  it('shows result dates in the shared display format (A7)', () => {
    expect(searchResultModalSource).toContain("import { formatDisplayDateRange } from '@/utils/date'")
    expect(searchResultModalSource).toContain('formatDisplayDateRange(result.startDateTime, result.endDateTime)')
    expect(searchResultModalSource).not.toMatch(/\bformatDateRange\(/)
  })

  it.each(Object.entries({ ko, en }))('%s shows the search hint only once (B4)', (_locale, messages) => {
    expect(searchResultModalSource.match(/duty\.search\.emptyQuery/g)).toHaveLength(1)
    expect(messages.duty.search.placeholder).not.toBe(messages.duty.search.emptyQuery)
  })

  it('focuses the query field when opened without a query', () => {
    expect(searchResultModalSource).toContain('ref="queryInput"')
    expect(searchResultModalSource).toMatch(/if \(!props\.query\) \{\s*await nextTick\(\)\s*queryInput\.value\?\.focus\(\)/)
  })
})
