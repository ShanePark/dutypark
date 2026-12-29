import { describe, expect, it } from 'vitest'
import teamListView from './AdminTeamListView.vue?raw'
import reportListView from './AdminReportListView.vue?raw'
import inquiryListView from './AdminInquiryListView.vue?raw'
import inquiryUpdateRequest from './inquiryUpdateRequest.ts?raw'
import adminDashboardView from './AdminDashboardView.vue?raw'
import reportDetailModal from '@/components/admin/AdminReportDetailModal.vue?raw'
import inquiryDetailModal from '@/components/admin/AdminInquiryDetailModal.vue?raw'
import memberDetailModal from '@/components/admin/AdminMemberDetailModal.vue?raw'
import memberFilters from '@/components/admin/AdminMemberFilters.vue?raw'
import {
  ADMIN_ACTION_TYPE_LABEL_KEYS,
  INQUIRY_STATUS_LABEL_KEYS,
  MEMBER_STATUS_LABEL_KEYS,
  REPORT_ACTION_LABEL_KEYS,
  REPORT_DISMISS_REASON_LABEL_KEYS,
  REPORT_REASON_LABEL_KEYS,
  REPORT_STATUS_FILTER_LABEL_KEYS,
  REPORT_STATUS_LABEL_KEYS,
  REPORT_TARGET_TYPE_LABEL_KEYS,
  inquiryStatusToneClass,
  memberStatusToneClass,
  reportStatusToneClass,
} from '@/components/admin/adminModerationLabels'

function functionBody(source: string, name: string): string {
  const start = source.indexOf(`async function ${name}(`)
  expect(start, `${name} exists`).toBeGreaterThan(-1)
  const end = source.indexOf('\n}\n', start)
  return source.slice(start, end)
}

describe('AdminReportListView', () => {
  it('shows the snapshot preview without its stored Korean label', () => {
    expect(reportListView).toContain('{{ reportSnapshotPreview(report.snapshotPreview) }}')
  })

  it('offers the admin status filters and keeps the filter state in the URL query', () => {
    for (const value of ['OPEN', 'RESOLVED', 'DISMISSED', 'CANCELED', 'ALL']) {
      expect(reportListView).toContain(`value: '${value}'`)
    }
    expect(reportListView).toContain('parseReportListQuery(route.query)')
    expect(reportListView).toContain('router.replace({ query: reportListQuery(')
    expect(reportListView).toContain('adminApi.getReports(requested.status, requested.page, pageSize, requested.reportedMemberId)')
  })

  it('marks itself as the reports tab and mounts the detail modal', () => {
    expect(reportListView).toContain('<AdminNavTiles active="reports" />')
    expect(reportListView).toContain('<AdminReportDetailModal')
  })

  it('shows a load failure as an error state, never as the empty copy', () => {
    expect(reportListView).toContain('<ErrorState')
    expect(reportListView).not.toContain("showError(t('admin.reports.messages.loadFailed'))")
    const errorIndex = reportListView.indexOf('v-else-if="loadError"')
    const emptyIndex = reportListView.indexOf('<EmptyState')
    expect(errorIndex).toBeGreaterThan(-1)
    expect(emptyIndex).toBeGreaterThan(errorIndex)
  })

  it('names the active filter in the count copy', () => {
    expect(reportListView).toContain("t('admin.reports.count', { filter: t(activeFilterLabelKey), count: totalElements })")
    expect(reportListView).not.toContain('admin.reports.totalReports')
  })

  it('shows how long each report has waited', () => {
    expect(reportListView).toContain('formatReportElapsed(report, t)')
    expect(reportListView).toContain('isReportOverdue(report)')
  })

  it('labels the pagination and uses focusable row buttons', () => {
    expect(reportListView).toContain(':aria-label="t(\'admin.reports.paginationPrevious\')"')
    expect(reportListView).toContain(':aria-label="t(\'admin.reports.paginationNext\')"')
    expect(reportListView).not.toContain('role="button"')
    expect(reportListView).toContain('focus-visible:ring-2')
  })

  it('wires the moderation actions the detail modal emits', () => {
    expect(reportListView).toContain('@resolve="handleResolve"')
    expect(reportListView).toContain('@dismiss="handleDismiss"')
    expect(reportListView).toContain('@change-decision="handleChangeDecision"')
    expect(reportListView).toContain('@save-memo="handleSaveMemo"')
    expect(reportListView).toContain('@open-report="openReportById"')
    expect(reportListView).not.toContain('updateReportStatus')
    expect(reportListView).not.toContain('deleteReportTarget')
    expect(reportListView).not.toContain('adminApi.suspendMember')
  })

  it('confirms every decision before sending it, and blocks a second submission', () => {
    for (const [handler, call] of [
      ['handleResolve', 'adminApi.resolveReport'],
      ['handleDismiss', 'adminApi.dismissReport'],
      ['handleChangeDecision', 'adminApi.changeReportDecision'],
    ]) {
      const body = functionBody(reportListView, handler)
      expect(body).toContain('if (isWorking.value) return')
      expect(body).toContain('await confirmAction(')
      expect(body.indexOf(call)).toBeGreaterThan(body.indexOf('await confirmAction('))
    }
    const memoBody = functionBody(reportListView, 'handleSaveMemo')
    expect(memoBody).toContain('if (isWorking.value) return')
    expect(memoBody).toContain('adminApi.updateReportMemo')
  })

  it('shows action failures inline and refreshes on a conflict', () => {
    const body = functionBody(reportListView, 'runReportAction')
    expect(body).toContain('actionError.value = ')
    expect(body).toContain('isReportConflict(error)')
    expect(body).toContain('await refreshAfterChange()')
    expect(reportListView).toContain(':action-error="actionError"')
  })

  it('refreshes the shared report count after a close', () => {
    const body = functionBody(reportListView, 'refreshAfterChange')
    expect(body).toContain('loadReports(true)')
    expect(body).toContain('fetchReports()')
    expect(body).not.toContain('loadInquiries(true)')
  })

  it('ignores stale list responses and retries the last valid page', () => {
    expect(reportListView).toContain('reportRequestTracker.start()')
    expect(reportListView).toContain('reportRequestTracker.isLatest(requestId)')
    expect(reportListView).toContain('lastValidPage(requested.page, res.data.totalPages)')
  })

  it('opens the target where reportTargetRoute points, and offers the link only when it points somewhere', () => {
    expect(functionBody(reportListView, 'handleOpenTarget')).toContain('reportTargetRoute(selectedReport.value)')
    expect(reportDetailModal).toContain('v-if="hasTargetLink"')
  })
})

