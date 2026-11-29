<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { Loader2, SearchX, Users, X } from '@lucide/vue'
import { useAuthStore } from '@/stores/auth'
import adminMembersApi from '@/api/adminMembers'
import { authApi } from '@/api/auth'
import { useSwal } from '@/composables/useSwal'
import type { AdminMemberDetail, AdminMemberListItem, AdminMemberRef, AdminMemberSort, AdminMemberSummary } from '@/types/adminMembers'
import { resolveApiErrorMessage } from '@/utils/resolveApiError'
import BaseModal from '@/components/common/BaseModal.vue'
import LoadingState from '@/components/common/LoadingState.vue'
import ErrorState from '@/components/common/ErrorState.vue'
import EmptyState from '@/components/common/EmptyState.vue'
import InlineErrorMessage from '@/components/common/InlineErrorMessage.vue'
import AdminNavTiles from '@/components/admin/AdminNavTiles.vue'
import AdminMemberDetailModal from '@/components/admin/AdminMemberDetailModal.vue'
import AdminMemberStats from '@/components/admin/AdminMemberStats.vue'
import AdminMemberFilters from '@/components/admin/AdminMemberFilters.vue'
import AdminMemberTable from '@/components/admin/AdminMemberTable.vue'
import AdminMemberCards from '@/components/admin/AdminMemberCards.vue'
import AdminMemberPagination from '@/components/admin/AdminMemberPagination.vue'
import AdminMemberSuspendDialog from '@/components/admin/AdminMemberSuspendDialog.vue'
import {
  clearMemberListFilters,
  hasMemberListFilters,
  parseMemberListQuery,
  parseOpenMemberId,
  toMemberListParams,
  toMemberListQuery,
  toggleMemberSort,
  type AdminMemberListState,
} from '@/components/admin/adminMemberListQuery'
import { memberActionErrorMessage } from '@/components/admin/adminMemberPresentation'
import { applyMemberStat, type AdminMemberStatKey } from './adminDashboardStats'
import { createLatestRequestTracker, lastValidPage } from './moderationListState'

const SEARCH_DEBOUNCE_MS = 300

const route = useRoute()
const router = useRouter()
const authStore = useAuthStore()
const { t } = useI18n()
const { showSuccess, showError, confirmAction, toastSuccess } = useSwal()

const listState = computed(() => parseMemberListQuery(route.query))
const openMemberId = computed(() => parseOpenMemberId(route.query))
const listKey = computed(() => JSON.stringify(toMemberListParams(listState.value)))

function navigate(state: AdminMemberListState, memberId: number | null = openMemberId.value) {
  const query: Record<string, string> = toMemberListQuery(state)
  if (memberId !== null) query.member = String(memberId)
  router.replace({ query })
}

// List

const members = ref<AdminMemberListItem[]>([])
const totalElements = ref(0)
const totalPages = ref(0)
const hasLoadedList = ref(false)
const isListLoading = ref(false)
const listError = ref<string | null>(null)
const now = ref(new Date())
const listTracker = createLatestRequestTracker()
let listAbort: AbortController | null = null

async function fetchMembers() {
  const requestId = listTracker.start()
  listAbort?.abort()
  const abort = new AbortController()
  listAbort = abort
  isListLoading.value = true
  listError.value = null
  const state = listState.value
  try {
    const { data } = await adminMembersApi.getMembers(toMemberListParams(state), abort.signal)
    if (!listTracker.isLatest(requestId)) return
    const validPage = lastValidPage(state.page, data.totalPages)
    if (validPage !== state.page) {
      // The list watcher fetches the corrected page.
      navigate({ ...state, page: validPage })
      return
    }
    members.value = data.content
    totalElements.value = data.totalElements
    totalPages.value = data.totalPages
    now.value = new Date()
    hasLoadedList.value = true
  } catch (error) {
    if (!listTracker.isLatest(requestId)) return
    listError.value = resolveApiErrorMessage(error, { fallbackKey: 'admin.dashboard.messages.loadMembersFailed' }, t)
  } finally {
    if (listTracker.isLatest(requestId)) isListLoading.value = false
  }
}

const filtered = computed(() => hasMemberListFilters(listState.value))

// Search

const searchText = ref(listState.value.q)
let searchTimer: ReturnType<typeof setTimeout> | null = null

watch(searchText, (text) => {
  if (searchTimer) clearTimeout(searchTimer)
  searchTimer = setTimeout(() => {
    searchTimer = null
    if (text.trim() !== listState.value.q.trim()) navigate({ ...listState.value, q: text.trim(), page: 0 })
  }, SEARCH_DEBOUNCE_MS)
})

