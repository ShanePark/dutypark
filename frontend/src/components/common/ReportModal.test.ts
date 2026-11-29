import { describe, expect, it } from 'vitest'
import reportModal from './ReportModal.vue?raw'
import { REPORT_DETAIL_MAX_LENGTH, REPORT_REASONS } from '@/types/report'
import en from '@/i18n/messages/en'
import ko from '@/i18n/messages/ko'

function readMessage(messages: object, path: string): unknown {
  return path.split('.').reduce<unknown>((current, segment) => {
    if (typeof current !== 'object' || current === null) return undefined
    return (current as Record<string, unknown>)[segment]
  }, messages)
}

describe('ReportModal', () => {
  it.each(Object.entries({ ko, en }))('%s resolves every literal key the sheet shows', (_locale, messages) => {
    // A missing key renders raw (e.g. "report.versionLabel"), so each one must exist.
    const keys = [...reportModal.matchAll(/\bt\('([\w.]+)'/g)].map((match) => match[1]!)
    expect(keys).toContain('report.versionLabel')
    for (const key of keys) {
      expect(readMessage(messages, key), `missing ${key}`).toEqual(expect.any(String))
    }
    expect(String(readMessage(messages, 'report.versionLabel'))).toContain('{version}')
  })

  it('offers every report reason as a radio option', () => {
    expect(REPORT_REASONS).toEqual([
      'SPAM',
      'HARASSMENT',
      'INAPPROPRIATE_CONTENT',
      'IMPERSONATION',
      'OTHER',
    ])
    expect(reportModal).toContain('type="radio"')
    for (const reason of REPORT_REASONS) {
      expect(reportModal, `missing reason label for ${reason}`).toContain(`${reason}:`)
    }
  })

  it('requires the detail text only when OTHER is selected', () => {
    expect(reportModal).toContain("const isDetailRequired = computed(() => reason.value === 'OTHER')")
    expect(reportModal).toContain('const isDetailMissing = computed(() => isDetailRequired.value && !detail.value.trim())')
    expect(reportModal).toContain("t('report.modal.detailRequired')")
  })

  it('caps the detail text at the contracted length', () => {
    expect(REPORT_DETAIL_MAX_LENGTH).toBe(500)
    expect(reportModal).toContain(':maxlength="REPORT_DETAIL_MAX_LENGTH"')
  })

  it('lets the reporter block the same user in one submission', () => {
    expect(reportModal).toContain('const alsoBlock = ref(false)')
    expect(reportModal).toContain("alsoBlock: props.target?.canBlockWithReport !== false && alsoBlock.value")
    expect(reportModal).toContain("v-if=\"target?.canBlockWithReport !== false\"")
    expect(reportModal).toContain("t('report.modal.alsoBlock')")
  })

  it('blocks submission until the form is valid', () => {
    expect(reportModal).toContain('if (!reason.value || isDetailMissing.value || props.isSubmitting) return')
    expect(reportModal).toContain(':disabled="isSubmitDisabled"')
  })

  it('keeps the reason radios free of the square focus ring a native radio would paint', () => {
    // A native radio has no border radius, so a plain focus ring renders as a square box
    // around the circle, and a mouse click is enough to show it.
    expect(reportModal).not.toContain('focus:ring-2')
    expect(reportModal).toContain('focus-visible:ring-2')
    expect(reportModal).toContain('rounded-full')
  })

  it('reserves the block notice space so ticking the box never reflows the form', () => {
    expect(reportModal).toContain("t('report.block.message')")
    expect(reportModal).toContain(':class="{ invisible: !alsoBlock }"')
    expect(reportModal).not.toContain('v-if="alsoBlock"')
  })

  it('drops the shared fixed body cap so the block notice is never behind a scrollbar', () => {
    // .modal-body-form-compact caps the body at 580px regardless of the viewport, which is
    // just under this form's natural height. The modal container already caps itself to the
    // viewport, so the report body only needs the fixed cap lifted.
    expect(reportModal).toContain('class="modal-body-form-compact report-modal-body"')
    expect(reportModal).toMatch(/<style scoped>[\s\S]*\.report-modal-body\s*\{[^}]*max-height:\s*none/)
  })

  it('stays above the day and to-do detail modals', () => {
    expect(reportModal).toContain('z-index="admin"')
  })
})