describe('AdminReportDetailModal', () => {
  it('offers exactly the two close actions on an open report', () => {
    expect(reportDetailModal).toContain("const isOpenReport = computed(() => props.report?.status === 'OPEN')")
    const openBlock = reportDetailModal.slice(
      reportDetailModal.indexOf('v-if="isOpenReport"'),
      reportDetailModal.indexOf('v-else', reportDetailModal.indexOf('v-if="isOpenReport"')),
    )
    expect(openBlock).toContain("admin.reports.detail.actions.resolve")
    expect(openBlock).toContain("admin.reports.detail.actions.dismiss")
  })

  it('shows a closed report read-only, with 결정 변경 only for resolved or dismissed ones', () => {
    expect(reportDetailModal).toContain('data-testid="report-outcome"')
    expect(reportDetailModal).toContain('decisionTargetStatus(props.report.status)')
    expect(reportDetailModal).toContain('v-if="decisionTarget"')
    expect(reportDetailModal).toContain('data-testid="report-history"')
  })

  it('requires at least one action, and keeps destructive actions apart', () => {
    expect(reportDetailModal).toContain('reportActionOptions(props.report)')
    expect(reportDetailModal).toContain('toggleReportAction(selectedActions.value, action)')
    expect(reportDetailModal).toContain('data-testid="report-destructive-actions"')
    expect(reportDetailModal).toContain(':disabled="working || !resolveRequest"')
  })

  it('requires a dismiss reason', () => {
    expect(reportDetailModal).toContain('buildDismissRequest(')
    expect(reportDetailModal).toContain(':disabled="working || !dismissRequest"')
  })

  it('closes the open reports on the same target by default and links to them', () => {
    expect(reportDetailModal).toContain('const includeSameTargetOpen = ref(true)')
    expect(reportDetailModal).toContain("t('admin.reports.detail.sameTarget.title', { count: report.sameTargetReports.length })")
    expect(reportDetailModal).toContain("emit('openReport', item.id)")
  })

  it('compares the snapshot photo and name with the current ones for member targets', () => {
    expect(reportDetailModal).toContain('<ReportPhotoComparison')
    expect(reportDetailModal).toContain('v-if="isMemberTarget"')
  })

  it('wraps Korean copy in the report detail at word boundaries', () => {
    expect(reportDetailModal).toContain('<div v-else-if="report" class="space-y-3 break-words break-keep">')
  })

  it('gives each member filter a full row on phones so its label is never cut off', () => {
    expect(memberFilters).toContain('class="grid grid-cols-1 gap-2 sm:flex sm:flex-wrap sm:items-center"')
    expect(memberFilters).not.toContain('col-span-2')
  })

  it('saves the memo on its own and labels the box', () => {
    expect(reportDetailModal).toContain('<label for="report-memo"')
    expect(reportDetailModal).toContain('id="report-memo"')
    expect(reportDetailModal).toContain("emit('saveMemo', memo)")
  })

  it('shows action failures inline', () => {
    expect(reportDetailModal).toContain('<InlineErrorMessage :message="actionError" />')
  })

  it('keys the memo box on the report id so refreshing one report keeps typed text', () => {
    expect(reportDetailModal).toContain('() => props.report?.id ?? null')
  })

  it('renders the snapshot verbatim with its line breaks', () => {
    expect(reportDetailModal).toContain('whitespace-pre-wrap break-words text-dp-text-primary">{{ report.contentSnapshot }}')
  })

  it('shows a known snapshot format as localized fields and falls back to the raw text otherwise', () => {
    expect(reportDetailModal).toContain('parseReportSnapshot(props.report?.contentSnapshot)')
    expect(reportDetailModal).toContain('<dl v-if="snapshotEntries"')
    expect(reportDetailModal).toContain("t(`admin.reports.detail.snapshotFields.${entry.field}`)")
    expect(reportDetailModal).toContain('<p v-else class="mt-2 rounded-xl bg-dp-bg-tertiary')
  })
})

