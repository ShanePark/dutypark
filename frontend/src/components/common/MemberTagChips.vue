<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import ProfileAvatar from '@/components/common/ProfileAvatar.vue'
import FittedMemberName from '@/components/common/FittedMemberName.vue'
import type { DisplayTagMember } from '@/utils/tagMembers'

type ChipDensity = 'regular' | 'compact'
type ChipAlign = 'start' | 'end'
type ChipTone = 'accent' | 'neutral'

const { t } = useI18n()

const props = withDefaults(defineProps<{
  members: DisplayTagMember[]
  interactive?: boolean
  buttonTitle?: string
  density?: ChipDensity
  tone?: ChipTone
  align?: ChipAlign
  maxVisible?: number | null
}>(), {
  interactive: false,
  buttonTitle: undefined,
  density: 'compact',
  tone: 'accent',
  align: 'start',
  maxVisible: null,
})

const emit = defineEmits<{
  (e: 'chip-click', member: DisplayTagMember): void
}>()

const visibleMembers = computed(() => {
  if (props.maxVisible == null) {
    return props.members
  }
  return props.members.slice(0, props.maxVisible)
})

const hiddenCount = computed(() => {
  if (props.maxVisible == null) {
    return 0
  }
  return Math.max(props.members.length - visibleMembers.value.length, 0)
})

function assigneeLabel(member: DisplayTagMember) {
  return `${member.name}, ${t('duty.todo.fields.assignee')}`
}

function chipTitle(member: DisplayTagMember) {
  if (member.isAssignee) return assigneeLabel(member)
  return member.isOwner ? t('duty.schedule.ownerLabel') : undefined
}

function chipAriaLabel(member: DisplayTagMember) {
  if (member.isAssignee) return assigneeLabel(member)
  return member.isOwner ? `${member.name}, ${t('duty.schedule.ownerLabel')}` : undefined
}

function handleChipClick(member: DisplayTagMember) {
  if (!props.interactive) {
    return
  }
  emit('chip-click', member)
}
</script>

<template>
  <div
    v-if="visibleMembers.length > 0 || hiddenCount > 0"
    class="member-tag-chips"
    :class="align === 'end' ? 'member-tag-chips--end' : 'member-tag-chips--start'"
  >
    <component
      v-for="member in visibleMembers"
      :key="member.key"
      :is="interactive ? 'button' : 'span'"
      :type="interactive ? 'button' : undefined"
      class="member-tag-chip"
      :class="[
        `member-tag-chip--${tone}`,
        `member-tag-chip--${density}`,
        interactive ? 'member-tag-chip--interactive' : 'member-tag-chip--static',
        { 'member-tag-chip--owner': member.isOwner, 'member-tag-chip--assignee': member.isAssignee },
      ]"
      :title="interactive ? buttonTitle : chipTitle(member)"
      :aria-label="chipAriaLabel(member)"
      @click="handleChipClick(member)"
    >
      <ProfileAvatar
        :member-id="member.id ?? null"
        :name="member.name"
        :has-profile-photo="member.hasProfilePhoto"
        :profile-photo-version="member.profilePhotoVersion"
        size="sm"
        class="member-tag-chip__avatar"
      />
      <FittedMemberName
        class="member-tag-chip__label"
        :class="density === 'regular' ? 'member-tag-chip__label--regular' : 'member-tag-chip__label--compact'"
        :name="member.name"
      />
    </component>

    <span
      v-if="hiddenCount > 0"
      class="member-tag-chip member-tag-chip--count"
      :class="[`member-tag-chip--${density}`, `member-tag-chip--${tone}`]"
    >
      +{{ hiddenCount }}
    </span>
  </div>
</template>

<style scoped>
.member-tag-chips {
  display: flex;
  flex-wrap: wrap;
  gap: 0.375rem;
}

.member-tag-chips--end {
  justify-content: flex-end;
}

.member-tag-chip {
  display: inline-flex;
  min-width: 0;
  align-items: center;
  border-radius: 9999px;
  border: 1px solid transparent;
  background-image: var(--dp-tag-chip-sheen);
  box-shadow: inset 0 1px 0 var(--dp-tag-chip-highlight), var(--dp-tag-chip-drop);
  transition:
    background-color 0.15s ease,
    border-color 0.15s ease,
    box-shadow 0.15s ease,
    transform 0.15s ease;
}

.member-tag-chip--regular {
  min-height: 2.25rem;
  gap: 0.375rem;
  padding: 0.25rem 0.625rem 0.25rem 0.25rem;
  font-size: 0.875rem;
}

.member-tag-chip--compact {
  min-height: 2rem;
  gap: 0.375rem;
  padding: 0.25rem 0.5rem 0.25rem 0.25rem;
  font-size: 0.75rem;
}

.member-tag-chip--accent {
  border-color: var(--dp-accent-border);
  background-color: var(--dp-accent-bg);
  color: var(--dp-text-primary);
}

.member-tag-chip--neutral {
  border-color: var(--dp-border-primary);
  background-color: var(--dp-bg-card);
  color: var(--dp-text-secondary);
}

.member-tag-chip--interactive {
  cursor: pointer;
  appearance: none;
}

.member-tag-chip--interactive:hover {
  background-color: var(--dp-accent-bg-hover);
}

.member-tag-chip--neutral.member-tag-chip--interactive:hover {
  background-color: var(--dp-bg-hover);
}

.member-tag-chip.member-tag-chip--owner {
  border-color: color-mix(in srgb, var(--dp-accent-border) 70%, var(--dp-text-secondary));
}

/*
 * An assignee keeps the plain tag look and wears a check badge on its top-right corner.
 * The ring matches --dp-bg-card (and the identical --dp-bg-modal) so the badge reads as cut
 * out of the surface. Only to-do chips set isAssignee.
 */
.member-tag-chip--assignee {
  position: relative;
}

.member-tag-chip--assignee::after {
  content: '';
  position: absolute;
  top: -5px;
  right: -1px;
  width: 14px;
  height: 14px;
  border-radius: 9999px;
  background-color: var(--dp-accent);
  background-image: url("data:image/svg+xml,%3Csvg%20xmlns%3D'http%3A%2F%2Fwww.w3.org%2F2000%2Fsvg'%20viewBox%3D'0%200%2024%2024'%20fill%3D'none'%20stroke%3D'white'%20stroke-width%3D'3.5'%20stroke-linecap%3D'round'%20stroke-linejoin%3D'round'%3E%3Cpath%20d%3D'M20%206%209%2017l-5-5'%2F%3E%3C%2Fsvg%3E");
  background-repeat: no-repeat;
  background-position: center;
  background-size: 9px 9px;
  box-shadow: 0 0 0 2px var(--dp-bg-card);
  pointer-events: none;
}

.member-tag-chip--interactive:focus-visible {
  outline: none;
  box-shadow: inset 0 1px 0 var(--dp-tag-chip-highlight), 0 0 0 3px var(--dp-accent-ring);
}

.member-tag-chip--interactive:active {
  transform: translateY(1px);
}

.member-tag-chip--count {
  justify-content: center;
  padding-left: 0.625rem;
  padding-right: 0.625rem;
  color: var(--dp-text-muted);
  font-weight: 600;
}

.member-tag-chip__label {
  display: block;
  min-width: 0;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  font-weight: 600;
}

.member-tag-chip__label--regular {
  max-width: 8rem;
}

.member-tag-chip__label--compact {
  max-width: 8.75rem;
}
</style>
