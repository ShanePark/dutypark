import { describe, expect, it } from 'vitest'
import en from './messages/en'
import ko from './messages/ko'

const locales: [string, typeof ko | typeof en][] = [['ko', ko], ['en', en]]

function keyPaths(value: unknown, prefix = ''): string[] {
  if (typeof value !== 'object' || value === null) return [prefix]
  return Object.entries(value as Record<string, unknown>)
    .flatMap(([key, child]) => keyPaths(child, prefix ? `${prefix}.${key}` : key))
    .sort()
}

function stringLeaves(value: unknown, path: string): Array<[string, string]> {
  if (typeof value === 'string') return [[path, value]]
  if (typeof value !== 'object' || value === null) return []
  return Object.entries(value as Record<string, unknown>).flatMap(([key, child]) => stringLeaves(child, `${path}.${key}`))
}

describe('admin moderation translations', () => {
  it('words a wait or handling time under a minute naturally', () => {
    expect(ko.admin.reports.row.waitingJustNow).toBe('방금 접수')
    expect(ko.admin.reports.row.handledJustNow).toBe('접수 직후 종결')
    expect(en.admin.reports.row.waitingJustNow).toBe('Just reported')
    expect(en.admin.reports.row.handledJustNow).toBe('Closed right away')
  })

  it('calls the photo action 프로필 사진 제거 everywhere in admin copy', () => {
    const leaves = stringLeaves(ko.admin, 'admin').filter(([, value]) => value.includes('프로필 사진'))
    expect(leaves.length).toBeGreaterThan(0)
    for (const [path, value] of leaves) expect(value, path).not.toContain('프로필 사진 삭제')
  })

  it.each(locales)('defines the report queue copy in %s', (_locale, messages) => {
    const reports = messages.admin.reports
    expect(reports.count).toContain('{filter}')
    expect(reports.count).toContain('{count}')
    expect(reports.pagination).toContain('{total}')
    expect(reports.paginationPrevious).toBeTruthy()
    expect(reports.paginationNext).toBeTruthy()
    expect(reports.row.reportedMember).toContain('{name}')
    expect(reports.row.reporter).toContain('{name}')
    expect(reports.row.waiting).toContain('{elapsed}')
    expect(reports.empty.open).toBeTruthy()
    expect(reports.detail.sameTarget.title).toContain('{count}')
    expect(reports.detail.decision.includeSameTarget).toContain('{count}')
    expect(reports.confirm.resolveMessageWithSameTarget).toContain('{count}')
    expect(reports.confirm.dismissMessageWithSameTarget).toContain('{count}')
    expect(reports.detail.targetDeleted).toBeTruthy()
  })

  it('uses the decided admin terms for report statuses and actions', () => {
    expect(ko.admin.reports.status).toEqual({
      open: '대기',
      resolved: '조치 완료',
      dismissed: '조치 없음',
      canceled: '신고자 철회',
    })
    expect(ko.admin.reports.detail.actions.resolve).toBe('조치 후 종결')
    expect(ko.admin.reports.detail.actions.dismiss).toBe('조치 없이 종결')
    expect(ko.admin.reports.action.recordOnly).toBe('경고/기록')
    expect(ko.admin.reports.detail.changeDecision.open).toBe('결정 변경')
  })

  it.each(locales)('defines the inquiry queue copy in %s', (_locale, messages) => {
    const inquiries = messages.admin.inquiries
    expect(inquiries.totalInquiries).toContain('{count}')
    expect(inquiries.detail.replyHint).toBeTruthy()
    expect(inquiries.detail.actions.copyEmail).toBeTruthy()
    expect(inquiries.detail.actions.markClosed).toBeTruthy()
    expect(inquiries.detail.actions.reopen).toBeTruthy()
  })

  it.each(locales)('names the suspension action and its confirmations in %s', (_locale, messages) => {
    const suspension = messages.admin.memberDetail.suspension
    expect(suspension.statusBadge.suspended).toBeTruthy()
    expect(suspension.suspendConfirm).toContain('{name}')
    expect(suspension.unsuspendConfirm).toContain('{name}')
    expect(suspension.suspendSuccess).toContain('{name}')
    expect(suspension.unsuspendSuccess).toContain('{name}')
    expect(messages.admin.memberDetail.suspendDialog.reasonTooLong).toBeTruthy()
  })

  it('asks to lift a suspension in the same style as the suspend dialog', () => {
    const suspension = ko.admin.memberDetail.suspension
    expect(suspension.unsuspendConfirm).toBe('"{name}" 회원의 계정 정지를 해제할까요?')
    expect(ko.admin.memberDetail.suspendDialog.title).toBe('"{name}" 회원의 계정을 정지할까요?')
  })

  it('does not claim the member had no photo when none was kept from report time', () => {
    // Reports made before snapshot photos were stored cannot tell "no photo" from "not kept".
    expect(ko.admin.reports.detail.photo.noSnapshot).toBe('보관된 신고 시점 사진이 없습니다')
    expect(en.admin.reports.detail.photo.noSnapshot).toBe('No photo from the time of the report was kept')
  })

  it('names the calendar link the same way in the member drawer and the report detail', () => {
    expect(ko.admin.reports.detail.targetLink.calendar).toBe(ko.admin.memberDetail.actions.viewSchedule)
    expect(en.admin.reports.detail.targetLink.calendar).toBe(en.admin.memberDetail.actions.viewSchedule)
  })

  it('keeps the ko and en admin namespaces in sync', () => {
    expect(keyPaths(en.admin)).toEqual(keyPaths(ko.admin))
  })

  // The shared copy style (docs/design/shared-i18n.md) plus the admin-specific spacing and request forms.
  const koAdminRules: Array<[RegExp, string]> = [
    [/하시겠습니까\?/, 'use ~할까요?'],
    [/해주세요|하세요/, 'ask with ~해 주세요'],
    [/는데 (실패|오류)/, 'use 는 데'],
    [/할일|진행중|변경사항|이번달|로딩중/, 'use the standard spacing'],
    [/\.\.\./, 'use the single ellipsis character'],
  ]

  it('ko admin strings follow the copy style', () => {
    for (const [path, value] of stringLeaves(ko.admin, 'admin')) {
      for (const [pattern, rule] of koAdminRules) {
        expect(value, `${path}: ${rule}`).not.toMatch(pattern)
      }
    }
  })

  it('en admin strings use the single ellipsis character', () => {
    for (const [path, value] of stringLeaves(en.admin, 'admin')) {
      expect(value, path).not.toMatch(/\.\.\./)
    }
  })
})