describe('AdminInquiryListView', () => {
  it('offers every inquiry status filter and opens on the unhandled queue', () => {
    for (const value of ['OPEN', 'CLOSED', 'ALL']) {
      expect(inquiryListView).toContain(`value: '${value}'`)
    }
    expect(inquiryListView).toContain("ref<InquiryStatusFilter>('OPEN')")
  })

  it('marks itself as the inquiries tab and mounts the detail modal', () => {
    expect(inquiryListView).toContain('<AdminNavTiles active="inquiries" />')
    expect(inquiryListView).toContain('<AdminInquiryDetailModal')
  })

  it('submits the memo box verbatim so emptying it clears the stored memo', () => {
    expect(inquiryListView).toContain('buildInquiryUpdateRequest(status, memo, answer, selectedInquiry.value.answer)')
    expect(inquiryUpdateRequest).toContain('memo: memo.trim(),')
    expect(inquiryUpdateRequest).not.toContain('memo.trim() || undefined')
  })

  it('copies the reply address to the clipboard', () => {
    expect(inquiryListView).toContain('navigator.clipboard.writeText(email)')
  })

  it('sends the in-app answer along with the status change', () => {
    expect(inquiryListView).toContain('async function handleUpdateStatus(status: InquiryStatus, memo: string, answer: string)')
    expect(inquiryListView).toContain('buildInquiryUpdateRequest(status, memo, answer, selectedInquiry.value.answer)')
  })

  it('refreshes only the shared inquiry count when the status changes', () => {
    expect(inquiryListView).toContain("import { useAdminModerationCounts } from '@/composables/useAdminModerationCounts'")
    expect(inquiryListView).toContain('const { loadInquiries } = useAdminModerationCounts()')

    const handlerStart = inquiryListView.indexOf('async function handleUpdateStatus')
    const handlerEnd = inquiryListView.indexOf('\n}\n\nasync function handleCopyEmail', handlerStart)
    const handler = inquiryListView.slice(handlerStart, handlerEnd)

    expect(handler).toContain('if (statusChanged) await loadInquiries(true)')
    expect(handler.indexOf('if (statusChanged) await loadInquiries(true)')).toBeGreaterThan(handler.indexOf('await adminApi.updateInquiryStatus'))
    expect(handler).not.toContain('loadReports(true)')
  })

  it('ignores stale list responses and retries the last valid page', () => {
    expect(inquiryListView).toContain('inquiryRequestTracker.start()')
    expect(inquiryListView).toContain('inquiryRequestTracker.isLatest(requestId)')
    expect(inquiryListView).toContain('lastValidPage(requestedPage, res.data.totalPages)')
    expect(inquiryListView).toContain('await fetchInquiries()')
  })
})

