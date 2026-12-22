<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import BaseModal from '@/components/common/BaseModal.vue'
import CharacterCounter from '@/components/common/CharacterCounter.vue'
import ErrorState from '@/components/common/ErrorState.vue'
import InlineErrorMessage from '@/components/common/InlineErrorMessage.vue'
import LoadingState from '@/components/common/LoadingState.vue'
import ReportPhotoComparison from './ReportPhotoComparison.vue'
import { formatDisplayDateTime } from '@/utils/date'
import { getVisibilityLabel } from '@/utils/visibility'
import type {
  AdminActionLogDto,
  AdminReportDetailDto,
  ChangeReportDecisionRequest,
  DismissReportRequest,
  ReportAction,
  ReportDismissReason,
  ResolveReportRequest,
} from '@/types/adminModeration'
import {
  ADMIN_ACTION_TYPE_LABEL_KEYS,
  MEMBER_STATUS_LABEL_KEYS,
  REPORT_ACTION_LABEL_KEYS,
  REPORT_DISMISS_REASON_LABEL_KEYS,
  REPORT_REASON_LABEL_KEYS,
  REPORT_STATUS_LABEL_KEYS,
  REPORT_TARGET_TYPE_LABEL_KEYS,
  memberStatusToneClass,
  reportStatusToneClass,
} from './adminModerationLabels'
import {
  DECISION_REASON_MAX_LENGTH,
  REPORT_MEMO_MAX_LENGTH,
  buildDecisionRequest,
  buildDismissRequest,
  buildResolveRequest,
  decisionTargetStatus,
  formatReportElapsed,
  hasDestructiveAction,
  isReportOverdue,
  parseReportSnapshot,
  reportActionOptions,
  reportTargetRoute,
  toggleReportAction,
} from './reportModeration'
import { ChevronRight, X } from '@lucide/vue'

const props = defineProps<{
  open: boolean
  report: AdminReportDetailDto | null
  loading: boolean
  loadError: string | null
  working: boolean
  actionError: string | null
}>()

const emit = defineEmits<{
  close: []
  retry: []
  resolve: [request: ResolveReportRequest]
  dismiss: [request: DismissReportRequest]
  changeDecision: [request: ChangeReportDecisionRequest]
  saveMemo: [memo: string]
  openReport: [reportId: string]
  openTarget: []
}>()

const { t } = useI18n()

const DISMISS_REASONS: ReportDismissReason[] = ['NOT_VIOLATION', 'DUPLICATE', 'INSUFFICIENT_INFO', 'OTHER']

const memo = ref('')
const mode = ref<'resolve' | 'dismiss' | null>(null)
const selectedActions = ref<ReportAction[]>([])
const dismissReason = ref<ReportDismissReason | null>(null)
const includeSameTargetOpen = ref(true)
const decisionFormOpen = ref(false)
const decisionReason = ref('')
const decisionDismissReason = ref<ReportDismissReason | null>(null)

// Keyed on the id, not the object: a refreshed copy of the SAME report must not discard a memo being typed.
watch(
  () => props.report?.id ?? null,
  () => {
    memo.value = props.report?.adminMemo ?? ''
  },
  { immediate: true },
)

// A new report, or the same one after its status moved, starts with no half-made decision.
watch(
  () => [props.report?.id ?? null, props.report?.status ?? null],
  () => {
    mode.value = null
    selectedActions.value = []
    dismissReason.value = null
    includeSameTargetOpen.value = true
    decisionFormOpen.value = false
    decisionReason.value = ''
    decisionDismissReason.value = null
  },
  { immediate: true },
)

const isOpenReport = computed(() => props.report?.status === 'OPEN')
const isMemberTarget = computed(() => props.report?.targetType === 'MEMBER')
const reportedMember = computed(() => props.report?.reportedMember ?? null)
const hasTargetLink = computed(() => (props.report ? reportTargetRoute(props.report) !== null : false))
const sameTargetOpenCount = computed(() => props.report?.sameTargetOpenCount ?? 0)
const closesSameTarget = computed(() => includeSameTargetOpen.value && sameTargetOpenCount.value > 0)

const actionOptions = computed(() => (props.report ? reportActionOptions(props.report) : []))
const recordOnlyOptions = computed(() => actionOptions.value.filter((option) => !option.destructive))
const destructiveOptions = computed(() => actionOptions.value.filter((option) => option.destructive))
const destructiveSelected = computed(() => hasDestructiveAction(selectedActions.value))

const resolveRequest = computed(() => props.report
  ? buildResolveRequest(props.report, {
    actions: selectedActions.value,
    memo: memo.value,
    includeSameTargetOpen: closesSameTarget.value,
  })
  : null)

