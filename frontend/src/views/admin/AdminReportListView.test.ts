import { beforeEach, describe, expect, it, vi } from 'vitest'
import { h, nextTick, reactive, ref } from 'vue'
import { createHostWrapper, findHostNode, findHostNodes, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'
import type { AdminReportDetailDto, AdminReportSummaryDto } from '@/types/adminModeration'
import AdminReportListView from './AdminReportListView.vue'

const api = vi.hoisted(() => ({
  getReports: vi.fn(),
  getReport: vi.fn(),
  resolveReport: vi.fn(),
  dismissReport: vi.fn(),
  changeReportDecision: vi.fn(),
  updateReportMemo: vi.fn(),
}))
const swal = vi.hoisted(() => ({ confirmAction: vi.fn(), toastSuccess: vi.fn() }))
const router = vi.hoisted(() => ({ replace: vi.fn(), push: vi.fn() }))
const route = vi.hoisted(() => ({ query: {} as Record<string, string> }))

vi.mock('vue-i18n', async importOriginal => ({
  ...(await importOriginal<typeof import('vue-i18n')>()),
  useI18n: () => ({ t: (key: string) => key, locale: ref('ko') }),
}))
vi.mock('vue-router', () => ({ useRoute: () => reactive(route), useRouter: () => router }))
vi.mock('@/stores/auth', () => ({ useAuthStore: () => ({ isAdmin: true }) }))
vi.mock('@/api/admin', () => ({ adminApi: api }))
vi.mock('@/composables/useSwal', () => ({ useSwal: () => swal }))
vi.mock('@/composables/useAdminModerationCounts', () => ({ useAdminModerationCounts: () => ({ loadReports: vi.fn() }) }))
vi.mock('@/components/admin/AdminNavTiles.vue', () => ({ default: { render: () => null } }))
vi.mock('@/components/admin/AdminReportDetailModal.vue', () => ({
  default: (_props: unknown, { attrs }: { attrs: Record<string, unknown> }) => h('report-modal', attrs),
}))

function summary(id: string): AdminReportSummaryDto {
  return {
    id,
    targetType: 'SCHEDULE',
    targetId: `s-${id}`,
    reason: 'SPAM',
    status: 'OPEN',
    createdAt: '2026-11-29T10:00:00',
    resolvedAt: null,
    elapsedMinutes: 10,
    reporter: null,
    reportedMember: null,
    reporterName: '신고자',
    reportedMemberName: '홍길동',
    snapshotPreview: '',
    actions: [],
    dismissReason: null,
  }
}

function detail(id: string): AdminReportDetailDto {
  return {
    ...summary(id),
    detail: null,
    contentSnapshot: '',
    targetExists: true,
    adminMemo: null,
    resolvedByName: null,
    resolvedById: null,
    snapshotPhotoAvailable: false,
    snapshotPhotoPurgedAt: null,
    sameTargetReports: [],
    sameTargetOpenCount: 0,
    history: [],
  }
}

function deferred<T>() {
  let resolve!: (value: T) => void
  const promise = new Promise<T>(done => { resolve = done })
  return { promise, resolve }
}

async function flush() {
  for (let index = 0; index < 5; index += 1) await nextTick()
  await new Promise(resolve => setTimeout(resolve, 0))
}

function modal(root: HostNode) {
  return findHostNode(root, node => node.type === 'report-modal')!
}

async function openRow(root: HostNode, index: number) {
  const row = findHostNodes(root, node => node.type === 'li')[index]!
  triggerHost(findHostNode(row, node => node.type === 'button')!, 'onClick')
  await flush()
}

describe('AdminReportListView', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    api.getReports.mockResolvedValue({ data: { content: [summary('A'), summary('B')], totalElements: 2, totalPages: 1 } })
    api.getReport.mockImplementation((id: string) => Promise.resolve({ data: detail(id) }))
    swal.confirmAction.mockResolvedValue(true)
  })

  it('keeps a late action result off a report opened after it', async () => {
    const root = mountHost(createHostWrapper(() => h(AdminReportListView))).root
    await flush()
    await openRow(root, 0)
    expect((modal(root).props.report as AdminReportDetailDto).id).toBe('A')

    const dismissed = deferred<{ data: AdminReportDetailDto }>()
    api.dismissReport.mockReturnValueOnce(dismissed.promise)
    triggerHost(modal(root), 'onDismiss', { reason: 'DUPLICATE', memo: null, includeSameTargetOpen: false })
    await flush()
    triggerHost(modal(root), 'onClose')
    await openRow(root, 1)
    expect((modal(root).props.report as AdminReportDetailDto).id).toBe('B')

    dismissed.resolve({ data: { ...detail('A'), status: 'DISMISSED' } })
    await flush()
    expect(api.dismissReport).toHaveBeenCalledWith('A', expect.anything())
    expect((modal(root).props.report as AdminReportDetailDto).id).toBe('B')
  })

  it('keeps a late memo result off a report opened after it', async () => {
    const root = mountHost(createHostWrapper(() => h(AdminReportListView))).root
    await flush()
    await openRow(root, 0)

    const saved = deferred<{ data: AdminReportDetailDto }>()
    api.updateReportMemo.mockReturnValueOnce(saved.promise)
    triggerHost(modal(root), 'onSaveMemo', 'memo for A')
    await flush()
    triggerHost(modal(root), 'onClose')
    await openRow(root, 1)

    saved.resolve({ data: { ...detail('A'), adminMemo: 'memo for A' } })
    await flush()
    expect(api.updateReportMemo).toHaveBeenCalledWith('A', 'memo for A')
    expect((modal(root).props.report as AdminReportDetailDto).id).toBe('B')
  })
})