describe('AdminInquiryDetailModal', () => {
  it('supports replying by email rather than in-app answers', () => {
    expect(inquiryDetailModal).toContain('mailto:${replyEmail.value}')
    expect(inquiryDetailModal).toContain("emit('copyEmail', inquiry.email)")
    expect(inquiryDetailModal).toContain('admin.inquiries.detail.replyHint')
  })

  // A signed-in member is answered in the app, so the inquiry can carry no reply address.
  it('hides the e-mail actions when the inquiry has no reply address', () => {
    expect(inquiryDetailModal).toContain("const replyEmail = computed(() => props.inquiry?.email ?? '')")
    expect(inquiryDetailModal).toContain('admin.inquiries.detail.values.inAppOnly')
    expect(inquiryDetailModal).toContain('v-if="replyEmail"')
    expect(inquiryDetailModal).toContain('v-if="inquiry.email"')
  })

  it('toggles between closing and reopening an inquiry', () => {
    expect(inquiryDetailModal).toContain('@click="emit(\'updateStatus\', \'CLOSED\', memo, answer)"')
    expect(inquiryDetailModal).toContain('@click="emit(\'updateStatus\', \'OPEN\', memo, answer)"')
  })

  it('saves memo and answer while preserving the current inquiry status', () => {
    expect(inquiryDetailModal).toContain('data-testid="save-inquiry"')
    expect(inquiryDetailModal).toContain('@click="emit(\'updateStatus\', inquiry.status, memo, answer)"')
    expect(inquiryDetailModal).toContain('admin.inquiries.detail.actions.saveChanges')
  })

  it('collects the answer the user will read, capped and counted', () => {
    expect(inquiryDetailModal).toContain('v-model="answer"')
    expect(inquiryDetailModal).toContain(':maxlength="ANSWER_MAX_LENGTH"')
    expect(inquiryDetailModal).toContain('ANSWER_MAX_LENGTH = 2000')
    expect(inquiryDetailModal).toContain('<CharacterCounter :current="answer.length" :max="ANSWER_MAX_LENGTH" />')
  })

  it('warns that the answer is published to the user verbatim', () => {
    expect(inquiryDetailModal).toContain('admin.inquiries.detail.answerWarning')
  })

  it('prefills the answer already sent to the user', () => {
    expect(inquiryDetailModal).toContain("answer.value = inquiry?.answer ?? ''")
  })
})

describe('AdminMemberDetailModal suspension controls', () => {
  it('shows the member status badge', () => {
    expect(memberDetailModal).toContain('MEMBER_STATUS_LABEL_KEYS[memberStatus]')
    expect(memberDetailModal).toContain('memberStatusToneClass(memberStatus)')
  })

  it('emits suspend or unsuspend from a single toggle', () => {
    expect(memberDetailModal).toContain('@click="toggleSuspension"')
    expect(memberDetailModal).toContain("emit('unsuspend', props.member)")
    expect(memberDetailModal).toContain("emit('suspend', props.member)")
  })
})

describe('AdminDashboardView moderation entry points', () => {
  it('delegates unhandled counts to the shared navigation state', () => {
    expect(adminDashboardView).not.toContain("adminApi.getReports('OPEN', 0, 1)")
    expect(adminDashboardView).not.toContain("adminApi.getInquiries('OPEN', 0, 1)")
    expect(adminDashboardView).not.toContain(':open-report-count=')
    expect(adminDashboardView).not.toContain(':open-inquiry-count=')
  })

  it('handles suspension from the member detail modal', () => {
    expect(adminDashboardView).toContain('@suspend="handleSuspendMember"')
    expect(adminDashboardView).toContain('@unsuspend="handleUnsuspendMember"')
  })
})

