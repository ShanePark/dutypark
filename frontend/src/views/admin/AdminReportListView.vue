<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import type { AxiosResponse } from 'axios'
import { useAuthStore } from '@/stores/auth'
import { adminApi } from '@/api/admin'
import { useSwal } from '@/composables/useSwal'
import { useAdminModerationCounts } from '@/composables/useAdminModerationCounts'
import { resolveApiErrorMessage } from '@/utils/resolveApiError'
import { formatDisplayDateTime } from '@/utils/date'
import AdminNavTiles from '@/components/admin/AdminNavTiles.vue'
import AdminReportDetailModal from '@/components/admin/AdminReportDetailModal.vue'
import EmptyState from '@/components/common/EmptyState.vue'
import ErrorState from '@/components/common/ErrorState.vue'
import LoadingState from '@/components/common/LoadingState.vue'
import {
  createLatestRequestTracker,
  lastValidPage,
  parseReportListQuery,
  reportListQuery,
  type ReportListState,
} from './moderationListState'
import {
  MEMBER_STATUS_LABEL_KEYS,
  REPORT_ACTION_LABEL_KEYS,
  REPORT_DISMISS_REASON_LABEL_KEYS,
  REPORT_REASON_LABEL_KEYS,
  REPORT_STATUS_FILTER_LABEL_KEYS,
  REPORT_STATUS_LABEL_KEYS,
  REPORT_TARGET_TYPE_LABEL_KEYS,
  memberStatusToneClass,
  reportStatusToneClass,
} from '@/components/admin/adminModerationLabels'
import {
  formatReportElapsed,
  isReportConflict,
  isReportOverdue,
  reportActionErrorKey,
  reportSnapshotPreview,
  reportTargetRoute,
} from '@/components/admin/reportModeration'
import type {
  AdminReportDetailDto,
  AdminReportSummaryDto,
  ChangeReportDecisionRequest,
  DismissReportRequest,
  ReportStatusFilter,
  ResolveReportRequest,
} from '@/types/adminModeration'
import { ChevronLeft, ChevronRight, X } from '@lucide/vue'

const route = useRoute()
const router = useRouter()
const authStore = useAuthStore()
const { t } = useI18n()
const { confirmAction, toastSuccess } = useSwal()
const { loadReports } = useAdminModerationCounts()

const STATUS_FILTERS: { value: ReportStatusFilter }[] = [
  { value: 'OPEN' },
  { value: 'RESOLVED' },
  { value: 'DISMISSED' },
  { value: 'CANCELED' },
  { value: 'ALL' },
]

const EMPTY_TITLE_KEYS: Record<ReportStatusFilter, string> = {
  OPEN: 'admin.reports.empty.open',
  RESOLVED: 'admin.reports.empty.resolved',
  DISMISSED: 'admin.reports.empty.dismissed',
  CANCELED: 'admin.reports.empty.canceled',
  ALL: 'admin.reports.empty.all',
}

const listState = computed(() => parseReportListQuery(route.query))
const activeFilterLabelKey = computed(() => REPORT_STATUS_FILTER_LABEL_KEYS[listState.value.status])

const reports = ref<AdminReportSummaryDto[]>([])
const pageSize = 10
const totalElements = ref(0)
const totalPages = ref(0)
const isLoading = ref(false)
const loadError = ref<string | null>(null)

const showDetailModal = ref(false)
const selectedReportId = ref<string | null>(null)
const selectedReport = ref<AdminReportDetailDto | null>(null)
const isDetailLoading = ref(false)
const detailError = ref<string | null>(null)
const isWorking = ref(false)
const actionError = ref<string | null>(null)
let detailRequestId = 0
const reportRequestTracker = createLatestRequestTracker()

const memberFilterName = computed(() => {
  const memberId = listState.value.reportedMemberId
  if (memberId == null) return null
  const match = reports.value.find((report) => report.reportedMember?.id === memberId)
  return match?.reportedMember?.name ?? t('admin.reports.memberFilter.fallbackName', { id: memberId })
})

