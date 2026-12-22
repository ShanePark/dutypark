import { describe, expect, it, vi } from 'vitest'
import { h, ref } from 'vue'
import { createHostWrapper, hostText, mountHost } from '@/test/hostRenderer'
import type { AdminReportDetailDto } from '@/types/adminModeration'
import { getVisibilityLabel } from '@/utils/visibility'
import AdminReportDetailModal from './AdminReportDetailModal.vue'

vi.mock('vue-i18n', async importOriginal => ({
  ...(await importOriginal<typeof import('vue-i18n')>()),
  useI18n: () => ({ t: (key: string) => key, locale: ref('ko') }),
}))
vi.mock('@/components/common/BaseModal.vue', () => ({
  default: { setup: (_props: unknown, { slots }: { slots: { default?: () => unknown } }) => () => slots.default?.() },
}))
vi.mock('./ReportPhotoComparison.vue', () => ({ default: { render: () => null } }))

const report = {
  id: 'r1',
  targetType: 'SCHEDULE',
  targetId: 's1',
  reason: 'SPAM',
  status: 'OPEN',
  createdAt: '2026-11-01T10:00:00',
  resolvedAt: null,
  elapsedMinutes: 5,
  reporter: null,
  reportedMember: null,
  reporterName: '신고자',
  reportedMemberName: '작성자',
  snapshotPreview: '',
  actions: [],
  dismissReason: null,
  detail: null,
  contentSnapshot: 'raw',
  scheduleVersion: 1,
  scheduleEvidence: null,
  currentScheduleVersion: 2,
  currentScheduleSnapshot: {
    content: 'content',
    description: '',
    startDateTime: '2026-11-01T10:00:00',
    endDateTime: '2026-11-01T11:00:00',
    visibility: 'FRIENDS',
    tags: [],
    attachments: [],
  },
  targetVersionChanged: true,
  targetExists: true,
  adminMemo: null,
  resolvedByName: null,
  resolvedById: null,
  snapshotPhotoAvailable: false,
  snapshotPhotoPurgedAt: null,
  sameTargetReports: [],
  sameTargetOpenCount: 0,
  history: [],
} as unknown as AdminReportDetailDto

function renderText(value: AdminReportDetailDto): string {
  return hostText(mountHost(createHostWrapper(() => h(AdminReportDetailModal, {
    open: true,
    report: value,
    loading: false,
    loadError: null,
    working: false,
    actionError: null,
  }))).root)
}

describe('AdminReportDetailModal', () => {
  it('leaves no separator after the visibility when the current schedule has no tags', () => {
    expect(renderText(report)).not.toContain(`${getVisibilityLabel('FRIENDS')} ·`)
  })

  it('separates the visibility from the tagged members', () => {
    const tagged = {
      ...report,
      currentScheduleSnapshot: { ...report.currentScheduleSnapshot!, tags: [{ id: 1, name: 'A' }, { id: 2, name: 'B' }] },
    } as unknown as AdminReportDetailDto
    expect(renderText(tagged)).toContain(`${getVisibilityLabel('FRIENDS')} · A, B`)
  })

  it('labels a tagged member whose account was deleted', () => {
    const tagged = {
      ...report,
      currentScheduleSnapshot: { ...report.currentScheduleSnapshot!, tags: [{ id: 1, name: 'A' }, { id: 2, name: '' }] },
    }
    expect(renderText(tagged)).toContain(`${getVisibilityLabel('FRIENDS')} · A, admin.reports.detail.values.withdrawnMember`)
  })

  it('names who made each revision, a deleted account by its label and no member by its source', () => {
    const revision = { source: 'HUMAN', editedAt: '2026-11-01T10:00:00', changedFields: ['content'] }
    const text = renderText({
      ...report,
      scheduleEvidence: JSON.stringify({
        history: [
          { ...revision, version: 1, actorId: null, actorName: null, source: 'BASELINE' },
          { ...revision, version: 2, actorId: 7, actorName: 'Editor' },
          { ...revision, version: 3, actorId: 8, actorName: null },
        ],
      }),
    })
    const actors = [...text.matchAll(/versionLabel · (.+?) · /g)].map(match => match[1])
    expect(actors).toEqual(['BASELINE', 'Editor', 'admin.reports.detail.values.withdrawnMember'])
  })

  it('shows the current schedule visibility as its label, not the raw enum', () => {
    const root = mountHost(createHostWrapper(() => h(AdminReportDetailModal, {
      open: true,
      report,
      loading: false,
      loadError: null,
      working: false,
      actionError: null,
    }))).root

    const text = hostText(root)
    expect(text).toContain(getVisibilityLabel('FRIENDS'))
    expect(text).not.toContain('FRIENDS')
  })
})