describe('admin moderation label maps', () => {
  it('maps every enum value to a translation key', () => {
    expect(Object.keys(REPORT_STATUS_LABEL_KEYS)).toEqual(['OPEN', 'RESOLVED', 'DISMISSED', 'CANCELED'])
    expect(Object.keys(REPORT_REASON_LABEL_KEYS)).toEqual([
      'SPAM',
      'HARASSMENT',
      'INAPPROPRIATE_CONTENT',
      'IMPERSONATION',
      'OTHER',
    ])
    expect(Object.keys(REPORT_TARGET_TYPE_LABEL_KEYS)).toEqual(['MEMBER', 'SCHEDULE', 'TODO'])
    expect(Object.keys(INQUIRY_STATUS_LABEL_KEYS)).toEqual(['OPEN', 'CLOSED'])
    expect(Object.keys(MEMBER_STATUS_LABEL_KEYS)).toEqual(['ACTIVE', 'SUSPENDED', 'DELETION_PENDING'])
    expect(Object.keys(REPORT_ACTION_LABEL_KEYS)).toEqual([
      'DELETE_CONTENT',
      'REMOVE_PROFILE_PHOTO',
      'RESET_NAME',
      'SUSPEND_MEMBER',
      'RECORD_ONLY',
    ])
    expect(Object.keys(REPORT_DISMISS_REASON_LABEL_KEYS)).toEqual([
      'NOT_VIOLATION',
      'DUPLICATE',
      'INSUFFICIENT_INFO',
      'OTHER',
    ])
    expect(Object.keys(ADMIN_ACTION_TYPE_LABEL_KEYS)).toEqual([
      'SUSPEND_MEMBER',
      'UNSUSPEND_MEMBER',
      'END_SESSION',
      'END_ALL_SESSIONS',
      'CHANGE_PASSWORD',
      'REMOVE_PROFILE_PHOTO',
      'RESET_NAME',
      'CLOSE_REPORT',
      'CHANGE_REPORT_DECISION',
    ])
  })

  it('uses the admin terms for report statuses', () => {
    expect(REPORT_STATUS_LABEL_KEYS.CANCELED).toBe('admin.reports.status.canceled')
    expect(REPORT_STATUS_FILTER_LABEL_KEYS.ALL).toBe('admin.reports.filters.all')
  })

  it('separates unhandled, handled and suspended tones', () => {
    expect(reportStatusToneClass('OPEN')).not.toBe(reportStatusToneClass('RESOLVED'))
    expect(reportStatusToneClass('DISMISSED')).not.toBe(reportStatusToneClass('RESOLVED'))
    expect(reportStatusToneClass('CANCELED')).not.toBe(reportStatusToneClass('OPEN'))
    expect(inquiryStatusToneClass('OPEN')).not.toBe(inquiryStatusToneClass('CLOSED'))
    expect(memberStatusToneClass('SUSPENDED')).toContain('danger')
    expect(memberStatusToneClass('ACTIVE')).not.toContain('danger')
  })
})

describe('Admin list feedback', () => {
  it('restores the team list when a search is cleared and ignores stale responses', () => {
    expect(teamListView).toContain('watch(keyword,')
    expect(teamListView).toContain('admin.teamList.showAll')
    expect(functionBody(teamListView, 'fetchTeams')).toContain('teamRequestTracker.isLatest(requestId)')
  })

  it('explains the name check before validation and discards replies for edited names', () => {
    expect(teamListView).toContain('admin.teamList.modal.nameHint')
    expect(functionBody(teamListView, 'checkTeamName')).toContain('name === trimmedNewTeamName.value')
  })

  it('waits for interaction before flagging required fields on the new team form', () => {
    expect(teamListView).toContain("showInvalid('name'")
    expect(teamListView).toContain("showInvalid('description'")
    expect(teamListView).toContain('admin.teamList.modal.descriptionRequired')
  })

  it('compacts the filtered empty state to keep the reset action above the tabs', () => {
    expect(adminDashboardView).toContain(':icon="filtered ? undefined : Users"')
    expect(adminDashboardView).toContain("filtered ? 'py-2! gap-1!'")
  })

  it('names the active inquiry queue in both the count and the empty state', () => {
    expect(inquiryListView).toContain('filter: t(activeFilter.labelKey)')
    expect(inquiryListView).toContain('admin.inquiries.emptyOpen')
    expect(inquiryListView).toContain('admin.inquiries.emptyClosed')
    expect(inquiryListView).toContain('t(activeFilter.emptyKey)')
  })

  it('arranges the five report filters in two balanced rows on narrow phones', () => {
    expect(reportListView).toContain('grid grid-cols-6')
    expect(reportListView).toContain('col-span-2 nth-[n+4]:col-span-3')
  })
})