const dismissRequest = computed(() => buildDismissRequest({
  reason: dismissReason.value,
  memo: memo.value,
  includeSameTargetOpen: closesSameTarget.value,
}))

const decisionTarget = computed(() => (props.report ? decisionTargetStatus(props.report.status) : null))
const decisionRequest = computed(() => props.report
  ? buildDecisionRequest(props.report.status, decisionDismissReason.value, decisionReason.value)
  : null)

const memoDirty = computed(() => memo.value.trim() !== (props.report?.adminMemo ?? '').trim())

const snapshotEntries = computed(() => parseReportSnapshot(props.report?.contentSnapshot))

const reportedMemberLabel = computed(() =>
  props.report?.reportedMemberName || t('admin.reports.detail.values.unknownAuthor'))

interface EvidenceRevision {
  version: number
  actorId: number | null
  actorName: string | null
  source: string
  editedAt: string
  changedFields: string[]
}
const evidenceHistory = computed<EvidenceRevision[]>(() => {
  try { return JSON.parse(props.report?.scheduleEvidence ?? '{}').history ?? [] }
  catch { return [] }
})

// An actor id without a name is a member whose account was already deleted when the report was made.
function revisionActorLabel(revision: EvidenceRevision) {
  if (revision.actorName) return revision.actorName
  return revision.actorId == null ? revision.source : t('admin.reports.detail.values.withdrawnMember')
}

function formatDateTime(value: string | null) {
  return value ? formatDisplayDateTime(value) : t('admin.reports.detail.values.none')
}

function toggleAction(action: ReportAction) {
  selectedActions.value = toggleReportAction(selectedActions.value, action)
}

function selectMode(next: 'resolve' | 'dismiss') {
  mode.value = mode.value === next ? null : next
}

function submitResolve() {
  if (resolveRequest.value) emit('resolve', resolveRequest.value)
}

function submitDismiss() {
  if (dismissRequest.value) emit('dismiss', dismissRequest.value)
}

function submitDecision() {
  if (decisionRequest.value) emit('changeDecision', decisionRequest.value)
}

function historyActionLabel(entry: AdminActionLogDto) {
  const key = ADMIN_ACTION_TYPE_LABEL_KEYS[entry.action as keyof typeof ADMIN_ACTION_TYPE_LABEL_KEYS]
  return key ? t(key) : entry.action
}

function statusLabel(value: unknown) {
  return typeof value === 'string' && value in REPORT_STATUS_LABEL_KEYS
    ? t(REPORT_STATUS_LABEL_KEYS[value as keyof typeof REPORT_STATUS_LABEL_KEYS])
    : null
}

// Known keys are summarised; anything else in `details` is ignored, as the contract asks.
function historySummary(entry: AdminActionLogDto): string[] {
  const details = entry.details ?? {}
  const lines: string[] = []
  if (entry.action === 'CHANGE_REPORT_DECISION') {
    const from = statusLabel(details.fromStatus)
    const to = statusLabel(details.toStatus)
    if (from && to) lines.push(t('admin.reports.history.decisionChange', { from, to }))
  }
  if (entry.action === 'CLOSE_REPORT') {
    const status = statusLabel(details.status)
    if (status) lines.push(status)
    if (Array.isArray(details.actions) && details.actions.length) {
      lines.push(details.actions
        .map((action) => (typeof action === 'string' && action in REPORT_ACTION_LABEL_KEYS
          ? t(REPORT_ACTION_LABEL_KEYS[action as ReportAction])
          : String(action)))
        .join(', '))
    }
    if (typeof details.primaryReportId === 'string' && details.primaryReportId !== entry.reportId) {
      lines.push(t('admin.reports.history.closedTogether'))
    }
  }
  const dismissKey = (entry.action === 'CHANGE_REPORT_DECISION' ? details.toDismissReason : details.dismissReason)
  if (typeof dismissKey === 'string' && dismissKey in REPORT_DISMISS_REASON_LABEL_KEYS) {
    lines.push(t(REPORT_DISMISS_REASON_LABEL_KEYS[dismissKey as ReportDismissReason]))
  }
  return lines
}
</script>

