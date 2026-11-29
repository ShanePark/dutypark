<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { Loader2, LogOut, Monitor, Smartphone } from '@lucide/vue'
import adminMembersApi from '@/api/adminMembers'
import type { AdminMemberSession } from '@/types/adminMembers'
import { useSwal } from '@/composables/useSwal'
import LoadingState from '@/components/common/LoadingState.vue'
import ErrorState from '@/components/common/ErrorState.vue'
import { formatSessionIp, sessionClientIcon, sessionClientName } from '@/components/common/sessionClient'
import { createLatestRequestTracker } from '@/views/admin/moderationListState'
import { formatMemberActivity, memberActionErrorMessage } from './adminMemberPresentation'

const RECENT_COUNT = 5
const PAGE_SIZE = 20

const props = defineProps<{
  memberId: number
  memberName: string
  /** Bumped by the parent when something else may have ended sessions. */
  refreshKey: number
}>()

const emit = defineEmits<{
  changed: []
}>()

const { t, locale } = useI18n()
const { confirmAction, toastSuccess, showError } = useSwal()

const sessions = ref<AdminMemberSession[]>([])
const total = ref(0)
const loadedPages = ref(0)
const totalPages = ref(0)
const expanded = ref(false)
const loading = ref(false)
const loadingMore = ref(false)
const loadError = ref(false)
const workingId = ref<number | 'all' | null>(null)
const tracker = createLatestRequestTracker()

const canLoadMore = computed(() => expanded.value && loadedPages.value < totalPages.value)
const hasEndableSessions = computed(() => sessions.value.some(session => !session.isCurrentLogin) || total.value > sessions.value.length)

async function load() {
  const requestId = tracker.start()
  loading.value = true
  loadError.value = false
  try {
    const size = expanded.value ? PAGE_SIZE : RECENT_COUNT
    const { data } = await adminMembersApi.getSessions(props.memberId, 0, size)
    if (!tracker.isLatest(requestId)) return
    sessions.value = data.content
    total.value = data.totalElements
    totalPages.value = data.totalPages
    loadedPages.value = 1
  } catch {
    if (tracker.isLatest(requestId)) loadError.value = true
  } finally {
    if (tracker.isLatest(requestId)) loading.value = false
  }
}

async function loadMore() {
  const requestId = tracker.start()
  loadingMore.value = true
  try {
    const { data } = await adminMembersApi.getSessions(props.memberId, loadedPages.value, PAGE_SIZE)
    if (!tracker.isLatest(requestId)) return
    const known = new Set(sessions.value.map(session => session.id))
    sessions.value = [...sessions.value, ...data.content.filter(session => !known.has(session.id))]
    total.value = data.totalElements
    totalPages.value = data.totalPages
    loadedPages.value += 1
  } catch {
    if (tracker.isLatest(requestId)) showError(t('admin.memberDetail.sessions.loadFailed'))
  } finally {
    if (tracker.isLatest(requestId)) loadingMore.value = false
  }
}

function showAll() {
  expanded.value = true
  load()
}

function collapse() {
  expanded.value = false
  load()
}

function deviceLine(session: AdminMemberSession): string {
  return [session.userAgent?.device || '-', sessionClientName(session, t)].join(' · ')
}

/** The user-side list treats the parser's "Other" device as a desktop. */
function isDesktop(session: AdminMemberSession): boolean {
  return session.userAgent?.device === 'Other'
}

async function endSession(session: AdminMemberSession) {
  if (workingId.value !== null || session.isCurrentLogin) return
  const confirmed = await confirmAction({
    title: 'admin.dashboard.messages.revokeSessionTitle',
    message: 'admin.dashboard.messages.revokeSessionConfirm',
    params: {
      name: props.memberName,
      device: session.userAgent?.device || '-',
      browser: sessionClientName(session, t),
      ip: formatSessionIp(session.remoteAddr, t),
    },
    confirmLabel: 'member.sessions.terminate',
    destructive: true,
  })
  if (!confirmed) return
  workingId.value = session.id
  try {
    await adminMembersApi.endSession(props.memberId, session.id)
    toastSuccess(t('admin.dashboard.messages.revokeSessionSuccess', { name: props.memberName }))
    await load()
    emit('changed')
  } catch (error) {
    showError(memberActionErrorMessage(error, 'admin.dashboard.messages.revokeSessionFailed', t))
  } finally {
    workingId.value = null
  }
}

async function endAll() {
  if (workingId.value !== null) return
  const confirmed = await confirmAction({
    title: 'admin.dashboard.messages.endAllTitle',
    message: 'admin.dashboard.messages.endAllMessage',
    params: { name: props.memberName },
    confirmLabel: 'admin.memberDetail.actions.endAllSessions',
    destructive: true,
  })
  if (!confirmed) return
  workingId.value = 'all'
  try {
    const { data } = await adminMembersApi.endAllSessions(props.memberId)
    toastSuccess(t('admin.dashboard.messages.endAllSuccess', { name: props.memberName, count: data.deletedCount }))
    await load()
    emit('changed')
  } catch (error) {
    showError(memberActionErrorMessage(error, 'admin.dashboard.messages.endAllFailed', t))
  } finally {
    workingId.value = null
  }
}

