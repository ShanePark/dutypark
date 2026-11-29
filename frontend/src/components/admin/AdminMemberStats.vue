<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import type { AdminMemberSummary } from '@/types/adminMembers'
import type { AdminMemberListState } from './adminMemberListQuery'
import {
  MEMBER_STAT_KEYS,
  isMemberStatActive,
  memberStatValue,
  type AdminMemberStatKey,
} from '@/views/admin/adminDashboardStats'

defineProps<{
  summary: AdminMemberSummary | null
  state: AdminMemberListState
  loadFailed?: boolean
}>()

const emit = defineEmits<{
  apply: [key: AdminMemberStatKey]
  retry: []
}>()

const { t } = useI18n()
</script>

<template>
  <section class="admin-member-stats" :aria-label="t('admin.dashboard.statsAriaLabel')">
    <button
      v-if="loadFailed && !summary"
      type="button"
      class="col-span-full px-4 py-3 text-sm text-left text-dp-danger cursor-pointer rounded-xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
      @click="emit('retry')"
    >
      {{ t('admin.dashboard.stats.loadFailed') }} · {{ t('common.actions.retry') }}
    </button>
    <template v-else>
      <button
        v-for="key in MEMBER_STAT_KEYS"
        :key="key"
        type="button"
        class="admin-member-stat focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-dp-accent-ring"
        :class="{ 'admin-member-stat--active': summary && isMemberStatActive(state, key, summary) }"
        :aria-pressed="Boolean(summary && isMemberStatActive(state, key, summary))"
        :aria-label="summary
          ? t('admin.dashboard.stats.applyAria', { label: t(`admin.dashboard.stats.${key}`), count: memberStatValue(summary, key) })
          : t(`admin.dashboard.stats.${key}`)"
        :disabled="!summary"
        @click="emit('apply', key)"
      >
        <span class="admin-member-stat-label">{{ t(`admin.dashboard.stats.${key}`) }}</span>
        <span class="admin-member-stat-value" :class="{ 'admin-member-stat-value--danger': key === 'suspended' && summary && summary.suspended > 0 }">
          {{ summary ? memberStatValue(summary, key).toLocaleString() : '–' }}
        </span>
      </button>
    </template>
  </section>
</template>

<style scoped>
.admin-member-stats {
  display: grid;
  grid-template-columns: repeat(6, minmax(0, 1fr));
  overflow: hidden;
  border: 1px solid var(--color-dp-border-primary);
  border-radius: 1rem;
  background: var(--color-dp-bg-card);
}

.admin-member-stat {
  display: flex;
  min-width: 0;
  flex-direction: column;
  align-items: center;
  gap: 0.2rem;
  padding: 0.75rem 0.35rem;
  cursor: pointer;
  text-align: center;
  transition: background-color 0.15s ease;
}

.admin-member-stat + .admin-member-stat {
  border-left: 1px solid var(--color-dp-border-secondary);
}

.admin-member-stat:disabled {
  cursor: default;
}

.admin-member-stat--active {
  background: var(--color-dp-accent-soft);
}

/* Touch screens keep :hover after a tap, which would read as a second selection. */
@media (hover: hover) and (pointer: fine) {
  .admin-member-stat:hover:not(:disabled) {
    background: var(--color-dp-bg-hover);
  }

  .admin-member-stat--active:hover:not(:disabled) {
    background: var(--color-dp-accent-soft-hover);
  }
}

.admin-member-stat-label {
  font-size: 0.72rem;
  font-weight: 600;
  line-height: 1rem;
  color: var(--color-dp-text-muted);
  word-break: keep-all;
}

.admin-member-stat--active .admin-member-stat-label {
  color: var(--color-dp-accent);
}

.admin-member-stat-value {
  font-size: 1.4rem;
  font-weight: 700;
  line-height: 1.2;
  color: var(--color-dp-text-primary);
  font-variant-numeric: tabular-nums;
}

.admin-member-stat-value--danger {
  color: var(--color-dp-danger);
}

@media (max-width: 639px) {
  .admin-member-stats {
    grid-template-columns: repeat(3, minmax(0, 1fr));
  }

  .admin-member-stat:nth-child(4) {
    border-left: 0;
  }

  .admin-member-stat:nth-child(n + 4) {
    border-top: 1px solid var(--color-dp-border-secondary);
  }

  .admin-member-stat-value {
    font-size: 1.2rem;
  }
}
</style>