function updateListQuery(next: Partial<ReportListState>) {
  router.replace({ query: reportListQuery({ ...listState.value, ...next }) })
}

async function fetchReports() {
  const requestId = reportRequestTracker.start()
  const requested = parseReportListQuery(route.query)
  isLoading.value = true
  loadError.value = null
  try {
    const res = await adminApi.getReports(requested.status, requested.page, pageSize, requested.reportedMemberId)
    if (!reportRequestTracker.isLatest(requestId)) return

    const validPage = lastValidPage(requested.page, res.data.totalPages)
    if (validPage !== requested.page) {
      // The query watcher fetches the corrected page.
      updateListQuery({ page: validPage })
      return
    }

    reports.value = res.data.content
    totalElements.value = res.data.totalElements
    totalPages.value = res.data.totalPages
  } catch (error) {
    if (!reportRequestTracker.isLatest(requestId)) return
    console.error('Failed to fetch reports:', error)
    reports.value = []
    loadError.value = t('admin.reports.messages.loadFailed')
  } finally {
    if (reportRequestTracker.isLatest(requestId)) {
      isLoading.value = false
    }
  }
}

function selectStatusFilter(value: ReportStatusFilter) {
  if (listState.value.status === value) return
  updateListQuery({ status: value, page: 0 })
}

function clearMemberFilter() {
  updateListQuery({ reportedMemberId: null, status: listState.value.status, page: 0 })
}

function goToPage(target: number) {
  if (target >= 0 && target < totalPages.value) {
    updateListQuery({ page: target })
  }
}

async function fetchSelectedReport(reportId: string | null = selectedReportId.value, silent = false) {
  if (!reportId) return

  const requestId = ++detailRequestId
  if (!silent) {
    isDetailLoading.value = true
    detailError.value = null
  }

  try {
    const res = await adminApi.getReport(reportId)
    if (requestId !== detailRequestId) return
    selectedReport.value = res.data
  } catch (error) {
    console.error('Failed to fetch report detail:', error)
    if (requestId !== detailRequestId || silent) return
    selectedReport.value = null
    detailError.value = t('admin.reports.messages.loadDetailFailed')
  } finally {
    if (requestId === detailRequestId) {
      isDetailLoading.value = false
    }
  }
}

function openReportById(reportId: string) {
  selectedReportId.value = reportId
  selectedReport.value = null
  detailError.value = null
  actionError.value = null
  showDetailModal.value = true
  fetchSelectedReport(reportId)
}

function closeReportDetail() {
  showDetailModal.value = false
  selectedReportId.value = null
  selectedReport.value = null
  detailError.value = null
  actionError.value = null
  detailRequestId += 1
  isDetailLoading.value = false
}

async function refreshAfterChange() {
  await Promise.all([loadReports(true), fetchReports()])
}

function actionErrorMessage(error: unknown, fallbackKey: string) {
  const key = reportActionErrorKey(error)
  return key ? t(key) : resolveApiErrorMessage(error, { fallbackKey }, t)
}

async function runReportAction(
  reportId: string,
  request: () => Promise<AxiosResponse<AdminReportDetailDto>>,
  successKey: string,
  fallbackKey = 'admin.reports.messages.actionFailed',
) {
  // The panel may close or switch reports while this runs; only the same report takes the result.
  const isStillSelected = () => selectedReportId.value === reportId
  isWorking.value = true
  actionError.value = null
  try {
    const res = await request()
    if (isStillSelected()) selectedReport.value = res.data
    toastSuccess(t(successKey))
    await refreshAfterChange()
  } catch (error) {
    console.error('Failed to update report:', error)
    const message = actionErrorMessage(error, fallbackKey)
    if (isReportConflict(error)) {
      // The server moved past what is on screen: show the latest state under the explanation.
      if (isStillSelected()) actionError.value = t('admin.reports.errors.conflictRefreshed', { message })
      await Promise.all([isStillSelected() ? fetchSelectedReport(reportId, true) : null, refreshAfterChange()])
    } else if (isStillSelected()) {
      actionError.value = message
    }
  } finally {
    isWorking.value = false
  }
}

