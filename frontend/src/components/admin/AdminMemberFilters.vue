<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { ArrowDownWideNarrow, ArrowUpNarrowWide, Search, X } from '@lucide/vue'
import type { MemberStatus } from '@/types'
import type { AdminLoginMethod, AdminMemberSort } from '@/types/adminMembers'
import { formatDisplayDate } from '@/utils/date'
import { MEMBER_STATUS_LABEL_KEYS } from './adminModerationLabels'
import { LOGIN_METHOD_LABEL_KEYS } from './adminMemberPresentation'
import {
  MEMBER_LOGIN_METHODS,
  MEMBER_SORTS,
  MEMBER_STATUSES,
  effectiveSortDirection,
  hasMemberListFilters,
  type AdminMemberListState,
} from './adminMemberListQuery'

const props = defineProps<{
  state: AdminMemberListState
  searchText: string
}>()

const emit = defineEmits<{
  'update:searchText': [value: string]
  change: [state: AdminMemberListState]
  clear: []
}>()

const { t, locale } = useI18n()

const SORT_LABEL_KEYS: Record<AdminMemberSort, string> = {
  LAST_ACTIVE: 'admin.dashboard.sort.lastActive',
  JOINED: 'admin.dashboard.sort.joined',
  NAME: 'admin.dashboard.sort.name',
}

const direction = computed(() => effectiveSortDirection(props.state))
const teamValue = computed(() => (props.state.hasTeam === null ? '' : props.state.hasTeam ? 'yes' : 'no'))
const showClear = computed(() => hasMemberListFilters(props.state) || props.searchText.trim() !== '')

/** Filters that only a stat applies have no control of their own, so they show as removable chips. */
const chips = computed(() => {
  const result: { key: 'activeWithinDays' | 'joinedSince'; label: string }[] = []
  if (props.state.activeWithinDays !== null) {
    result.push({ key: 'activeWithinDays', label: t('admin.dashboard.filters.activeWithinDays', { days: props.state.activeWithinDays }) })
  }
  if (props.state.joinedSince) {
    result.push({
      key: 'joinedSince',
      label: t('admin.dashboard.filters.joinedSince', { date: formatDisplayDate(`${props.state.joinedSince}T00:00:00`, locale.value) }),
    })
  }
  return result
})

function update(patch: Partial<AdminMemberListState>) {
  emit('change', { ...props.state, ...patch, page: 0 })
}

function removeChip(key: 'activeWithinDays' | 'joinedSince') {
  update(key === 'activeWithinDays' ? { activeWithinDays: null } : { joinedSince: null })
}

function onSort(event: Event) {
  update({ sort: (event.target as HTMLSelectElement).value as AdminMemberSort, direction: null })
}

function flipDirection() {
  update({ direction: direction.value === 'ASC' ? 'DESC' : 'ASC' })
}

function onStatus(event: Event) {
  const value = (event.target as HTMLSelectElement).value
  update({ status: value ? (value as MemberStatus) : null })
}

function onLogin(event: Event) {
  const value = (event.target as HTMLSelectElement).value
  update({ loginMethod: value ? (value as AdminLoginMethod) : null })
}

function onTeam(event: Event) {
  const value = (event.target as HTMLSelectElement).value
  update({ hasTeam: value === 'yes' ? true : value === 'no' ? false : null })
}
</script>

