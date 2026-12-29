import { describe, expect, it } from 'vitest'
import searchResultModalSource from './SearchResultModal.vue?raw'
import ko from '@/i18n/messages/ko'
import en from '@/i18n/messages/en'

describe('SearchResultModal', () => {
  it('uses native buttons with visible keyboard focus for date navigation', () => {
    expect(searchResultModalSource).toMatch(/<button\s+v-for="result in results"[^>]*type="button"[^>]*@click="emit\('goToDate', result\)"/)
    expect(searchResultModalSource).toContain('.result-item:focus-visible')
  })

  it('wraps long queries separately from the count and allows expanding the two-line preview', () => {
    expect(searchResultModalSource).toContain('wrap-anywhere')
    expect(searchResultModalSource).toContain("'line-clamp-2'")
    expect(searchResultModalSource).toContain('duty.search.resultCount')
    expect(searchResultModalSource).toContain(':aria-expanded="queryExpanded"')
    expect(searchResultModalSource).toContain('duty.search.expandQuery')
    expect(searchResultModalSource).toContain('duty.search.collapseQuery')
  })

  it('shows result dates in the shared display format', () => {
    expect(searchResultModalSource).toContain("import { formatDisplayDateRange } from '@/utils/date'")
    expect(searchResultModalSource).toContain('formatDisplayDateRange(result.startDateTime, result.endDateTime)')
    expect(searchResultModalSource).not.toMatch(/\bformatDateRange\(/)
  })

  it.each(Object.entries({ ko, en }))('%s shows the search hint only once', (_locale, messages) => {
    expect(searchResultModalSource.match(/duty\.search\.emptyQuery/g)).toHaveLength(1)
    expect(messages.duty.search.placeholder).not.toBe(messages.duty.search.emptyQuery)
  })

  it('focuses the query field when opened without a query', () => {
    expect(searchResultModalSource).toContain('ref="queryInput"')
    expect(searchResultModalSource).toMatch(/if \(!props\.query\) \{\s*await nextTick\(\)\s*queryInput\.value\?\.focus\(\)/)
  })
})