async function handleResolve(request: ResolveReportRequest) {
  if (isWorking.value) return
  const reportId = selectedReportId.value
  if (!reportId) return

  const sameTargetCount = request.includeSameTargetOpen ? selectedReport.value?.sameTargetOpenCount ?? 0 : 0
  const actions = request.actions.map((action) => t(REPORT_ACTION_LABEL_KEYS[action])).join(', ')
  const confirmed = await confirmAction({
    title: 'admin.reports.confirm.resolveTitle',
    message: sameTargetCount > 0
      ? 'admin.reports.confirm.resolveMessageWithSameTarget'
      : 'admin.reports.confirm.resolveMessage',
    params: { actions, count: sameTargetCount },
    confirmLabel: 'admin.reports.confirm.close',
    destructive: request.actions.some((action) => action !== 'RECORD_ONLY'),
  })
  if (!confirmed) return

  await runReportAction(reportId, () => adminApi.resolveReport(reportId, request), 'admin.reports.messages.resolveSuccess')
}

async function handleDismiss(request: DismissReportRequest) {
  if (isWorking.value) return
  const reportId = selectedReportId.value
  if (!reportId) return

  const sameTargetCount = request.includeSameTargetOpen ? selectedReport.value?.sameTargetOpenCount ?? 0 : 0
  const confirmed = await confirmAction({
    title: 'admin.reports.confirm.dismissTitle',
    message: sameTargetCount > 0
      ? 'admin.reports.confirm.dismissMessageWithSameTarget'
      : 'admin.reports.confirm.dismissMessage',
    params: { reason: t(REPORT_DISMISS_REASON_LABEL_KEYS[request.reason]), count: sameTargetCount },
    confirmLabel: 'admin.reports.confirm.close',
  })
  if (!confirmed) return

  await runReportAction(reportId, () => adminApi.dismissReport(reportId, request), 'admin.reports.messages.dismissSuccess')
}

async function handleChangeDecision(request: ChangeReportDecisionRequest) {
  if (isWorking.value) return
  const reportId = selectedReportId.value
  if (!reportId) return

  const confirmed = await confirmAction({
    title: request.status === 'RESOLVED'
      ? 'admin.reports.confirm.decisionToResolvedTitle'
      : 'admin.reports.confirm.decisionToDismissedTitle',
    message: 'admin.reports.confirm.decisionMessage',
    confirmLabel: 'admin.reports.confirm.decisionConfirm',
  })
  if (!confirmed) return

  await runReportAction(reportId, () => adminApi.changeReportDecision(reportId, request), 'admin.reports.messages.decisionSuccess')
}

async function handleSaveMemo(memo: string) {
  if (isWorking.value) return
  const reportId = selectedReportId.value
  if (!reportId) return

  isWorking.value = true
  actionError.value = null
  try {
    const res = await adminApi.updateReportMemo(reportId, memo.trim())
    if (selectedReportId.value === reportId) selectedReport.value = res.data
    toastSuccess(t('admin.reports.messages.memoSaved'))
  } catch (error) {
    console.error('Failed to save report memo:', error)
    if (selectedReportId.value === reportId) {
      actionError.value = actionErrorMessage(error, 'admin.reports.messages.memoFailed')
    }
  } finally {
    isWorking.value = false
  }
}

async function handleOpenTarget() {
  const target = selectedReport.value ? reportTargetRoute(selectedReport.value) : null
  if (!target) return
  closeReportDetail()
  await router.push(target)
}

watch(() => route.query, () => {
  if (authStore.isAdmin) fetchReports()
})

onMounted(() => {
  if (!authStore.isAdmin) {
    router.replace('/')
    return
  }
  fetchReports()
})
</script>