<template>
  <BaseModal
    :is-open="open"
    size="3xl"
    height="default"
    rounded
    z-index="admin"
    @close="emit('close')"
  >
    <div class="modal-header">
      <div class="min-w-0">
        <h2>{{ t('admin.reports.detail.title') }}</h2>
        <p class="mt-1 text-xs sm:text-sm text-dp-text-secondary">{{ t('admin.reports.detail.subtitle') }}</p>
      </div>
      <button
        type="button"
        class="p-2 rounded-full hover-close-btn cursor-pointer text-dp-text-muted"
        :aria-label="t('admin.reports.detail.closeAria')"
        @click="emit('close')"
      >
        <X class="w-5 h-5" />
      </button>
    </div>

    <div class="modal-body p-4 sm:p-5">
      <LoadingState v-if="loading" size="section" :label="t('admin.reports.detail.loadingMessage')" />

      <ErrorState
        v-else-if="loadError"
        size="section"
        :message="loadError"
        :retry-label="t('admin.reports.detail.retry')"
        @retry="emit('retry')"
      />

      <div v-else-if="report" class="space-y-3 break-words break-keep">
        <section class="rounded-2xl border border-dp-border-primary bg-dp-bg-card p-4">
          <div class="flex flex-wrap items-center gap-2">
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
              v-if="isReportOverdue(report)"
              class="inline-flex items-center rounded-full px-2.5 py-1 text-xs font-bold bg-dp-danger-soft text-dp-danger"
            >{{ t('admin.reports.row.overdue') }}</span>
          </div>

          <dl class="mt-3 grid gap-2 sm:grid-cols-2">
            <div class="rounded-xl border border-dp-border-primary px-3 py-2.5">
              <dt class="text-xs font-semibold text-dp-text-muted">{{ t('admin.reports.detail.fields.reportedAt') }}</dt>
              <dd class="mt-1 text-sm font-bold text-dp-text-primary">
                {{ formatDateTime(report.createdAt) }}
                <span v-if="report.status === 'OPEN'" class="ml-1 text-xs font-semibold text-dp-text-muted">
                  {{ formatReportElapsed(report, t) }}
                </span>
              </dd>
            </div>
            <div class="rounded-xl border border-dp-border-primary px-3 py-2.5">
              <dt class="text-xs font-semibold text-dp-text-muted">{{ t('admin.reports.detail.fields.target') }}</dt>
              <dd class="mt-1 flex flex-wrap items-center gap-x-2 gap-y-1">
                <button
                  v-if="hasTargetLink"
                  type="button"
                  class="inline-flex min-h-8 items-center gap-1 text-sm font-bold text-dp-accent hover:underline cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring rounded"
                  @click="emit('openTarget')"
                >
                  {{ t(isMemberTarget ? 'admin.reports.detail.targetLink.member' : 'admin.reports.detail.targetLink.calendar') }}
                  <ChevronRight class="w-4 h-4" aria-hidden="true" />
                </button>
                <span class="text-xs break-all text-dp-text-muted">{{ t('admin.reports.detail.fields.targetId') }} {{ report.targetId }}</span>
              </dd>
            </div>
            <div class="rounded-xl border border-dp-border-primary px-3 py-2.5">
              <dt class="text-xs font-semibold text-dp-text-muted">{{ t('admin.reports.detail.fields.reporter') }}</dt>
              <dd class="mt-1 text-sm font-bold text-dp-text-primary">
                {{ report.reporterName }}
                <span v-if="!report.reporter" class="ml-1 text-xs font-semibold text-dp-text-muted">
                  {{ t('admin.reports.detail.values.withdrawnMember') }}
                </span>
              </dd>
            </div>
            <div class="rounded-xl border border-dp-border-primary px-3 py-2.5">
              <dt class="text-xs font-semibold text-dp-text-muted">{{ t('admin.reports.detail.fields.reportedMember') }}</dt>
              <dd class="mt-1 flex flex-wrap items-center gap-2 text-sm font-bold text-dp-text-primary">
                <span>{{ reportedMemberLabel }}</span>
                <span
                  v-if="reportedMember"
                  class="inline-flex items-center rounded-full px-2.5 py-1 text-xs font-bold"
                  :class="memberStatusToneClass(reportedMember.status)"
                >{{ t(MEMBER_STATUS_LABEL_KEYS[reportedMember.status]) }}</span>
                <span v-else-if="report.reportedMemberName" class="text-xs font-semibold text-dp-text-muted">
                  {{ t('admin.reports.detail.values.withdrawnMember') }}
                </span>
              </dd>
            </div>
          </dl>
        </section>

        <ReportPhotoComparison v-if="isMemberTarget" :report="report" />

        <section class="rounded-2xl border border-dp-border-primary bg-dp-bg-card p-4">
          <h3 class="text-base font-semibold text-dp-text-primary">{{ t('admin.reports.detail.fields.detail') }}</h3>
          <p v-if="report.detail" class="mt-2 text-sm whitespace-pre-wrap break-words text-dp-text-primary">{{ report.detail }}</p>
          <p v-else class="mt-2 text-sm text-dp-text-muted">{{ t('admin.reports.detail.values.noDetail') }}</p>
        </section>

        <section class="rounded-2xl border border-dp-border-primary bg-dp-bg-card p-4">
          <h3 class="text-base font-semibold text-dp-text-primary">{{ t('admin.reports.detail.fields.snapshot') }}</h3>
          <dl v-if="snapshotEntries" class="mt-2 space-y-2 rounded-xl bg-dp-bg-tertiary p-3 text-sm">
            <div v-for="entry in snapshotEntries" :key="entry.field" class="grid gap-0.5 sm:grid-cols-[7rem_minmax(0,1fr)] sm:gap-3">
              <dt class="text-xs font-semibold text-dp-text-muted sm:pt-0.5">{{ t(`admin.reports.detail.snapshotFields.${entry.field}`) }}</dt>
              <dd v-if="entry.valueKey" class="text-dp-text-primary">{{ t(`admin.reports.detail.snapshotFields.${entry.valueKey}`) }}</dd>
              <dd v-else-if="entry.value" class="whitespace-pre-wrap break-words text-dp-text-primary">{{ entry.value }}</dd>
              <dd v-else class="text-dp-text-muted">{{ t('admin.reports.detail.snapshotFields.empty') }}</dd>
            </div>
          </dl>
          <p v-else class="mt-2 rounded-xl bg-dp-bg-tertiary p-3 text-sm whitespace-pre-wrap break-words text-dp-text-primary">{{ report.contentSnapshot }}</p>
          <p v-if="report.scheduleVersion != null" class="mt-2 text-sm text-dp-text-secondary">{{ t('admin.reports.detail.evidence.versionLabel', { version: report.scheduleVersion }) }}</p>
          <details v-if="report.scheduleEvidence" class="mt-3">
            <summary class="cursor-pointer text-sm font-semibold text-dp-text-primary">{{ t('admin.reports.detail.evidence.versionHistory') }}</summary>
            <div class="mt-2 max-h-96 overflow-auto space-y-2">
              <article v-for="revision in evidenceHistory" :key="revision.version" class="rounded-lg bg-dp-bg-tertiary p-3 text-sm text-dp-text-secondary">
                <p class="font-semibold text-dp-text-primary">{{ t('admin.reports.detail.evidence.versionLabel', { version: revision.version }) }} · {{ revisionActorLabel(revision) }} · {{ formatDateTime(revision.editedAt) }}</p>
                <p class="mt-2">{{ revision.changedFields.map(field => t(`admin.reports.detail.evidence.fields.${field}`)).join(', ') }}</p>
              </article>
            </div>
          </details>
          <p v-if="report.targetVersionChanged" class="mt-2 text-sm text-dp-danger">{{ t('admin.reports.detail.evidence.versionChanged') }}</p>
          <p v-if="!isMemberTarget && !report.targetExists" class="mt-2 text-sm text-dp-text-muted">
            {{ t('admin.reports.detail.targetDeleted') }}
          </p>
        </section>

        <section v-if="report.targetVersionChanged && report.currentScheduleSnapshot" class="rounded-2xl border border-dp-border-primary bg-dp-bg-card p-4">
          <h3 class="font-semibold text-dp-text-primary">{{ t('admin.reports.detail.evidence.currentVersion', { version: report.currentScheduleVersion }) }}</h3>
          <p class="mt-2 font-medium text-dp-text-primary">{{ report.currentScheduleSnapshot.content }}</p>
          <p class="mt-1 whitespace-pre-wrap break-words text-sm text-dp-text-secondary">{{ report.currentScheduleSnapshot.description }}</p>
          <p class="mt-2 text-sm text-dp-text-secondary">{{ formatDateTime(report.currentScheduleSnapshot.startDateTime) }} – {{ formatDateTime(report.currentScheduleSnapshot.endDateTime) }}</p>
          <p class="text-sm text-dp-text-secondary">{{ getVisibilityLabel(report.currentScheduleSnapshot.visibility) }}<template v-if="report.currentScheduleSnapshot.tags.length"> · {{ report.currentScheduleSnapshot.tags.map(member => member.name || t('admin.reports.detail.values.withdrawnMember')).join(', ') }}</template></p>
          <ul v-if="report.currentScheduleSnapshot.attachments.length" class="mt-2 list-disc pl-5 text-sm text-dp-text-secondary"><li v-for="attachment in report.currentScheduleSnapshot.attachments" :key="attachment.id">{{ attachment.originalFilename }}</li></ul>
        </section>

        <section v-if="report.sameTargetReports.length" class="rounded-2xl border border-dp-border-primary bg-dp-bg-card p-4">
          <div class="flex flex-wrap items-baseline gap-2">
            <h3 class="text-base font-semibold text-dp-text-primary">
              {{ t('admin.reports.detail.sameTarget.title', { count: report.sameTargetReports.length }) }}
            </h3>
            <span v-if="sameTargetOpenCount" class="text-xs font-semibold text-dp-warning">
              {{ t('admin.reports.detail.sameTarget.openCount', { count: sameTargetOpenCount }) }}
            </span>
          </div>
          <ul class="mt-2 space-y-1">
            <li v-for="item in report.sameTargetReports" :key="item.id">
              <button
                type="button"
                class="flex w-full min-h-11 items-center gap-2 rounded-lg px-2 py-1.5 text-left text-sm hover:bg-dp-bg-hover cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
                :aria-label="t('admin.reports.detail.sameTarget.openAria', { name: item.reporterName })"
                @click="emit('openReport', item.id)"
              >
                <span
                  class="inline-flex shrink-0 items-center rounded-full px-2 py-0.5 text-xs font-bold"
                  :class="reportStatusToneClass(item.status)"
                >{{ t(REPORT_STATUS_LABEL_KEYS[item.status]) }}</span>
                <span class="min-w-0 flex-1 truncate text-dp-text-primary">
                  {{ t(REPORT_REASON_LABEL_KEYS[item.reason]) }} · {{ item.reporterName }}
                </span>
                <span class="shrink-0 text-xs text-dp-text-muted">{{ formatDateTime(item.createdAt) }}</span>
                <ChevronRight class="w-4 h-4 shrink-0 text-dp-text-muted" aria-hidden="true" />
              </button>
            </li>
          </ul>
        </section>

        <section
          v-if="!isOpenReport"
          data-testid="report-outcome"
          class="rounded-2xl border border-dp-border-primary bg-dp-bg-card p-4"
        >
          <h3 class="text-base font-semibold text-dp-text-primary">{{ t('admin.reports.detail.fields.outcome') }}</h3>
          <p v-if="report.status === 'CANCELED'" class="mt-2 text-sm text-dp-text-secondary">{{ t('admin.reports.detail.values.canceled') }}</p>
          <dl class="mt-3 grid gap-2 sm:grid-cols-2">
            <div v-if="report.status === 'RESOLVED'" class="rounded-xl border border-dp-border-primary px-3 py-2.5 sm:col-span-2">
              <dt class="text-xs font-semibold text-dp-text-muted">{{ t('admin.reports.detail.fields.actions') }}</dt>
              <dd class="mt-1 text-sm font-bold text-dp-text-primary">
                {{ report.actions.length
                  ? report.actions.map(action => t(REPORT_ACTION_LABEL_KEYS[action])).join(', ')
                  : t('admin.reports.detail.values.none') }}
              </dd>
            </div>
            <div v-if="report.status === 'DISMISSED'" class="rounded-xl border border-dp-border-primary px-3 py-2.5 sm:col-span-2">
              <dt class="text-xs font-semibold text-dp-text-muted">{{ t('admin.reports.detail.fields.dismissReason') }}</dt>
              <dd class="mt-1 text-sm font-bold text-dp-text-primary">
                {{ report.dismissReason ? t(REPORT_DISMISS_REASON_LABEL_KEYS[report.dismissReason]) : t('admin.reports.detail.values.none') }}
              </dd>
            </div>
            <div class="rounded-xl border border-dp-border-primary px-3 py-2.5">
              <dt class="text-xs font-semibold text-dp-text-muted">
                {{ t(report.status === 'CANCELED' ? 'admin.reports.detail.fields.canceledAt' : 'admin.reports.detail.fields.resolvedAt') }}
              </dt>
              <dd class="mt-1 text-sm font-bold text-dp-text-primary">{{ formatDateTime(report.resolvedAt) }}</dd>
            </div>
            <div v-if="report.status !== 'CANCELED'" class="rounded-xl border border-dp-border-primary px-3 py-2.5">
              <dt class="text-xs font-semibold text-dp-text-muted">{{ t('admin.reports.detail.fields.resolvedBy') }}</dt>
              <dd class="mt-1 text-sm font-bold text-dp-text-primary">{{ report.resolvedByName || t('admin.reports.detail.values.none') }}</dd>
            </div>
          </dl>
        </section>

        <section
          v-if="report.history.length"
          data-testid="report-history"
          class="rounded-2xl border border-dp-border-primary bg-dp-bg-card p-4"
        >
          <h3 class="text-base font-semibold text-dp-text-primary">{{ t('admin.reports.history.title') }}</h3>
          <ol class="mt-2 space-y-2">
            <li v-for="entry in report.history" :key="entry.id" class="rounded-lg bg-dp-bg-tertiary p-3 text-sm">
              <p class="flex flex-wrap items-baseline gap-x-2 font-semibold text-dp-text-primary">
                <span>{{ historyActionLabel(entry) }}</span>
                <span class="text-xs font-normal text-dp-text-muted">{{ entry.actor.name }} · {{ formatDateTime(entry.createdAt) }}</span>
              </p>
              <p v-for="line in historySummary(entry)" :key="line" class="mt-1 text-dp-text-secondary">{{ line }}</p>
              <p v-if="entry.reason" class="mt-1 whitespace-pre-wrap break-words text-dp-text-secondary">{{ entry.reason }}</p>
            </li>
          </ol>
        </section>

        <section class="rounded-2xl border border-dp-border-primary bg-dp-bg-card p-4">
          <label for="report-memo" class="flex items-center text-base font-semibold text-dp-text-primary">
            {{ t('admin.reports.detail.fields.memo') }}
            <CharacterCounter :current="memo.length" :max="REPORT_MEMO_MAX_LENGTH" />
          </label>
          <p id="report-memo-hint" class="mt-1 text-xs text-dp-text-muted">{{ t('admin.reports.detail.memoHint') }}</p>
          <textarea
            id="report-memo"
            v-model="memo"
            rows="3"
            :maxlength="REPORT_MEMO_MAX_LENGTH"
            class="form-control-neutral mt-2"
            aria-describedby="report-memo-hint"
            :placeholder="t('admin.reports.detail.memoPlaceholder')"
            :disabled="working"
          ></textarea>
          <div class="mt-2 flex justify-end">
            <button
              type="button"
              class="m-btn m-btn-outline min-h-11 px-4 py-2 text-sm font-medium rounded-lg transition cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed bg-dp-bg-tertiary text-dp-text-primary hover-interactive"
              :disabled="working || !memoDirty"
              @click="emit('saveMemo', memo)"
            >
              <span>{{ t('admin.reports.detail.actions.saveMemo') }}</span>
            </button>
          </div>
        </section>

        <section
          v-if="isOpenReport"
          class="rounded-2xl border border-dp-border-primary bg-dp-bg-card p-4"
          aria-labelledby="report-decision-title"
        >
          <h3 id="report-decision-title" class="text-base font-semibold text-dp-text-primary">{{ t('admin.reports.detail.decision.title') }}</h3>
          <div class="mt-3 grid grid-cols-1 gap-2 sm:grid-cols-2" role="group" :aria-label="t('admin.reports.detail.decision.chooseMode')">
            <button
              type="button"
              class="m-btn min-h-11 px-4 py-2 text-sm font-semibold rounded-lg border transition cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
              :class="mode === 'resolve'
                ? 'border-transparent bg-dp-surface-strong text-dp-text-on-dark'
                : 'border-dp-border-primary bg-dp-bg-card text-dp-text-primary hover-interactive'"
              :aria-pressed="mode === 'resolve'"
              :disabled="working"
              @click="selectMode('resolve')"
            >
              <span>{{ t('admin.reports.detail.actions.resolve') }}</span>
            </button>
            <button
              type="button"
              class="m-btn min-h-11 px-4 py-2 text-sm font-semibold rounded-lg border transition cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
              :class="mode === 'dismiss'
                ? 'border-transparent bg-dp-surface-strong text-dp-text-on-dark'
                : 'border-dp-border-primary bg-dp-bg-card text-dp-text-primary hover-interactive'"
              :aria-pressed="mode === 'dismiss'"
              :disabled="working"
              @click="selectMode('dismiss')"
            >
              <span>{{ t('admin.reports.detail.actions.dismiss') }}</span>
            </button>
          </div>

          <fieldset v-if="mode === 'resolve'" class="mt-4" :disabled="working">
            <legend class="text-sm font-semibold text-dp-text-primary">{{ t('admin.reports.detail.decision.actionsLegend') }}</legend>
            <div class="mt-2 space-y-1">
              <label
                v-for="option in recordOnlyOptions"
                :key="option.action"
                class="flex min-h-11 cursor-pointer items-start gap-3 rounded-lg px-2 py-2 text-sm hover:bg-dp-bg-hover"
              >
                <input
                  type="checkbox"
                  class="mt-0.5 h-5 w-5 shrink-0 cursor-pointer rounded border-dp-border-input text-dp-accent focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
                  :checked="selectedActions.includes(option.action)"
                  @change="toggleAction(option.action)"
                />
                <span class="min-w-0">
                  <span class="block font-medium text-dp-text-primary">{{ t(REPORT_ACTION_LABEL_KEYS[option.action]) }}</span>
                  <span class="block text-xs text-dp-text-muted">{{ t('admin.reports.actionHint.recordOnly') }}</span>
                </span>
              </label>
            </div>
            <div
              v-if="destructiveOptions.length"
              data-testid="report-destructive-actions"
              class="mt-3 rounded-xl border border-dp-danger-border p-2"
            >
              <p class="px-2 pt-1 text-xs font-bold text-dp-danger">{{ t('admin.reports.detail.decision.sanctionsLabel') }}</p>
              <label
                v-for="option in destructiveOptions"
                :key="option.action"
                class="flex min-h-11 items-start gap-3 rounded-lg px-2 py-2 text-sm"
                :class="option.disabledReason ? 'cursor-not-allowed opacity-60' : 'cursor-pointer hover:bg-dp-bg-hover'"
              >
                <input
                  type="checkbox"
                  class="mt-0.5 h-5 w-5 shrink-0 cursor-pointer rounded border-dp-border-input text-dp-danger focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring disabled:cursor-not-allowed"
                  :checked="selectedActions.includes(option.action)"
                  :disabled="!!option.disabledReason"
                  @change="toggleAction(option.action)"
                />
                <span class="min-w-0">
                  <span class="block font-medium text-dp-danger">{{ t(REPORT_ACTION_LABEL_KEYS[option.action]) }}</span>
                  <span class="block text-xs text-dp-text-muted">
                    {{ option.disabledReason
                      ? t(`admin.reports.actionDisabled.${option.disabledReason}`)
                      : t(`admin.reports.actionHint.${REPORT_ACTION_LABEL_KEYS[option.action].split('.').pop()}`, { id: reportedMember?.id ?? '' }) }}
                  </span>
                </span>
              </label>
            </div>
          </fieldset>

          <fieldset v-if="mode === 'dismiss'" class="mt-4" :disabled="working">
            <legend class="text-sm font-semibold text-dp-text-primary">
              {{ t('admin.reports.detail.decision.dismissReasonLegend') }} <span class="text-dp-danger">*</span>
            </legend>
            <div class="mt-2 space-y-1">
              <label
                v-for="reason in DISMISS_REASONS"
                :key="reason"
                class="flex min-h-11 cursor-pointer items-center gap-3 rounded-lg px-2 text-sm text-dp-text-primary hover:bg-dp-bg-hover"
              >
                <input
                  v-model="dismissReason"
                  type="radio"
                  name="report-dismiss-reason"
                  :value="reason"
                  class="h-4 w-4 shrink-0 cursor-pointer rounded-full text-dp-accent focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
                />
                <span>{{ t(REPORT_DISMISS_REASON_LABEL_KEYS[reason]) }}</span>
              </label>
            </div>
          </fieldset>

          <template v-if="mode">
            <label
              v-if="sameTargetOpenCount > 0"
              class="mt-3 flex min-h-11 cursor-pointer items-center gap-3 rounded-lg px-2 text-sm text-dp-text-primary hover:bg-dp-bg-hover"
            >
              <input
                v-model="includeSameTargetOpen"
                type="checkbox"
                class="h-5 w-5 shrink-0 cursor-pointer rounded border-dp-border-input text-dp-accent focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
                :disabled="working"
              />
              <span>{{ t('admin.reports.detail.decision.includeSameTarget', { count: sameTargetOpenCount }) }}</span>
            </label>
            <p class="mt-2 px-2 text-xs text-dp-text-secondary">
              {{ t(mode === 'resolve' ? 'admin.reports.detail.decision.previewResolved' : 'admin.reports.detail.decision.previewDismissed') }}
            </p>
            <div class="mt-3 flex gap-2 sm:justify-end">
              <button
                type="button"
                class="m-btn m-btn-outline flex-1 sm:flex-none min-h-11 px-4 py-2 text-sm font-medium rounded-lg transition cursor-pointer disabled:opacity-50 bg-dp-bg-tertiary text-dp-text-primary hover-interactive"
                :disabled="working"
                @click="mode = null"
              >
                <span>{{ t('admin.reports.detail.decision.cancel') }}</span>
              </button>
              <button
                v-if="mode === 'resolve'"
                type="button"
                class="m-btn flex-1 sm:flex-none min-h-11 px-4 py-2 text-sm font-semibold rounded-lg transition cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed text-dp-text-on-dark"
                :class="destructiveSelected ? 'm-btn-danger bg-dp-danger' : 'm-btn-primary bg-dp-surface-strong hover:bg-dp-surface-strong-hover'"
                :disabled="working || !resolveRequest"
                @click="submitResolve"
              >
                <span>{{ t('admin.reports.detail.actions.resolve') }}</span>
              </button>
              <button
                v-else
                type="button"
                class="m-btn m-btn-primary flex-1 sm:flex-none min-h-11 px-4 py-2 text-sm font-semibold rounded-lg transition cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed text-dp-text-on-dark bg-dp-surface-strong hover:bg-dp-surface-strong-hover"
                :disabled="working || !dismissRequest"
                @click="submitDismiss"
              >
                <span>{{ t('admin.reports.detail.actions.dismiss') }}</span>
              </button>
            </div>
          </template>
        </section>

        <section v-else-if="decisionTarget" class="rounded-2xl border border-dp-border-primary bg-dp-bg-card p-4">
          <div v-if="!decisionFormOpen" class="flex justify-end">
            <button
              v-if="decisionTarget"
              type="button"
              class="m-btn m-btn-outline min-h-11 px-4 py-2 text-sm font-medium rounded-lg transition cursor-pointer disabled:opacity-50 bg-dp-bg-tertiary text-dp-text-primary hover-interactive"
              :disabled="working"
              @click="decisionFormOpen = true"
            >
              <span>{{ t('admin.reports.detail.changeDecision.open') }}</span>
            </button>
          </div>
          <form v-else @submit.prevent="submitDecision">
            <h3 class="text-base font-semibold text-dp-text-primary">{{ t('admin.reports.detail.changeDecision.title') }}</h3>
            <p class="mt-1 text-sm text-dp-text-secondary">
              {{ t('admin.reports.detail.changeDecision.target', { status: t(REPORT_STATUS_LABEL_KEYS[decisionTarget]) }) }}
            </p>
            <fieldset v-if="decisionTarget === 'DISMISSED'" class="mt-3" :disabled="working">
              <legend class="text-sm font-semibold text-dp-text-primary">
                {{ t('admin.reports.detail.decision.dismissReasonLegend') }} <span class="text-dp-danger">*</span>
              </legend>
              <div class="mt-2 space-y-1">
                <label
                  v-for="reason in DISMISS_REASONS"
                  :key="reason"
                  class="flex min-h-11 cursor-pointer items-center gap-3 rounded-lg px-2 text-sm text-dp-text-primary hover:bg-dp-bg-hover"
                >
                  <input
                    v-model="decisionDismissReason"
                    type="radio"
                    name="report-decision-dismiss-reason"
                    :value="reason"
                    class="h-4 w-4 shrink-0 cursor-pointer rounded-full text-dp-accent focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
                  />
                  <span>{{ t(REPORT_DISMISS_REASON_LABEL_KEYS[reason]) }}</span>
                </label>
              </div>
            </fieldset>
            <label for="report-decision-reason" class="mt-3 flex items-center text-sm font-semibold text-dp-text-primary">
              {{ t('admin.reports.detail.changeDecision.reasonLabel') }} <span class="ml-1 text-dp-danger">*</span>
              <CharacterCounter :current="decisionReason.length" :max="DECISION_REASON_MAX_LENGTH" />
            </label>
            <textarea
              id="report-decision-reason"
              v-model="decisionReason"
              rows="3"
              :maxlength="DECISION_REASON_MAX_LENGTH"
              class="form-control-neutral mt-2"
              :placeholder="t('admin.reports.detail.changeDecision.reasonPlaceholder')"
              :disabled="working"
              required
            ></textarea>
            <p class="mt-2 text-xs text-dp-text-secondary">{{ t('admin.reports.detail.changeDecision.notice') }}</p>
            <div class="mt-3 flex gap-2 sm:justify-end">
              <button
                type="button"
                class="m-btn m-btn-outline flex-1 sm:flex-none min-h-11 px-4 py-2 text-sm font-medium rounded-lg transition cursor-pointer disabled:opacity-50 bg-dp-bg-tertiary text-dp-text-primary hover-interactive"
                :disabled="working"
                @click="decisionFormOpen = false"
              >
                <span>{{ t('admin.reports.detail.decision.cancel') }}</span>
              </button>
              <button
                type="submit"
                class="m-btn m-btn-primary flex-1 sm:flex-none min-h-11 px-4 py-2 text-sm font-semibold rounded-lg transition cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed text-dp-text-on-dark bg-dp-surface-strong hover:bg-dp-surface-strong-hover"
                :disabled="working || !decisionRequest"
              >
                <span>{{ t('admin.reports.detail.actions.changeDecision') }}</span>
              </button>
            </div>
          </form>
        </section>

        <InlineErrorMessage :message="actionError" />
        <p v-if="working" class="px-1 text-sm text-dp-text-secondary" role="status">{{ t('admin.reports.detail.working') }}</p>
      </div>
    </div>
  </BaseModal>
</template>
