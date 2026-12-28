import { describe, expect, it } from 'vitest'
import { preparePolicyDocument, renderPolicyMarkdown } from './policyMarkdown'

const terms = { policyType: 'TERMS', effectiveDate: '2026-08-20', version: '1' } as const

describe('policy document navigation', () => {
  it('keeps the English disclaimer, date, introduction, numbered clauses and reference links in order', () => {
    const content = [
      'Dutypark Terms of Service', 'The original prevails.', 'Effective date: 2026-08-20',
      'Please review these terms.', '## Article 1 (Scope)', 'See [details][ref].',
      '## Article 11 (Appeals and Inquiries)', 'Terms of Service', '[ref]: /support',
    ].join('\n\n')
    const doc = preparePolicyDocument({ ...terms, content }, 'Terms of Service')
    expect(doc.preface).toBe('<p>The original prevails.</p>\n')
    expect(doc.date).toBe('Effective date: 2026-08-20')
    expect(doc.intro).toBe('<p>Please review these terms.</p>\n')
    expect(doc.articles).toEqual([
      { number: 'Article 1', title: '(Scope)', html: '<p>See <a href="/support">details</a>.</p>\n' },
      { number: 'Article 11', title: '(Appeals and Inquiries)', html: '<p>Terms of Service</p>\n' },
    ])
  })

  it('keeps privacy tables, numbers and line breaks after splitting Korean articles', () => {
    const content = [
      '# 개인정보 처리방침', '시행일: 2026-08-20', '## 제1조 수집 방법',
      '| Item | Method |\n| --- | --- |\n| Name | Form |', '## 제2조 보유 기간', 'One\nTwo',
    ].join('\n\n')
    const doc = preparePolicyDocument({ ...terms, policyType: 'PRIVACY', content }, '개인정보 처리방침')
    expect(doc.preface).toBe('')
    expect(doc.date).toBe('시행일: 2026-08-20')
    expect(doc.articles[0]).toMatchObject({ number: '제1조', title: '수집 방법' })
    expect(doc.articles[0]?.html).toContain('policy-table-cards')
    expect(doc.articles[1]?.html).toContain('One<br>Two')
  })

  it('retains unrelated titles and non-article headings while filtering unsafe content', () => {
    const content = [
      'Original Terms of Service', '## General notes', '## Article 3 [Link](javascript:alert)',
      '<script>bad()</script>', '## Article 4 <img src=x onerror="bad()">', '[safe label](javascript:bad)',
    ].join('\n\n')
    const doc = preparePolicyDocument({ ...terms, content }, 'Terms of Service')
    expect(doc.articles).toEqual([])
    expect(doc.intro).toBe(renderPolicyMarkdown(content))
    expect(doc.intro).not.toMatch(/javascript|<script|onerror/)
  })
})