// Back/forward and stat clicks change the query without typing.
watch(() => listState.value.q, (q) => {
  if (!searchTimer && q.trim() !== searchText.value.trim()) searchText.value = q
})

function changeList(state: AdminMemberListState) {
  navigate(state)
}

function clearFilters() {
  if (searchTimer) clearTimeout(searchTimer)
  searchTimer = null
  searchText.value = ''
  navigate(clearMemberListFilters(listState.value))
}

function sortBy(sort: AdminMemberSort) {
  navigate(toggleMemberSort(listState.value, sort))
}

function goToPage(page: number) {
  if (page < 0 || page >= totalPages.value) return
  navigate({ ...listState.value, page })
}

function changePageSize(size: number) {
  navigate({ ...listState.value, size, page: 0 })
}

// Stats

const summary = ref<AdminMemberSummary | null>(null)
const summaryFailed = ref(false)

async function fetchSummary() {
  summaryFailed.value = false
  try {
    const { data } = await adminMembersApi.getSummary()
    summary.value = data
  } catch {
    summaryFailed.value = true
  }
}

function applyStat(key: AdminMemberStatKey) {
  if (!summary.value) return
  if (searchTimer) clearTimeout(searchTimer)
  searchTimer = null
  const next = applyMemberStat(listState.value, key, summary.value)
  searchText.value = next.q
  navigate(next)
}

// Detail drawer

const memberDetail = ref<AdminMemberDetail | null>(null)
const isDetailLoading = ref(false)
const detailError = ref<string | null>(null)
const refreshKey = ref(0)
const detailTracker = createLatestRequestTracker()

const drawerMember = computed<AdminMemberRef | null>(() => {
  const id = openMemberId.value
  if (id === null) return null
  const row = members.value.find(member => member.id === id)
  if (row) return { id: row.id, name: row.name }
  if (memberDetail.value?.id === id) return { id, name: memberDetail.value.name }
  return { id, name: '' }
})

async function fetchMemberDetail(memberId: number) {
  const requestId = detailTracker.start()
  isDetailLoading.value = true
  detailError.value = null
  try {
    const { data } = await adminMembersApi.getMember(memberId)
    if (detailTracker.isLatest(requestId)) memberDetail.value = data
  } catch (error) {
    if (detailTracker.isLatest(requestId)) {
      detailError.value = resolveApiErrorMessage(error, { fallbackKey: 'admin.dashboard.messages.loadMemberDetailFailed' }, t)
    }
  } finally {
    if (detailTracker.isLatest(requestId)) isDetailLoading.value = false
  }
}

function openMember(member: Pick<AdminMemberListItem, 'id'>) {
  navigate(listState.value, member.id)
}

function openMemberById(memberId: number) {
  navigate(listState.value, memberId)
}

function closeMemberDetail() {
  navigate(listState.value, null)
}

function retryMemberDetail() {
  if (openMemberId.value !== null) fetchMemberDetail(openMemberId.value)
}

/** After an action the list row, the stats, the detail, its sessions and its history may all have changed. */
function refreshAfterAction() {
  fetchMembers()
  fetchSummary()
  if (openMemberId.value !== null) fetchMemberDetail(openMemberId.value)
  refreshKey.value += 1
}

async function goToMemberSchedule(memberId: number) {
  await router.push({ name: 'duty', params: { id: String(memberId) } })
}

// Suspension

const isSuspensionWorking = ref(false)
const suspendTarget = ref<AdminMemberRef | null>(null)
const suspendError = ref<string | null>(null)

function handleSuspendMember(member: AdminMemberRef) {
  suspendError.value = null
  suspendTarget.value = member
}

function closeSuspendDialog() {
  if (!isSuspensionWorking.value) suspendTarget.value = null
}

async function confirmSuspend(reason: string) {
  const member = suspendTarget.value
  if (!member || isSuspensionWorking.value) return
  isSuspensionWorking.value = true
  suspendError.value = null
  try {
    await adminMembersApi.suspend(member.id, reason)
    suspendTarget.value = null
    toastSuccess(t('admin.memberDetail.suspension.suspendSuccess', { name: member.name }))
    refreshAfterAction()
  } catch (error) {
    suspendError.value = memberActionErrorMessage(error, 'admin.memberDetail.suspension.suspendFailed', t)
  } finally {
    isSuspensionWorking.value = false
  }
}

