import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { h, nextTick, ref } from 'vue'
import { createHostWrapper, findHostNode, hostText, mountHost } from '@/test/hostRenderer'
import type { AdminReportDetailDto } from '@/types/adminModeration'
import ReportPhotoComparison from './ReportPhotoComparison.vue'

const api = vi.hoisted(() => ({ getReportSnapshotPhoto: vi.fn() }))

vi.mock('vue-i18n', async importOriginal => ({
  ...(await importOriginal<typeof import('vue-i18n')>()),
  useI18n: () => ({ t: (key: string) => key, locale: ref('ko') }),
}))
vi.mock('@/api/admin', () => ({ adminApi: api }))
vi.mock('@/components/common/ProfileAvatar.vue', () => ({ default: { render: () => null } }))

const report = {
  id: 'r1',
  targetType: 'MEMBER',
  reportedMember: { id: 42, name: '홍길동', status: 'ACTIVE', hasProfilePhoto: true, profilePhotoVersion: 1 },
  reportedMemberName: '홍길동',
  snapshotPhotoAvailable: true,
  snapshotPhotoPurgedAt: null,
} as unknown as AdminReportDetailDto

async function flush() {
  for (let index = 0; index < 5; index += 1) await nextTick()
  await new Promise(resolve => setTimeout(resolve, 0))
}

describe('ReportPhotoComparison', () => {
  const createObjectURL = vi.fn(() => 'blob:snapshot')

  beforeEach(() => {
    vi.clearAllMocks()
    vi.stubGlobal('URL', Object.assign(URL, { createObjectURL, revokeObjectURL: vi.fn() }))
  })

  afterEach(() => {
    vi.unstubAllGlobals()
  })

  it('loads the snapshot photo through the admin API client', async () => {
    const blob = new Blob(['photo'])
    api.getReportSnapshotPhoto.mockResolvedValue({ data: blob })
    const root = mountHost(createHostWrapper(() => h(ReportPhotoComparison, { report }))).root
    await flush()
    expect(api.getReportSnapshotPhoto).toHaveBeenCalledWith('r1')
    expect(createObjectURL).toHaveBeenCalledWith(blob)
    expect(findHostNode(root, node => node.type === 'img')!.props.src).toBe('blob:snapshot')
  })

  it('says the photo failed to load when the request fails', async () => {
    api.getReportSnapshotPhoto.mockRejectedValue(new Error('network'))
    const root = mountHost(createHostWrapper(() => h(ReportPhotoComparison, { report }))).root
    await flush()
    expect(findHostNode(root, node => node.type === 'img')).toBeNull()
    expect(hostText(root)).toContain('admin.reports.detail.photo.loadFailed')
  })
})
