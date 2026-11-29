<script setup lang="ts">
import { ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { Loader2 } from '@lucide/vue'
import adminMembersApi from '@/api/adminMembers'
import type { AdminActionLog } from '@/types/adminMembers'
import LoadingState from '@/components/common/LoadingState.vue'
import ErrorState from '@/components/common/ErrorState.vue'
import { formatDisplayDateTime } from '@/utils/date'
import { createLatestRequestTracker } from '@/views/admin/moderationListState'
import { actionLabel, actionLogDetail } from './adminMemberPresentation'

const PAGE_SIZE = 20

const props = defineProps<{
  memberId: number
  /** Bumped by the parent after an action, so the new row shows. */
  refreshKey: number
}>()

const { t, locale } = useI18n()

const logs = ref<AdminActionLog[]>([])
const nextPage = ref(0)
const totalPages = ref(0)
const loading = ref(false)
const loadingMore = ref(false)
const loadError = ref(false)
const loadMoreError = ref(false)
const tracker = createLatestRequestTracker()

async function load() {
  const requestId = tracker.start()
  loading.value = true
  // A reload replaces any page still in flight, which will now be ignored.
  loadingMore.value = false
  loadError.value = false
  loadMoreError.value = false
  try {
    const { data } = await adminMembersApi.getActions(props.memberId, 0, PAGE_SIZE)
    if (!tracker.isLatest(requestId)) return
    logs.value = data.content
    totalPages.value = data.totalPages
    nextPage.value = 1
  } catch {
    if (tracker.isLatest(requestId)) loadError.value = true
  } finally {
    if (tracker.isLatest(requestId)) loading.value = false
  }
}

async function loadMore() {
  if (loading.value || loadingMore.value) return
  const requestId = tracker.start()
  loadingMore.value = true
  loadMoreError.value = false
  try {
    const { data } = await adminMembersApi.getActions(props.memberId, nextPage.value, PAGE_SIZE)
    if (!tracker.isLatest(requestId)) return
    const known = new Set(logs.value.map(log => log.id))
    logs.value = [...logs.value, ...data.content.filter(log => !known.has(log.id))]
    totalPages.value = data.totalPages
    nextPage.value += 1
  } catch {
    if (tracker.isLatest(requestId)) loadMoreError.value = true
  } finally {
    if (tracker.isLatest(requestId)) loadingMore.value = false
  }
}

watch(() => [props.memberId, props.refreshKey] as const, load, { immediate: true })
</script>

<template>
  <section class="admin-drawer-section" aria-labelledby="admin-member-history-title">
    <h3 id="admin-member-history-title" class="admin-drawer-section-title mb-2">{{ t('admin.memberDetail.sections.history') }}</h3>

    <LoadingState v-if="loading && !logs.length" size="section" />
    <ErrorState
      v-else-if="loadError"
      size="section"
      :message="t('admin.memberDetail.history.loadFailed')"
      @retry="load"
    />
    <p v-else-if="!logs.length" class="py-3 text-sm text-dp-text-muted">{{ t('admin.memberDetail.history.empty') }}</p>
    <template v-else>
      <ol class="admin-history-list" :aria-busy="loading">
        <li v-for="log in logs" :key="log.id" class="py-2.5">
          <div class="flex items-start justify-between gap-3">
            <p class="text-sm font-semibold text-dp-text-primary">
              {{ actionLabel(log.action, t) }}
              <span v-if="actionLogDetail(log, t)" class="font-normal text-dp-text-secondary"> · {{ actionLogDetail(log, t) }}</span>
            </p>
            <time class="flex-shrink-0 text-xs text-dp-text-muted tabular-nums" :datetime="log.createdAt">
              {{ formatDisplayDateTime(log.createdAt, locale) }}
            </time>
          </div>
          <p v-if="log.reason" class="mt-0.5 text-sm text-dp-text-secondary whitespace-pre-line break-words">
            {{ t('admin.memberDetail.history.reason', { reason: log.reason }) }}
          </p>
          <p class="mt-0.5 flex flex-wrap items-center gap-1.5 text-xs text-dp-text-muted">
            <span>{{ t('admin.memberDetail.history.actor', { name: log.actor.name }) }}</span>
            <span v-if="log.reportId" class="rounded-full px-2 py-0.5 font-semibold bg-dp-accent-soft text-dp-accent">
              {{ t('admin.memberDetail.history.fromReport') }}
            </span>
          </p>
        </li>
      </ol>
      <p v-if="loadMoreError" class="pt-1 text-sm text-dp-danger">{{ t('admin.memberDetail.history.loadFailed') }}</p>
      <button
        v-if="nextPage < totalPages"
        type="button"
        class="admin-drawer-link-button mt-1 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
        :disabled="loadingMore"
        @click="loadMore"
      >
        <Loader2 v-if="loadingMore" class="w-3.5 h-3.5 animate-spin" aria-hidden="true" />
        {{ t('admin.memberDetail.history.loadMore') }}
      </button>
    </template>
  </section>
</template>

<style scoped>
.admin-history-list > li + li {
  border-top: 1px solid var(--color-dp-border-secondary);
}
</style>
