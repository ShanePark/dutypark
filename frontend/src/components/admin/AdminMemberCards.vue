<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import { ChevronRight } from '@lucide/vue'
import type { AdminMemberListItem } from '@/types/adminMembers'
import ProfileAvatar from '@/components/common/ProfileAvatar.vue'
import MiddleEllipsis from '@/components/common/MiddleEllipsis.vue'
import { MEMBER_STATUS_LABEL_KEYS, memberStatusToneClass } from './adminModerationLabels'
import { formatMemberActivity, memberLoginMethodLabelKeys } from './adminMemberPresentation'

defineProps<{
  members: AdminMemberListItem[]
  now: Date
}>()

const emit = defineEmits<{
  open: [member: AdminMemberListItem]
}>()

const { t, locale } = useI18n()

function loginLabel(member: AdminMemberListItem): string {
  return memberLoginMethodLabelKeys(member).map(key => t(key)).join(', ')
}
</script>

<template>
  <ul class="divide-y divide-dp-border-secondary">
    <li v-for="member in members" :key="member.id">
      <button
        type="button"
        class="admin-member-card w-full flex items-center gap-3 px-4 py-3 text-left cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-dp-accent-ring"
        :aria-label="t('admin.dashboard.openMemberAria', { name: member.name })"
        @click="emit('open', member)"
      >
        <ProfileAvatar
          :member-id="member.id"
          :name="member.name"
          :has-profile-photo="member.hasProfilePhoto"
          :profile-photo-version="member.profilePhotoVersion"
          size="md"
        />
        <span class="flex-1 min-w-0">
          <span class="flex items-center gap-1.5 min-w-0">
            <span class="truncate font-semibold text-dp-text-primary">{{ member.name }}</span>
            <span
              v-if="member.status !== 'ACTIVE'"
              class="flex-shrink-0 rounded-full px-2 py-0.5 text-[0.7rem] font-bold"
              :class="memberStatusToneClass(member.status)"
            >{{ t(MEMBER_STATUS_LABEL_KEYS[member.status]) }}</span>
          </span>
          <span class="block text-sm text-dp-text-secondary">
            <MiddleEllipsis v-if="member.email" :text="member.email" :tail-length="10" />
            <span v-else class="text-dp-text-muted">{{ t('admin.dashboard.values.noEmail') }}</span>
          </span>
          <span class="mt-0.5 block truncate text-xs text-dp-text-muted">
            {{ loginLabel(member) }} · {{ formatMemberActivity(member.lastActiveAt, t, locale, now) }}
            · {{ t('admin.dashboard.values.sessionCount', { count: member.activeSessionCount }) }}
          </span>
        </span>
        <ChevronRight class="w-4 h-4 flex-shrink-0 text-dp-text-muted" aria-hidden="true" />
      </button>
    </li>
  </ul>
</template>

<style scoped>
.admin-member-card {
  min-height: 4rem;
  transition: background-color 0.12s ease;
}

.admin-member-card:active {
  background: var(--color-dp-bg-hover);
}
</style>
