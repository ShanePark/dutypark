<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import { ArrowDown, ArrowUp, ArrowUpDown } from '@lucide/vue'
import type { AdminMemberListItem, AdminMemberSort } from '@/types/adminMembers'
import ProfileAvatar from '@/components/common/ProfileAvatar.vue'
import MiddleEllipsis from '@/components/common/MiddleEllipsis.vue'
import { MEMBER_STATUS_LABEL_KEYS, memberStatusToneClass } from './adminModerationLabels'
import { formatMemberActivity, memberJoinedLabel, memberLoginMethodLabelKeys } from './adminMemberPresentation'
import { effectiveSortDirection, type AdminMemberListState } from './adminMemberListQuery'

const props = defineProps<{
  members: AdminMemberListItem[]
  state: AdminMemberListState
  selectedId: number | null
  now: Date
}>()

const emit = defineEmits<{
  open: [member: AdminMemberListItem]
  sort: [sort: AdminMemberSort]
}>()

const { t, locale } = useI18n()

function ariaSort(sort: AdminMemberSort): 'ascending' | 'descending' | 'none' {
  if (props.state.sort !== sort) return 'none'
  return effectiveSortDirection(props.state) === 'ASC' ? 'ascending' : 'descending'
}

function loginLabel(member: AdminMemberListItem): string {
  return memberLoginMethodLabelKeys(member).map(key => t(key)).join(', ')
}
</script>

<template>
  <div class="overflow-x-auto">
    <table class="w-full text-sm admin-member-table">
      <thead>
        <tr class="border-b border-dp-border-primary text-left text-xs font-semibold text-dp-text-muted">
          <th scope="col" class="py-2.5 pl-4 pr-2" :aria-sort="ariaSort('NAME')">
            <button type="button" class="admin-member-sort focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring" @click="emit('sort', 'NAME')">
              {{ t('admin.dashboard.columns.name') }}
              <ArrowUp v-if="ariaSort('NAME') === 'ascending'" class="w-3.5 h-3.5" aria-hidden="true" />
              <ArrowDown v-else-if="ariaSort('NAME') === 'descending'" class="w-3.5 h-3.5" aria-hidden="true" />
              <ArrowUpDown v-else class="w-3.5 h-3.5 opacity-50" aria-hidden="true" />
            </button>
          </th>
          <th scope="col" class="py-2.5 px-2">{{ t('admin.dashboard.columns.email') }}</th>
          <th scope="col" class="py-2.5 px-2">{{ t('admin.dashboard.columns.status') }}</th>
          <th scope="col" class="py-2.5 px-2">{{ t('admin.dashboard.columns.loginMethod') }}</th>
          <th scope="col" class="py-2.5 px-2" :aria-sort="ariaSort('JOINED')">
            <button type="button" class="admin-member-sort focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring" @click="emit('sort', 'JOINED')">
              {{ t('admin.dashboard.columns.joined') }}
              <ArrowUp v-if="ariaSort('JOINED') === 'ascending'" class="w-3.5 h-3.5" aria-hidden="true" />
              <ArrowDown v-else-if="ariaSort('JOINED') === 'descending'" class="w-3.5 h-3.5" aria-hidden="true" />
              <ArrowUpDown v-else class="w-3.5 h-3.5 opacity-50" aria-hidden="true" />
            </button>
          </th>
          <th scope="col" class="py-2.5 px-2" :aria-sort="ariaSort('LAST_ACTIVE')">
            <button type="button" class="admin-member-sort focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring" @click="emit('sort', 'LAST_ACTIVE')">
              {{ t('admin.dashboard.columns.lastActive') }}
              <ArrowUp v-if="ariaSort('LAST_ACTIVE') === 'ascending'" class="w-3.5 h-3.5" aria-hidden="true" />
              <ArrowDown v-else-if="ariaSort('LAST_ACTIVE') === 'descending'" class="w-3.5 h-3.5" aria-hidden="true" />
              <ArrowUpDown v-else class="w-3.5 h-3.5 opacity-50" aria-hidden="true" />
            </button>
          </th>
          <th scope="col" class="py-2.5 pl-2 pr-4 text-right">{{ t('admin.dashboard.columns.sessions') }}</th>
        </tr>
      </thead>
      <tbody>
        <tr
          v-for="member in members"
          :key="member.id"
          class="admin-member-table-row border-b border-dp-border-secondary cursor-pointer"
          :class="{ 'admin-member-table-row--selected': member.id === selectedId }"
          @click="emit('open', member)"
        >
          <td class="py-2.5 pl-4 pr-2 max-w-[13rem]">
            <button
              type="button"
              class="flex items-center gap-2.5 min-w-0 max-w-full text-left rounded-md cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
              :aria-label="t('admin.dashboard.openMemberAria', { name: member.name })"
              @click.stop="emit('open', member)"
            >
              <ProfileAvatar
                :member-id="member.id"
                :name="member.name"
                :has-profile-photo="member.hasProfilePhoto"
                :profile-photo-version="member.profilePhotoVersion"
                size="sm"
              />
              <span class="min-w-0">
                <span class="block truncate font-medium text-dp-text-primary">{{ member.name }}</span>
                <span class="block truncate text-xs text-dp-text-muted">
                  #{{ member.id }}<template v-if="member.teamName"> · {{ member.teamName }}</template>
                </span>
              </span>
            </button>
          </td>
          <td class="py-2.5 px-2 max-w-[15rem] text-dp-text-secondary">
            <MiddleEllipsis v-if="member.email" :text="member.email" :tail-length="10" />
            <span v-else class="text-dp-text-muted">{{ t('admin.dashboard.values.noEmail') }}</span>
          </td>
          <td class="py-2.5 px-2 whitespace-nowrap">
            <span class="inline-flex items-center rounded-full px-2 py-0.5 text-xs font-bold" :class="memberStatusToneClass(member.status)">
              {{ t(MEMBER_STATUS_LABEL_KEYS[member.status]) }}
            </span>
          </td>
          <td class="py-2.5 px-2 text-dp-text-secondary whitespace-nowrap">{{ loginLabel(member) }}</td>
          <td class="py-2.5 px-2 text-dp-text-secondary whitespace-nowrap">{{ memberJoinedLabel(member, t, locale) }}</td>
          <td class="py-2.5 px-2 whitespace-nowrap" :class="member.lastActiveAt ? 'text-dp-text-secondary' : 'text-dp-text-muted'">
            {{ formatMemberActivity(member.lastActiveAt, t, locale, now) }}
          </td>
          <td class="py-2.5 pl-2 pr-4 text-right tabular-nums" :class="member.activeSessionCount ? 'text-dp-text-primary' : 'text-dp-text-muted'">
            {{ member.activeSessionCount }}
          </td>
        </tr>
      </tbody>
    </table>
  </div>
</template>

<style scoped>
.admin-member-sort {
  display: inline-flex;
  align-items: center;
  gap: 0.25rem;
  border-radius: 0.375rem;
  cursor: pointer;
  white-space: nowrap;
}

.admin-member-sort:hover {
  color: var(--color-dp-text-primary);
}

th[aria-sort='ascending'] .admin-member-sort,
th[aria-sort='descending'] .admin-member-sort {
  color: var(--color-dp-text-primary);
}

.admin-member-table-row {
  transition: background-color 0.12s ease;
}

.admin-member-table-row:hover {
  background: var(--color-dp-bg-hover);
}

.admin-member-table-row--selected,
.admin-member-table-row--selected:hover {
  background: var(--color-dp-accent-soft);
}

.admin-member-table-row:last-child {
  border-bottom: 0;
}
</style>