watch(
  () => [props.memberId, props.refreshKey] as const,
  ([memberId], previous) => {
    if (!previous || previous[0] !== memberId) expanded.value = false
    load()
  },
  { immediate: true },
)
</script>

<template>
  <section class="admin-drawer-section" aria-labelledby="admin-member-sessions-title">
    <div class="flex items-center justify-between gap-2 mb-2">
      <h3 id="admin-member-sessions-title" class="admin-drawer-section-title">
        {{ t('admin.memberDetail.sections.sessions') }}
        <span v-if="total" class="ml-1 font-normal text-dp-text-muted tabular-nums">{{ t('admin.memberDetail.sessions.count', { count: total }) }}</span>
      </h3>
      <button
        v-if="hasEndableSessions"
        type="button"
        class="inline-flex items-center gap-1 px-2.5 py-1.5 text-xs font-semibold rounded-lg cursor-pointer text-dp-danger hover:bg-dp-danger-soft disabled:opacity-50 disabled:cursor-not-allowed focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-danger"
        :disabled="workingId !== null"
        @click="endAll"
      >
        <Loader2 v-if="workingId === 'all'" class="w-3.5 h-3.5 animate-spin" aria-hidden="true" />
        <LogOut v-else class="w-3.5 h-3.5" aria-hidden="true" />
        {{ t('admin.memberDetail.actions.endAllSessions') }}
      </button>
    </div>

    <LoadingState v-if="loading && !sessions.length" size="section" />
    <ErrorState
      v-else-if="loadError"
      size="section"
      :message="t('admin.memberDetail.sessions.loadFailed')"
      @retry="load"
    />
    <p v-else-if="!sessions.length" class="py-3 text-sm text-dp-text-muted">{{ t('admin.memberDetail.sessions.empty') }}</p>
    <template v-else>
      <ul class="admin-session-list" :aria-busy="loading">
        <li v-for="session in sessions" :key="session.id" class="flex items-center gap-3 py-2.5">
          <span class="flex w-8 h-8 flex-shrink-0 items-center justify-center rounded-full bg-dp-bg-tertiary text-dp-text-secondary">
            <component :is="isDesktop(session) ? Monitor : Smartphone" class="w-4 h-4" aria-hidden="true" />
          </span>
          <div class="flex-1 min-w-0">
            <p class="flex items-center gap-1.5 text-sm font-medium text-dp-text-primary">
              <component :is="sessionClientIcon(session)" class="w-3.5 h-3.5 flex-shrink-0 text-dp-text-muted" aria-hidden="true" />
              <span class="truncate">{{ deviceLine(session) }}</span>
            </p>
            <p class="truncate text-xs text-dp-text-muted">
              {{ formatSessionIp(session.remoteAddr, t) }} · {{ formatMemberActivity(session.lastUsed, t, locale) }}
            </p>
          </div>
          <span
            v-if="session.isCurrentLogin"
            class="flex-shrink-0 px-2 py-0.5 text-xs font-semibold rounded-full text-dp-success bg-dp-success-soft"
          >{{ t('member.sessions.current') }}</span>
          <button
            v-else
            type="button"
            class="flex w-9 h-9 flex-shrink-0 items-center justify-center rounded-full cursor-pointer text-dp-danger hover:bg-dp-danger-soft disabled:opacity-50 disabled:cursor-not-allowed focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-danger"
            :disabled="workingId !== null"
            :aria-label="`${t('member.sessions.terminate')}: ${deviceLine(session)}`"
            :title="t('member.sessions.terminate')"
            @click="endSession(session)"
          >
            <Loader2 v-if="workingId === session.id" class="w-4 h-4 animate-spin" aria-hidden="true" />
            <LogOut v-else class="w-4 h-4" aria-hidden="true" />
          </button>
        </li>
      </ul>

      <div class="flex flex-wrap gap-2 pt-1">
        <button
          v-if="!expanded && total > RECENT_COUNT"
          type="button"
          class="admin-drawer-link-button focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
          @click="showAll"
        >
          {{ t('admin.memberDetail.sessions.viewAll', { count: total }) }}
        </button>
        <button
          v-if="canLoadMore"
          type="button"
          class="admin-drawer-link-button focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
          :disabled="loadingMore"
          @click="loadMore"
        >
          <Loader2 v-if="loadingMore" class="w-3.5 h-3.5 animate-spin" aria-hidden="true" />
          {{ t('admin.memberDetail.sessions.loadMore') }}
        </button>
        <button
          v-if="expanded"
          type="button"
          class="admin-drawer-link-button focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
          @click="collapse"
        >
          {{ t('admin.memberDetail.sessions.collapse') }}
        </button>
      </div>
    </template>
  </section>
</template>

<style scoped>
.admin-session-list > li + li {
  border-top: 1px solid var(--color-dp-border-secondary);
}
</style>
