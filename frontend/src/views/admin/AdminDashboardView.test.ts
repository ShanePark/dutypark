import { beforeEach, describe, expect, it, vi } from 'vitest'
import { h, nextTick, reactive, ref } from 'vue'
import { createHostWrapper, mountHost } from '@/test/hostRenderer'
import AdminDashboardView from './AdminDashboardView.vue'

const api = vi.hoisted(() => ({ getMembers: vi.fn(), getSummary: vi.fn(), getMember: vi.fn() }))
const router = vi.hoisted(() => ({ replace: vi.fn(), push: vi.fn() }))
const route = vi.hoisted(() => ({ query: {} as Record<string, string> }))

vi.mock('vue-i18n', async importOriginal => ({
  ...(await importOriginal<typeof import('vue-i18n')>()),
  useI18n: () => ({ t: (key: string) => key, locale: ref('ko') }),
}))
vi.mock('vue-router', () => ({ useRoute: () => reactive(route), useRouter: () => router }))
vi.mock('@/stores/auth', () => ({ useAuthStore: () => ({ isAdmin: true }) }))
vi.mock('@/api/adminMembers', () => ({ default: api }))
vi.mock('@/api/auth', () => ({ authApi: {} }))
vi.mock('@/composables/useSwal', () => ({ useSwal: () => ({}) }))
vi.mock('@/components/admin/AdminNavTiles.vue', () => ({ default: { render: () => null } }))
vi.mock('@/components/admin/AdminMemberDetailModal.vue', () => ({ default: { render: () => null } }))
vi.mock('@/components/admin/AdminMemberStats.vue', () => ({ default: { render: () => null } }))
vi.mock('@/components/admin/AdminMemberFilters.vue', () => ({ default: { render: () => null } }))
vi.mock('@/components/admin/AdminMemberTable.vue', () => ({ default: { render: () => null } }))
vi.mock('@/components/admin/AdminMemberCards.vue', () => ({ default: { render: () => null } }))
vi.mock('@/components/admin/AdminMemberPagination.vue', () => ({ default: { render: () => null } }))
vi.mock('@/components/admin/AdminMemberSuspendDialog.vue', () => ({ default: { render: () => null } }))
vi.mock('@/components/common/BaseModal.vue', () => ({ default: { render: () => null } }))

async function flush() {
  for (let index = 0; index < 5; index += 1) await nextTick()
  await new Promise(resolve => setTimeout(resolve, 0))
}

describe('AdminDashboardView member list paging', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    api.getSummary.mockResolvedValue({ data: null })
  })

  it('goes back to the first page when the results run out', async () => {
    route.query = { page: '3' }
    api.getMembers.mockResolvedValue({ data: { content: [], totalElements: 0, totalPages: 0 } })
    mountHost(createHostWrapper(() => h(AdminDashboardView)))
    await flush()
    expect(router.replace).toHaveBeenCalledWith({ query: {} })
  })

  it('goes to the last page when the results shrink below the current one', async () => {
    route.query = { page: '5' }
    api.getMembers.mockResolvedValue({ data: { content: [], totalElements: 30, totalPages: 2 } })
    mountHost(createHostWrapper(() => h(AdminDashboardView)))
    await flush()
    expect(router.replace).toHaveBeenCalledWith({ query: { page: '2' } })
  })
})
