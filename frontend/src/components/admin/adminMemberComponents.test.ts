import { beforeEach, describe, expect, it, vi } from 'vitest'
import { h, nextTick, ref } from 'vue'
import { createHostWrapper, findHostNode, findHostNodes, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'
import type { AdminMemberListItem, AdminMemberSession, AdminMemberSummary } from '@/types/adminMembers'
import { DEFAULT_MEMBER_LIST_STATE } from './adminMemberListQuery'
import AdminMemberPagination from './AdminMemberPagination.vue'
import AdminMemberStats from './AdminMemberStats.vue'
import AdminMemberTable from './AdminMemberTable.vue'
import AdminMemberSessions from './AdminMemberSessions.vue'

const api = vi.hoisted(() => ({
  getSessions: vi.fn(),
  endSession: vi.fn(),
  endAllSessions: vi.fn(),
}))
const swal = vi.hoisted(() => ({
  confirmAction: vi.fn(),
  toastSuccess: vi.fn(),
  showError: vi.fn(),
}))

vi.mock('vue-i18n', async importOriginal => ({
  ...(await importOriginal<typeof import('vue-i18n')>()),
  useI18n: () => ({
    t: (key: string, params?: Record<string, unknown>) => (params ? `${key}:${JSON.stringify(params)}` : key),
    locale: ref('ko'),
  }),
}))
vi.mock('@/api/adminMembers', () => ({ default: api, adminMembersApi: api }))
vi.mock('@/composables/useSwal', () => ({ useSwal: () => swal }))
vi.mock('@/components/common/ProfileAvatar.vue', () => ({ default: { render: () => null } }))

function mount(component: unknown, props: Record<string, unknown>) {
  return mountHost(createHostWrapper(() => h(component as never, props))).root
}

function buttons(root: HostNode) {
  return findHostNodes(root, node => node.type === 'button')
}

async function flush() {
  for (let index = 0; index < 5; index += 1) await nextTick()
  await new Promise(resolve => setTimeout(resolve, 0))
}

describe('AdminMemberPagination', () => {
  it('numbers the pages, marks the current one and moves to another', () => {
    const onPage = vi.fn()
    const root = mount(AdminMemberPagination, { page: 4, totalPages: 12, totalElements: 230, size: 20, onPage })
    const labels = buttons(root).map(button => hostText(button).trim())
    expect(labels).toEqual(['', '1', '4', '5', '6', '12', ''])
    const current = findHostNode(root, node => node.props['aria-current'] === 'page')!
    expect(hostText(current).trim()).toBe('5')
    triggerHost(buttons(root).find(button => hostText(button).trim() === '6')!, 'onClick')
    expect(onPage).toHaveBeenCalledWith(5)
  })

  it('disables the previous button on the first page and offers page sizes', () => {
    const onSize = vi.fn()
    const root = mount(AdminMemberPagination, { page: 0, totalPages: 3, totalElements: 41, size: 20, onSize })
    expect(buttons(root)[0]!.props.disabled).toBe(true)
    const select = findHostNode(root, node => node.type === 'select')!
    triggerHost(select, 'onChange', { target: { value: '50' } })
    expect(onSize).toHaveBeenCalledWith(50)
  })
})

describe('AdminMemberStats', () => {
  const summary: AdminMemberSummary = {
    totalMembers: 120,
    newThisWeek: 4,
    newThisWeekSince: '2026-11-23',
    active7Days: 50,
    active30Days: 80,
    suspended: 1,
    deletionPending: 2,
  }

  it('shows the six server stats and applies the clicked one', () => {
    const onApply = vi.fn()
    const root = mount(AdminMemberStats, { summary, state: { ...DEFAULT_MEMBER_LIST_STATE, status: 'SUSPENDED' }, onApply })
    const stats = buttons(root)
    expect(stats.map(stat => hostText(stat).replace(/\s+/g, ''))).toEqual([
      'admin.dashboard.stats.total120',
      'admin.dashboard.stats.newThisWeek4',
      'admin.dashboard.stats.active7Days50',
      'admin.dashboard.stats.active30Days80',
      'admin.dashboard.stats.suspended1',
      'admin.dashboard.stats.deletionPending2',
    ])
    expect(stats.map(stat => stat.props['aria-pressed'])).toEqual([false, false, false, false, true, false])
    triggerHost(stats[2]!, 'onClick')
    expect(onApply).toHaveBeenCalledWith('active7Days')
  })
})

describe('AdminMemberTable', () => {
  const member: AdminMemberListItem = {
    id: 42,
    name: '홍길동',
    email: 'hong@example.com',
    status: 'ACTIVE',
    teamId: null,
    teamName: null,
    hasProfilePhoto: false,
    profilePhotoVersion: 0,
    loginMethods: ['APPLE'],
    auxiliaryAccount: false,
    serviceAdmin: false,
    createdDate: '2026-03-18T10:00:00',
    joinedBeforeSignupTracking: true,
    lastLoginAt: null,
    lastActiveAt: null,
    activeSessionCount: 2,
  }

  it('shows the contract columns with no-record and pre-tracking values', () => {
    const root = mount(AdminMemberTable, { members: [member], state: DEFAULT_MEMBER_LIST_STATE, selectedId: null, now: new Date() })
    const cells = findHostNodes(root, node => node.type === 'td').map(cell => hostText(cell).trim())
    expect(cells.slice(2)).toEqual([
      'admin.memberDetail.suspension.statusBadge.active',
      'admin.dashboard.loginMethods.apple',
      'admin.dashboard.values.joinedBeforeTracking',
      'admin.dashboard.values.noRecord',
      '2',
    ])
  })

  it('marks the sorted column and sorts by another', () => {
    const onSort = vi.fn()
    const root = mount(AdminMemberTable, { members: [member], state: DEFAULT_MEMBER_LIST_STATE, selectedId: null, now: new Date(), onSort })
    const headers = findHostNodes(root, node => node.type === 'th')
    expect(headers.map(header => header.props['aria-sort'])).toEqual(['none', undefined, undefined, undefined, 'none', 'descending', undefined])
    triggerHost(findHostNode(headers[0]!, node => node.type === 'button')!, 'onClick')
    expect(onSort).toHaveBeenCalledWith('NAME')
  })

  it('opens the member from the row', () => {
    const onOpen = vi.fn()
    const root = mount(AdminMemberTable, { members: [member], state: DEFAULT_MEMBER_LIST_STATE, selectedId: null, now: new Date(), onOpen })
    triggerHost(findHostNode(root, node => node.type === 'tr' && typeof node.props.onClick === 'function')!, 'onClick')
    expect(onOpen).toHaveBeenCalledWith(member)
  })
})

describe('AdminMemberSessions', () => {
  function session(id: number, extra: Partial<AdminMemberSession> = {}): AdminMemberSession {
    return {
      id,
      memberId: 42,
      memberName: '홍길동',
      validUntil: '2026-12-29T00:00:00',
      createdDate: '2026-11-01T00:00:00',
      lastUsed: '2026-11-28T00:00:00',
      remoteAddr: '::1',
      userAgent: { os: 'iOS', browser: 'Safari', device: 'iPhone' },
      isCurrentLogin: false,
      ...extra,
    } as AdminMemberSession
  }

  function page(content: AdminMemberSession[], totalElements: number, totalPages = 1) {
    return { data: { content, totalElements, totalPages, number: 0, size: content.length } }
  }

  beforeEach(() => {
    vi.clearAllMocks()
  })

  it('lists the five most recent sessions, then offers all of them', async () => {
    api.getSessions.mockResolvedValue(page([1, 2, 3, 4, 5].map(id => session(id)), 8, 2))
    const root = mount(AdminMemberSessions, { memberId: 42, memberName: '홍길동', refreshKey: 0 })
    await flush()
    expect(api.getSessions).toHaveBeenCalledWith(42, 0, 5)
    expect(findHostNodes(root, node => node.type === 'li')).toHaveLength(5)
    const viewAll = buttons(root).find(button => hostText(button).includes('admin.memberDetail.sessions.viewAll'))!
    expect(hostText(viewAll)).toContain('"count":8')
    expect(hostText(root)).toContain('common.network.local')

    api.getSessions.mockResolvedValue(page([1, 2, 3, 4, 5, 6, 7, 8].map(id => session(id)), 8))
    triggerHost(viewAll, 'onClick')
    await flush()
    expect(api.getSessions).toHaveBeenLastCalledWith(42, 0, 20)
    expect(findHostNodes(root, node => node.type === 'li')).toHaveLength(8)
  })

  it('protects the admin\'s own current session', async () => {
    api.getSessions.mockResolvedValue(page([session(1, { isCurrentLogin: true })], 1))
    const root = mount(AdminMemberSessions, { memberId: 42, memberName: '홍길동', refreshKey: 0 })
    await flush()
    const row = findHostNode(root, node => node.type === 'li')!
    expect(hostText(row)).toContain('member.sessions.current')
    expect(findHostNode(row, node => node.type === 'button')).toBeNull()
    expect(buttons(root).some(button => hostText(button).includes('admin.memberDetail.actions.endAllSessions'))).toBe(false)
  })

  it('ends one session only after confirming it', async () => {
    api.getSessions.mockResolvedValue(page([session(7)], 1))
    api.endSession.mockResolvedValue({})
    const onChanged = vi.fn()
    const root = mount(AdminMemberSessions, { memberId: 42, memberName: '홍길동', refreshKey: 0, onChanged })
    await flush()
    const endButton = findHostNode(findHostNode(root, node => node.type === 'li')!, node => node.type === 'button')!

    swal.confirmAction.mockResolvedValueOnce(false)
    triggerHost(endButton, 'onClick')
    await flush()
    expect(api.endSession).not.toHaveBeenCalled()

    swal.confirmAction.mockResolvedValueOnce(true)
    triggerHost(endButton, 'onClick')
    await flush()
    expect(swal.confirmAction).toHaveBeenLastCalledWith(expect.objectContaining({
      params: { name: '홍길동', device: 'iPhone', browser: 'Safari', ip: 'common.network.local' },
      destructive: true,
    }))
    expect(api.endSession).toHaveBeenCalledWith(42, 7)
    expect(onChanged).toHaveBeenCalledTimes(1)
  })

  it('ends every session after confirming and reports the count', async () => {
    api.getSessions.mockResolvedValue(page([session(1), session(2)], 2))
    api.endAllSessions.mockResolvedValue({ data: { deletedCount: 2 } })
    swal.confirmAction.mockResolvedValueOnce(true)
    const root = mount(AdminMemberSessions, { memberId: 42, memberName: '홍길동', refreshKey: 0 })
    await flush()
    triggerHost(buttons(root).find(button => hostText(button).includes('admin.memberDetail.actions.endAllSessions'))!, 'onClick')
    await flush()
    expect(api.endAllSessions).toHaveBeenCalledWith(42)
    expect(swal.toastSuccess).toHaveBeenCalledWith('admin.dashboard.messages.endAllSuccess:{"name":"홍길동","count":2}')
  })
})
