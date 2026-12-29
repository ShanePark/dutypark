<script setup lang="ts">
import { computed, nextTick, ref, watch } from 'vue'
import { X, ChevronLeft, ChevronRight, Calendar, Paperclip, Loader2 } from '@lucide/vue'
import { useI18n } from 'vue-i18n'
import BaseModal from '@/components/common/BaseModal.vue'
import { formatDisplayDateRange } from '@/utils/date'

interface SearchResult {
  id: string
  content: string
  description?: string
  startDateTime: string
  endDateTime: string
  hasAttachments: boolean
}

interface PageInfo {
  pageNumber: number
  totalPages: number
  totalElements: number
}

interface Props {
  isOpen: boolean
  query: string
  results: SearchResult[]
  pageInfo: PageInfo
  isSearching?: boolean
}

const props = defineProps<Props>()

const emit = defineEmits<{
  (e: 'close'): void
  (e: 'goToDate', result: SearchResult): void
  (e: 'changePage', page: number): void
  (e: 'search', query: string): void
}>()

const { t } = useI18n()

const localQuery = ref(props.query)

const queryPreview = ref<HTMLElement | null>(null)
const queryExpanded = ref(false)
const queryClipped = ref(false)

watch([queryPreview, () => props.query], ([preview], _, onCleanup) => {
  queryExpanded.value = false
  queryClipped.value = false
  if (!preview) return
  const observer = new ResizeObserver(() => {
    if (!queryExpanded.value) queryClipped.value = preview.scrollHeight > preview.clientHeight
  })
  observer.observe(preview)
  onCleanup(() => observer.disconnect())
}, { flush: 'post' })

watch(() => props.query, (newQuery) => {
  localQuery.value = newQuery
})

const queryInput = ref<HTMLInputElement | null>(null)

watch(() => props.isOpen, async (isOpen) => {
  if (!isOpen) return
  localQuery.value = props.query
  // Opened without a query (the phone search button), the next thing to do is type one.
  if (!props.query) {
    await nextTick()
    queryInput.value?.focus()
  }
})

function handleSearch() {
  const trimmed = localQuery.value.trim()
  if (trimmed) {
    emit('search', trimmed)
  }
}

const currentPage = computed(() => props.pageInfo.pageNumber + 1)

const pagesToShow = computed(() => {
  const pages: number[] = []
  const start = Math.max(1, currentPage.value - 5)
  const end = Math.min(props.pageInfo.totalPages, currentPage.value + 5)
  for (let i = start; i <= end; i++) {
    pages.push(i)
  }
  return pages
})

</script>

<style scoped>
.hover-bg:hover {
  background-color: var(--dp-bg-secondary);
}

.result-item:focus-visible {
  outline: 2px solid var(--dp-accent);
  outline-offset: 2px;
}

.result-item:hover {
  background-color: var(--dp-bg-secondary);
}
</style>