async function handleUnsuspendMember(member: AdminMemberRef) {
  if (isSuspensionWorking.value) return
  const confirmed = await confirmAction({
    title: 'admin.memberDetail.suspension.unsuspendConfirm',
    params: { name: member.name },
    confirmLabel: 'admin.memberDetail.suspension.unsuspend',
  })
  if (!confirmed) return
  isSuspensionWorking.value = true
  try {
    await adminMembersApi.unsuspend(member.id)
    toastSuccess(t('admin.memberDetail.suspension.unsuspendSuccess', { name: member.name }))
    refreshAfterAction()
  } catch (error) {
    showError(memberActionErrorMessage(error, 'admin.memberDetail.suspension.unsuspendFailed', t))
  } finally {
    isSuspensionWorking.value = false
  }
}

// Password

const showPasswordModal = ref(false)
const passwordTargetMember = ref<AdminMemberRef | null>(null)
const newPassword = ref('')
const confirmPassword = ref('')
const passwordError = ref('')
const changingPassword = ref(false)

const passwordHint = computed(() => {
  if (!newPassword.value || !confirmPassword.value) return t('admin.dashboard.password.validation.required')
  if (newPassword.value.length < 8) return t('admin.dashboard.password.validation.min')
  if (newPassword.value !== confirmPassword.value) return t('admin.dashboard.password.validation.mismatch')
  return ''
})
const isPasswordSubmitDisabled = computed(() => changingPassword.value || Boolean(passwordHint.value))

function openPasswordModal(member: AdminMemberRef) {
  passwordTargetMember.value = member
  newPassword.value = ''
  confirmPassword.value = ''
  passwordError.value = ''
  showPasswordModal.value = true
}

function closePasswordModal() {
  if (changingPassword.value) return
  showPasswordModal.value = false
  passwordTargetMember.value = null
}

async function handleChangePassword() {
  const member = passwordTargetMember.value
  if (!member) return
  if (passwordHint.value) {
    passwordError.value = passwordHint.value
    return
  }
  changingPassword.value = true
  try {
    await authApi.changePassword({ memberId: member.id, newPassword: newPassword.value })
    changingPassword.value = false
    closePasswordModal()
    showSuccess(t('admin.dashboard.messages.changePasswordSuccess', { name: member.name }))
    refreshAfterAction()
  } catch (error) {
    passwordError.value = resolveApiErrorMessage(error, { fallbackKey: 'admin.dashboard.messages.changePasswordFailed' }, t)
  } finally {
    changingPassword.value = false
  }
}

// Wiring

watch(listKey, () => {
  if (authStore.isAdmin) fetchMembers()
})

watch(openMemberId, (memberId) => {
  if (memberId === null) return
  if (memberDetail.value?.id !== memberId) memberDetail.value = null
  if (authStore.isAdmin) fetchMemberDetail(memberId)
})

onMounted(() => {
  if (!authStore.isAdmin) {
    router.replace('/')
    return
  }
  fetchMembers()
  fetchSummary()
  if (openMemberId.value !== null) fetchMemberDetail(openMemberId.value)
})

onUnmounted(() => {
  if (searchTimer) clearTimeout(searchTimer)
  listAbort?.abort()
})
</script>