<template>
  <div class="max-w-4xl mx-auto px-4 py-6">
    <AdminNavTiles active="reports" />

    <div class="rounded-xl bg-dp-bg-card border border-dp-border-primary">
      <div class="p-4 border-b border-dp-border-primary">
        <div class="flex flex-col gap-3">
          <div>
            <h2 class="text-lg font-semibold text-dp-text-primary">{{ t('admin.reports.title') }}</h2>
            <p v-if="!loadError" class="text-sm text-dp-text-secondary" aria-live="polite">
              {{ t('admin.reports.count', { filter: t(activeFilterLabelKey), count: totalElements }) }}
            </p>
          </div>
          <div class="grid grid-cols-6 gap-2 min-[30rem]:flex min-[30rem]:flex-wrap" role="group" :aria-label="t('admin.reports.filtersLabel')">
            <button
              v-for="option in STATUS_FILTERS"
              :key="option.value"
              type="button"
              class="col-span-2 nth-[n+4]:col-span-3 min-h-11 px-1 min-[30rem]:min-h-9 min-[30rem]:px-3 py-1.5 text-sm font-medium rounded-lg transition cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
              :class="listState.status === option.value
                ? 'bg-dp-surface-strong text-dp-text-on-dark'
                : 'bg-dp-bg-tertiary text-dp-text-secondary hover-interactive'"
              :aria-pressed="listState.status === option.value"
              @click="selectStatusFilter(option.value)"
            >
              {{ t(REPORT_STATUS_FILTER_LABEL_KEYS[option.value]) }}
            </button>
          </div>
          <div v-if="listState.reportedMemberId != null" class="flex">
            <span class="inline-flex min-h-9 items-center gap-1 rounded-full bg-dp-accent-soft pl-3 pr-1 text-sm font-semibold text-dp-accent">
              {{ t('admin.reports.memberFilter.label', { name: memberFilterName }) }}
              <button
                type="button"
                class="inline-flex h-7 w-7 items-center justify-center rounded-full cursor-pointer hover:bg-dp-bg-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
                :aria-label="t('admin.reports.memberFilter.clear')"
                @click="clearMemberFilter"
              >
                <X class="w-4 h-4" aria-hidden="true" />
              </button>
            </span>
          </div>
        </div>
      </div>

      <div>
        <LoadingState v-if="isLoading" size="section" />

        <ErrorState
          v-else-if="loadError"
          size="section"
          :message="loadError"
          @retry="fetchReports()"
        />

        <EmptyState
          v-else-if="reports.length === 0"
          :title="t(EMPTY_TITLE_KEYS[listState.status])"
        />

        <ul v-else>
          <li v-for="report in reports" :key="report.id" class="border-b border-dp-border-secondary last:border-b-0">
            <button
              type="button"
              class="block w-full p-4 text-left cursor-pointer transition hover:bg-dp-bg-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-dp-accent-ring"
              @click="openReportById(report.id)"
            >
              <div class="flex items-start justify-between gap-3">
                <div class="min-w-0">
                  <div class="flex flex-wrap items-center gap-1.5">
                    <span
                      class="inline-flex items-center rounded-full px-2.5 py-1 text-xs font-bold"
                      :class="reportStatusToneClass(report.status)"
                    >{{ t(REPORT_STATUS_LABEL_KEYS[report.status]) }}</span>
                    <span class="inline-flex items-center rounded-full px-2.5 py-1 text-xs font-bold bg-dp-accent-soft text-dp-accent">
                      {{ t(REPORT_REASON_LABEL_KEYS[report.reason]) }}
                    </span>
                    <span class="inline-flex items-center rounded-full px-2.5 py-1 text-xs font-bold bg-dp-bg-tertiary text-dp-text-secondary">
                      {{ t(REPORT_TARGET_TYPE_LABEL_KEYS[report.targetType]) }}
                    </span>
                    <span
                      v-if="report.reportedMember && report.reportedMember.status !== 'ACTIVE'"
                      class="inline-flex items-center rounded-full px-2.5 py-1 text-xs font-bold"
                      :class="memberStatusToneClass(report.reportedMember.status)"
                    >{{ t(MEMBER_STATUS_LABEL_KEYS[report.reportedMember.status]) }}</span>
                    <span
                      v-if="isReportOverdue(report)"
                      class="inline-flex items-center rounded-full px-2.5 py-1 text-xs font-bold bg-dp-danger-soft text-dp-danger"
                    >{{ t('admin.reports.row.overdue') }}</span>
                  </div>
                  <p class="mt-2 font-medium truncate text-dp-text-primary">
                    {{ t('admin.reports.row.reportedMember', { name: report.reportedMemberName || t('admin.reports.detail.values.unknownAuthor') }) }}
                  </p>
                  <p class="text-sm truncate text-dp-text-secondary">{{ reportSnapshotPreview(report.snapshotPreview) }}</p>
                  <p class="mt-1 text-xs text-dp-text-muted">
                    {{ t('admin.reports.row.reporter', { name: report.reporterName }) }}
                  </p>
                </div>
                <div class="flex flex-col items-end gap-1 flex-shrink-0 text-dp-text-muted">
                  <span class="text-xs whitespace-nowrap">{{ formatDisplayDateTime(report.createdAt) }}</span>
                  <span
                    class="text-xs font-semibold whitespace-nowrap"
                    :class="isReportOverdue(report) ? 'text-dp-danger' : 'text-dp-text-secondary'"
                  >
                    {{ formatReportElapsed(report, t) }}
                  </span>
                  <ChevronRight class="w-4 h-4" aria-hidden="true" />
                </div>
              </div>
            </button>
          </li>
        </ul>
      </div>

      <nav
        v-if="totalPages > 1 && !loadError"
        class="p-4 flex items-center justify-between gap-2 border-t border-dp-border-primary"
        :aria-label="t('admin.reports.paginationLabel')"
      >
        <p class="text-sm text-dp-text-secondary">
          {{ t('admin.reports.pagination', {
            total: totalElements,
            start: listState.page * pageSize + 1,
            end: Math.min((listState.page + 1) * pageSize, totalElements),
          }) }}
        </p>
        <div class="flex items-center gap-2">
          <button
            type="button"
            :disabled="listState.page === 0"
            class="inline-flex h-11 w-11 items-center justify-center rounded-lg transition cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed bg-dp-bg-tertiary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
            :aria-label="t('admin.reports.paginationPrevious')"
            @click="goToPage(listState.page - 1)"
          >
            <ChevronLeft class="w-4 h-4 text-dp-text-secondary" aria-hidden="true" />
          </button>
          <span class="text-sm px-2 text-dp-text-primary" aria-current="page">{{ listState.page + 1 }} / {{ totalPages }}</span>
          <button
            type="button"
            :disabled="listState.page >= totalPages - 1"
            class="inline-flex h-11 w-11 items-center justify-center rounded-lg transition cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed bg-dp-bg-tertiary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
            :aria-label="t('admin.reports.paginationNext')"
            @click="goToPage(listState.page + 1)"
          >
            <ChevronRight class="w-4 h-4 text-dp-text-secondary" aria-hidden="true" />
          </button>
        </div>
      </nav>
    </div>

    <AdminReportDetailModal
      :open="showDetailModal"
      :report="selectedReport"
      :loading="isDetailLoading"
      :load-error="detailError"
      :working="isWorking"
      :action-error="actionError"
      @close="closeReportDetail"
      @retry="fetchSelectedReport()"
      @resolve="handleResolve"
      @dismiss="handleDismiss"
      @change-decision="handleChangeDecision"
      @save-memo="handleSaveMemo"
      @open-report="openReportById"
      @open-target="handleOpenTarget"
    />
  </div>
</template>
