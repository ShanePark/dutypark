import { describe, expect, it } from 'vitest'
import en from './messages/en'
import ko from './messages/ko'

describe('reporter-side moderation copy', () => {
  it('uses the decided reporter statuses and the 철회 wording', () => {
    const reports = ko.support.reports
    expect(reports.status).toEqual({ open: '접수됨', resolved: '조치 완료', dismissed: '조치 없음', canceled: '철회됨' })
    expect(reports.cancel.action).toBe('신고 철회')
    expect(reports.canceledAt).toBe('철회일')
    expect(JSON.stringify(reports)).not.toContain('취소')
    expect(en.support.reports.cancel.action).toBe('Withdraw report')
  })

  it.each([['ko', ko], ['en', en]] as const)('words the %s closed-report results like the review notifications', (_locale, messages) => {
    const items = messages.notifications.items
    expect(messages.support.reports.statusDescription.resolved).toBe(items.reportReviewedResolved.v1)
    expect(messages.support.reports.statusDescription.dismissed).toBe(items.reportReviewedDismissed.v1)
    expect(messages.support.reports.privacyNotice).toBeTruthy()
  })

  it('does not claim a terms breach was ruled out for every dismissal', () => {
    expect(ko.support.reports.statusDescription.dismissed).not.toContain('이용약관')
    expect(en.support.reports.statusDescription.dismissed).not.toContain('terms of service')
  })

  it('words the review notifications as decided, without naming actions', () => {
    const items = ko.notifications.items
    expect(items.reportReviewedResolved.v1).toBe('신고하신 내용을 검토해 조치했습니다.')
    expect(items.reportReviewedDismissed.v1).toBe('검토했지만 조치할 사항을 찾지 못했습니다.')
    expect(items.reportReviewedFallback.v1).toEqual(expect.any(String))
    expect(items.profileNameReset.v1).toBe('운영 정책에 따라 이름이 초기화되었습니다. 새 이름을 설정해 주세요.')
    for (const key of ['reportReviewedResolved', 'reportReviewedDismissed', 'reportReviewedFallback', 'profileNameReset'] as const) {
      expect(en.notifications.items[key].v1).toEqual(expect.any(String))
      expect(en.notifications.items[key].v1).not.toContain('{')
    }
  })
})