<template>
  <div class="flex flex-col gap-3">
    <div class="flex flex-col gap-2 lg:flex-row lg:items-center">
      <label class="relative flex-1 min-w-0">
        <span class="sr-only">{{ t('admin.dashboard.search.label') }}</span>
        <Search class="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-dp-text-muted pointer-events-none" aria-hidden="true" />
        <input
          :value="searchText"
          type="search"
          inputmode="search"
          autocomplete="off"
          class="form-control-neutral admin-member-control admin-member-search"
          :placeholder="t('admin.dashboard.search.placeholder')"
          @input="emit('update:searchText', ($event.target as HTMLInputElement).value)"
        />
      </label>

      <div class="grid grid-cols-1 gap-2 sm:flex sm:flex-wrap sm:items-center">
        <div class="flex items-center gap-1">
          <label class="flex-1 min-w-0">
            <span class="sr-only">{{ t('admin.dashboard.sort.label') }}</span>
            <select class="form-control-neutral admin-member-control admin-member-select" :value="state.sort" @change="onSort">
              <option v-for="sort in MEMBER_SORTS" :key="sort" :value="sort">
                {{ t('admin.dashboard.sort.label') }}: {{ t(SORT_LABEL_KEYS[sort]) }}
              </option>
            </select>
          </label>
          <button
            type="button"
            class="admin-member-icon-button hover-interactive focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
            :aria-label="direction === 'ASC' ? t('admin.dashboard.sort.ascending') : t('admin.dashboard.sort.descending')"
            :title="direction === 'ASC' ? t('admin.dashboard.sort.ascending') : t('admin.dashboard.sort.descending')"
            @click="flipDirection"
          >
            <ArrowUpNarrowWide v-if="direction === 'ASC'" class="w-4 h-4" aria-hidden="true" />
            <ArrowDownWideNarrow v-else class="w-4 h-4" aria-hidden="true" />
          </button>
        </div>

        <label class="min-w-0">
          <span class="sr-only">{{ t('admin.dashboard.filters.status') }}</span>
          <select class="form-control-neutral admin-member-control admin-member-select" :value="state.status ?? ''" @change="onStatus">
            <option value="">{{ t('admin.dashboard.filters.status') }}: {{ t('admin.dashboard.filters.all') }}</option>
            <option v-for="status in MEMBER_STATUSES" :key="status" :value="status">{{ t(MEMBER_STATUS_LABEL_KEYS[status]) }}</option>
          </select>
        </label>

        <label class="min-w-0">
          <span class="sr-only">{{ t('admin.dashboard.filters.loginMethod') }}</span>
          <select class="form-control-neutral admin-member-control admin-member-select" :value="state.loginMethod ?? ''" @change="onLogin">
            <option value="">{{ t('admin.dashboard.filters.loginMethod') }}: {{ t('admin.dashboard.filters.all') }}</option>
            <option v-for="method in MEMBER_LOGIN_METHODS" :key="method" :value="method">{{ t(LOGIN_METHOD_LABEL_KEYS[method]) }}</option>
          </select>
        </label>

        <label class="min-w-0">
          <span class="sr-only">{{ t('admin.dashboard.filters.team') }}</span>
          <select class="form-control-neutral admin-member-control admin-member-select" :value="teamValue" @change="onTeam">
            <option value="">{{ t('admin.dashboard.filters.team') }}: {{ t('admin.dashboard.filters.all') }}</option>
            <option value="yes">{{ t('admin.dashboard.filters.hasTeam') }}</option>
            <option value="no">{{ t('admin.dashboard.filters.noTeam') }}</option>
          </select>
        </label>
      </div>
    </div>

    <div v-if="chips.length || showClear" class="flex flex-wrap items-center gap-2">
      <span
        v-for="chip in chips"
        :key="chip.key"
        class="inline-flex items-center gap-1 rounded-full pl-3 pr-1 py-1 text-xs font-semibold bg-dp-accent-soft text-dp-accent"
      >
        {{ chip.label }}
        <button
          type="button"
          class="inline-flex w-6 h-6 items-center justify-center rounded-full cursor-pointer hover:bg-dp-accent-soft-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
          :aria-label="t('admin.dashboard.filters.removeAria', { label: chip.label })"
          @click="removeChip(chip.key)"
        >
          <X class="w-3.5 h-3.5" aria-hidden="true" />
        </button>
      </span>
      <button
        v-if="showClear"
        type="button"
        class="px-2 py-1 text-xs font-medium rounded-md cursor-pointer text-dp-text-secondary hover:text-dp-text-primary underline-offset-2 hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
        @click="emit('clear')"
      >
        {{ t('admin.dashboard.filters.clear') }}
      </button>
    </div>
  </div>
</template>

<style scoped>
.admin-member-control {
  min-height: 2.5rem;
  font-size: 0.875rem;
}

/* The shared control sets its own horizontal padding, which a pl-* utility does not override. */
.admin-member-search {
  padding-left: 2.25rem;
}

.admin-member-select {
  padding-right: 2rem;
  text-overflow: ellipsis;
}

@media (min-width: 640px) {
  .admin-member-select {
    width: auto;
    min-width: 8.5rem;
  }
}

.admin-member-icon-button {
  display: inline-flex;
  width: 2.5rem;
  height: 2.5rem;
  flex-shrink: 0;
  align-items: center;
  justify-content: center;
  border-radius: 0.5rem;
  border: 1px solid var(--color-dp-border-input);
  background: var(--color-dp-bg-input);
  color: var(--color-dp-text-secondary);
  cursor: pointer;
}
</style>