<template>
  <BaseModal
    :is-open="isOpen"
    size="2xl"
    height="search"
    @close="emit('close')"
  >
    <div class="modal-header-stack">
      <div class="flex items-center justify-between gap-3">
        <h2 class="text-base sm:text-lg font-bold text-dp-text-primary">{{ t('duty.search.title') }}</h2>
        <button @click="emit('close')" class="p-2 rounded-full flex-shrink-0 hover-close-btn cursor-pointer">
          <X class="w-6 h-6 text-dp-text-primary" />
        </button>
      </div>
      <form @submit.prevent="handleSearch" class="flex gap-2">
        <div class="flex-1">
          <input
            ref="queryInput"
            v-model="localQuery"
            type="text"
            :placeholder="t('duty.search.placeholder')"
            class="form-control-card text-sm"
            :disabled="isSearching"
          />
        </div>
        <button
          type="submit"
          :disabled="!localQuery.trim() || isSearching"
          class="px-4 py-2 bg-dp-accent text-dp-text-on-dark rounded-lg text-sm font-medium transition hover:bg-dp-accent-hover disabled:opacity-50 disabled:cursor-not-allowed cursor-pointer flex items-center gap-2"
        >
          <Loader2 v-if="isSearching" class="w-4 h-4 animate-spin" />
          <span>{{ t('duty.search.action') }}</span>
        </button>
      </form>
      <div v-if="query" class="flex items-start gap-2 text-sm text-dp-text-muted">
        <div class="min-w-0 flex-1">
          <p
            ref="queryPreview"
            class="wrap-anywhere"
            :class="queryExpanded ? 'max-h-24 overflow-y-auto' : 'line-clamp-2'"
          >{{ query }}</p>
          <button
            v-if="queryExpanded || queryClipped"
            type="button"
            :aria-expanded="queryExpanded"
            class="py-1 text-dp-accent hover:underline cursor-pointer"
            @click="queryExpanded = !queryExpanded"
          >
            {{ queryExpanded ? t('duty.search.collapseQuery') : t('duty.search.expandQuery') }}
          </button>
        </div>
        <span class="shrink-0">{{ t('duty.search.resultCount', { count: pageInfo.totalElements }, pageInfo.totalElements) }}</span>
      </div>
    </div>

    <div class="modal-body-form-compact">
      <div v-if="!query" class="text-center py-8 text-dp-text-muted">
        {{ t('duty.search.emptyQuery') }}
      </div>
      <div v-else-if="results.length === 0" class="text-center py-8 text-dp-text-muted">
        {{ t('duty.search.emptyResults') }}
      </div>

      <div v-else class="space-y-3">
        <button
          v-for="result in results"
          :key="result.id"
          type="button"
          @click="emit('goToDate', result)"
          class="block w-full text-left wrap-anywhere p-4 border rounded-lg cursor-pointer transition result-item border-dp-border-primary"
        >
          <span class="flex items-center gap-2">
            <span class="font-medium text-dp-text-primary">{{ result.content }}</span>
            <Paperclip
              v-if="result.hasAttachments"
              class="w-4 h-4 shrink-0 text-dp-text-muted"
            />
          </span>
          <span
            v-if="result.description"
            class="text-sm mt-1 line-clamp-2 text-dp-text-secondary"
          >
            {{ result.description }}
          </span>
          <span class="flex items-center gap-1 mt-2 text-sm text-dp-text-muted">
            <Calendar class="w-4 h-4" />
            {{ formatDisplayDateRange(result.startDateTime, result.endDateTime) }}
          </span>
        </button>
      </div>
    </div>

    <div
      v-if="pageInfo.totalPages > 1"
      class="modal-actions modal-actions-center modal-footer-safe overflow-x-auto"
    >
      <button
        @click="emit('changePage', currentPage - 2)"
        :disabled="currentPage === 1"
        class="p-2 rounded disabled:opacity-50 disabled:cursor-not-allowed transition hover-bg cursor-pointer text-dp-text-primary"
      >
        <ChevronLeft class="w-5 h-5 sm:w-4 sm:h-4" />
      </button>

      <button
        v-for="page in pagesToShow"
        :key="page"
        @click="emit('changePage', page - 1)"
        class="px-2 sm:px-3 py-1 text-sm rounded transition cursor-pointer"
        :class="[
          page === currentPage
            ? 'bg-dp-accent text-dp-text-on-dark'
            : 'hover-bg'
        ]"
        :style="page !== currentPage ? { color: 'var(--dp-text-primary)' } : {}"
      >
        {{ page }}
      </button>

      <button
        @click="emit('changePage', currentPage)"
        :disabled="currentPage === pageInfo.totalPages"
        class="p-2 rounded disabled:opacity-50 disabled:cursor-not-allowed transition hover-bg cursor-pointer text-dp-text-primary"
      >
        <ChevronRight class="w-5 h-5 sm:w-4 sm:h-4" />
      </button>
    </div>
  </BaseModal>
</template>