<template>
  <div class="max-w-6xl mx-auto px-4 py-6">
    <AdminNavTiles active="members" />

    <AdminMemberStats
      class="mb-4"
      :summary="summary"
      :state="listState"
      :load-failed="summaryFailed"
      @apply="applyStat"
      @retry="fetchSummary"
    />

    <div class="rounded-xl bg-dp-bg-card border border-dp-border-primary">
      <div class="p-4 border-b border-dp-border-primary">
        <div class="flex items-center justify-between gap-2 mb-3">
          <h2 class="text-lg font-semibold text-dp-text-primary">{{ t('admin.dashboard.title') }}</h2>
          <Loader2 v-if="isListLoading && hasLoadedList" class="w-4 h-4 animate-spin text-dp-text-muted" :aria-label="t('common.states.loading')" />
        </div>
        <AdminMemberFilters
          v-model:search-text="searchText"
          :state="listState"
          @change="changeList"
          @clear="clearFilters"
        />
      </div>

      <LoadingState v-if="isListLoading && !hasLoadedList" size="section" />
      <ErrorState
        v-else-if="listError"
        size="section"
        :message="listError"
        :retrying="isListLoading"
        @retry="fetchMembers"
      />
      <EmptyState
        v-else-if="!members.length"
        :icon="filtered ? SearchX : Users"
        :title="filtered ? t('admin.dashboard.empty.filteredTitle') : t('admin.dashboard.empty.title')"
        :description="filtered ? t('admin.dashboard.empty.filteredDescription') : undefined"
        :action-label="filtered ? t('admin.dashboard.filters.clear') : undefined"
        @action="clearFilters"
      />
      <template v-else>
        <div class="hidden md:block" :class="{ 'opacity-60 transition-opacity': isListLoading }">
          <AdminMemberTable
            :members="members"
            :state="listState"
            :selected-id="openMemberId"
            :now="now"
            @open="openMember"
            @sort="sortBy"
          />
        </div>
        <div class="md:hidden" :class="{ 'opacity-60 transition-opacity': isListLoading }">
          <AdminMemberCards :members="members" :now="now" @open="openMember" />
        </div>
      </template>

      <div v-if="hasLoadedList && !listError && members.length" class="border-t border-dp-border-primary">
        <AdminMemberPagination
          :page="listState.page"
          :total-pages="totalPages"
          :total-elements="totalElements"
          :size="listState.size"
          @page="goToPage"
          @size="changePageSize"
        />
      </div>
    </div>

    <AdminMemberDetailModal
      :open="openMemberId !== null"
      :member="drawerMember"
      :member-detail="memberDetail"
      :loading="isDetailLoading"
      :load-error="detailError"
      :suspension-working="isSuspensionWorking"
      :current-admin-id="authStore.user?.id ?? null"
      :refresh-key="refreshKey"
      @close="closeMemberDetail"
      @retry="retryMemberDetail"
      @go-to-schedule="goToMemberSchedule"
      @change-password="openPasswordModal"
      @suspend="handleSuspendMember"
      @unsuspend="handleUnsuspendMember"
      @open-member="openMemberById"
      @sessions-changed="refreshAfterAction"
    />

    <AdminMemberSuspendDialog
      :open="suspendTarget !== null"
      :member-name="suspendTarget?.name ?? ''"
      :working="isSuspensionWorking"
      :error="suspendError"
      @close="closeSuspendDialog"
      @confirm="confirmSuspend"
    />

    <BaseModal
      :is-open="showPasswordModal"
      size="md"
      height="fit"
      rounded
      z-index="admin"
      aria-labelledby="admin-password-title"
      @close="closePasswordModal"
    >
      <form @submit.prevent="handleChangePassword">
        <div class="modal-header">
          <div>
            <h2 id="admin-password-title">{{ t('admin.dashboard.password.modalTitle') }}</h2>
            <p class="mt-1 text-sm text-dp-text-secondary">
              {{ t('admin.dashboard.password.modalDescription', { name: passwordTargetMember?.name ?? '' }) }}
            </p>
          </div>
          <button
            type="button"
            class="p-1.5 rounded-full hover-close-btn cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
            :aria-label="t('common.actions.close')"
            @click="closePasswordModal"
          >
            <X class="w-5 h-5 text-dp-text-primary" aria-hidden="true" />
          </button>
        </div>
        <div class="modal-body-form">
          <p class="rounded-lg px-3 py-2 text-sm bg-dp-warning-soft text-dp-warning">{{ t('admin.dashboard.password.warning') }}</p>
          <div>
            <label for="admin-new-password" class="form-label">{{ t('admin.dashboard.password.newLabel') }}</label>
            <input
              id="admin-new-password"
              v-model="newPassword"
              type="password"
              autocomplete="new-password"
              class="form-control-neutral"
              :placeholder="t('admin.dashboard.password.newPlaceholder')"
            />
          </div>
          <div>
            <label for="admin-confirm-password" class="form-label">{{ t('admin.dashboard.password.confirmLabel') }}</label>
            <input
              id="admin-confirm-password"
              v-model="confirmPassword"
              type="password"
              autocomplete="new-password"
              class="form-control-neutral"
              :placeholder="t('admin.dashboard.password.confirmPlaceholder')"
            />
          </div>
        </div>
        <InlineErrorMessage :message="passwordError" />
        <div class="modal-actions modal-actions-end modal-footer-safe">
          <button
            type="button"
            class="flex-1 sm:flex-none px-4 py-2 text-sm font-medium rounded-lg transition disabled:opacity-50 cursor-pointer bg-dp-bg-tertiary text-dp-text-primary hover-interactive focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
            :disabled="changingPassword"
            @click="closePasswordModal"
          >
            {{ t('common.actions.cancel') }}
          </button>
          <button
            type="submit"
            class="flex-1 sm:flex-none px-4 py-2 text-sm font-medium text-dp-text-on-dark bg-dp-surface-strong hover:bg-dp-surface-strong-hover rounded-lg transition disabled:opacity-50 disabled:cursor-not-allowed flex items-center justify-center gap-2 cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
            :disabled="isPasswordSubmitDisabled"
          >
            <Loader2 v-if="changingPassword" class="w-4 h-4 animate-spin" aria-hidden="true" />
            {{ changingPassword ? t('admin.dashboard.password.changing') : t('admin.dashboard.password.change') }}
          </button>
        </div>
      </form>
    </BaseModal>
  </div>
</template>
