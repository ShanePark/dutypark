<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import ProfileAvatar from '@/components/common/ProfileAvatar.vue'

export interface AssigneeCandidate {
  id: number
  name: string
  hasProfilePhoto?: boolean
  profilePhotoVersion?: number
}

const props = withDefaults(defineProps<{
  candidates: AssigneeCandidate[]
  /** Selected ids in form mode. When set, a click also emits `update:modelValue`. */
  modelValue?: number[]
  /** Selected ids in detail mode, used when `modelValue` is undefined. */
  selectedIds?: number[]
  currentMemberId?: number | null
  disabled?: boolean
}>(), {
  modelValue: undefined,
  selectedIds: () => [],
  currentMemberId: null,
  disabled: false,
})

const emit = defineEmits<{
  'update:modelValue': [ids: number[]]
  toggle: [payload: { memberId: number; assigned: boolean }]
}>()

const { t } = useI18n()

const selected = computed(() => new Set(props.modelValue ?? props.selectedIds))

function labelOf(candidate: AssigneeCandidate) {
  return candidate.id === props.currentMemberId ? t('duty.todo.labels.me') : candidate.name
}

function handleClick(candidate: AssigneeCandidate) {
  if (props.disabled) return
  const assigned = !selected.value.has(candidate.id)
  emit('toggle', { memberId: candidate.id, assigned })
  if (props.modelValue !== undefined) {
    emit(
      'update:modelValue',
      assigned
        ? [...props.modelValue, candidate.id]
        : props.modelValue.filter((id) => id !== candidate.id),
    )
  }
}
</script>

<template>
  <div class="todo-assignee-picker flex flex-wrap gap-2" role="group">
    <button
      v-for="candidate in candidates"
      :key="candidate.id"
      type="button"
      class="todo-assignee-pill"
      :class="selected.has(candidate.id) ? 'todo-assignee-pill--selected' : 'todo-assignee-pill--unselected'"
      :aria-pressed="selected.has(candidate.id)"
      :disabled="disabled"
      @click="handleClick(candidate)"
    >
      <ProfileAvatar
        :member-id="candidate.id"
        :name="labelOf(candidate)"
        :has-profile-photo="candidate.hasProfilePhoto ?? false"
        :profile-photo-version="candidate.profilePhotoVersion ?? 0"
        size="sm"
        class="todo-assignee-pill__avatar"
        aria-hidden="true"
      />
      <span class="todo-assignee-pill__label">{{ labelOf(candidate) }}</span>
    </button>
  </div>
</template>

<style scoped>
.todo-assignee-pill {
  display: inline-flex;
  min-width: 0;
  min-height: 2.25rem;
  align-items: center;
  gap: 0.375rem;
  padding: 0.25rem 0.625rem 0.25rem 0.25rem;
  border-radius: 9999px;
  border: 1px solid transparent;
  font-size: 0.75rem;
  cursor: pointer;
  appearance: none;
  transition:
    background-color 0.15s ease,
    border-color 0.15s ease,
    box-shadow 0.15s ease,
    transform 0.15s ease;
}

.todo-assignee-pill--selected {
  border-color: var(--dp-accent-border);
  background-color: var(--dp-accent-bg);
  color: var(--dp-text-primary);
}

.todo-assignee-pill--unselected {
  border-color: var(--dp-border-primary);
  background-color: var(--dp-bg-card);
  color: var(--dp-text-secondary);
}

.todo-assignee-pill--selected:not(:disabled):hover {
  background-color: var(--dp-accent-bg-hover);
}

.todo-assignee-pill--unselected:not(:disabled):hover {
  background-color: var(--dp-bg-hover);
}

.todo-assignee-pill:focus-visible {
  outline: none;
  box-shadow: 0 0 0 3px var(--dp-accent-ring);
}

.todo-assignee-pill:not(:disabled):active {
  transform: translateY(1px);
}

.todo-assignee-pill:disabled {
  cursor: not-allowed;
  opacity: 0.6;
}

.todo-assignee-pill__avatar {
  flex-shrink: 0;
}

.todo-assignee-pill__label {
  display: block;
  min-width: 0;
  max-width: 8.75rem;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  font-weight: 600;
}
</style>
