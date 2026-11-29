<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { ChevronLeft, ChevronRight } from '@lucide/vue'
import { MEMBER_PAGE_SIZES, memberPageWindow } from './adminMemberListQuery'

const props = defineProps<{
  /** 0-based. */
  page: number
  totalPages: number
  totalElements: number
  size: number
}>()

const emit = defineEmits<{
  page: [page: number]
  size: [size: number]
}>()

const { t } = useI18n()

const pages = computed(() => memberPageWindow(props.page, props.totalPages))
</script>

<template>
  <div class="flex flex-wrap items-center justify-between gap-3 px-4 py-3">
    <p class="text-sm text-dp-text-secondary tabular-nums" aria-live="polite">
      {{ t('admin.dashboard.total', { count: totalElements.toLocaleString() }) }}
    </p>

    <nav v-if="totalPages > 1" class="order-last w-full sm:order-none sm:w-auto" :aria-label="t('admin.dashboard.pagination.label')">
      <ul class="flex items-center justify-center gap-1">
        <li>
          <button
            type="button"
            class="admin-page-button focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
            :disabled="page === 0"
            :aria-label="t('admin.dashboard.pagination.previous')"
            @click="emit('page', page - 1)"
          >
            <ChevronLeft class="w-4 h-4" aria-hidden="true" />
          </button>
        </li>
        <li v-for="(item, index) in pages" :key="item === 'gap' ? `gap-${index}` : item">
          <span v-if="item === 'gap'" class="admin-page-gap" aria-hidden="true">…</span>
          <button
            v-else
            type="button"
            class="admin-page-button focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
            :class="{ 'admin-page-button--current': item === page }"
            :aria-current="item === page ? 'page' : undefined"
            :aria-label="t('admin.dashboard.pagination.page', { page: item + 1 })"
            @click="item !== page && emit('page', item)"
          >
            {{ item + 1 }}
          </button>
        </li>
        <li>
          <button
            type="button"
            class="admin-page-button focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
            :disabled="page >= totalPages - 1"
            :aria-label="t('admin.dashboard.pagination.next')"
            @click="emit('page', page + 1)"
          >
            <ChevronRight class="w-4 h-4" aria-hidden="true" />
          </button>
        </li>
      </ul>
    </nav>

    <label class="flex items-center gap-2 text-sm text-dp-text-secondary">
      <span>{{ t('admin.dashboard.pagination.pageSize') }}</span>
      <select
        class="form-control-neutral admin-page-size"
        :value="size"
        @change="emit('size', Number(($event.target as HTMLSelectElement).value))"
      >
        <option v-for="option in MEMBER_PAGE_SIZES" :key="option" :value="option">
          {{ t('admin.dashboard.pagination.pageSizeOption', { count: option }) }}
        </option>
      </select>
    </label>
  </div>
</template>

<style scoped>
.admin-page-button {
  display: inline-flex;
  min-width: 2.25rem;
  height: 2.25rem;
  align-items: center;
  justify-content: center;
  padding: 0 0.5rem;
  border-radius: 0.5rem;
  font-size: 0.875rem;
  font-variant-numeric: tabular-nums;
  color: var(--color-dp-text-secondary);
  cursor: pointer;
  transition: background-color 0.12s ease;
}

.admin-page-button:hover:not(:disabled):not(.admin-page-button--current) {
  background: var(--color-dp-bg-hover);
  color: var(--color-dp-text-primary);
}

.admin-page-button:disabled {
  opacity: 0.4;
  cursor: not-allowed;
}

.admin-page-button--current {
  background: var(--color-dp-surface-strong);
  color: var(--color-dp-text-on-dark);
  font-weight: 600;
  cursor: default;
}

.admin-page-gap {
  display: inline-flex;
  min-width: 1.5rem;
  justify-content: center;
  color: var(--color-dp-text-muted);
}

.admin-page-size {
  width: auto;
  min-height: 2.25rem;
  padding-top: 0.25rem;
  padding-bottom: 0.25rem;
  padding-right: 2rem;
  font-size: 0.875rem;
}
</style>
