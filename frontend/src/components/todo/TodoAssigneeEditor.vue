<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { Check } from '@lucide/vue'
import { useI18n } from 'vue-i18n'
import Swal from 'sweetalert2'
import ProfileAvatar from '@/components/common/ProfileAvatar.vue'
import { useEscapeKey } from '@/composables/useEscapeKey'

export interface TodoParticipant {
  key: string
  id: number | null
  name: string
  hasProfilePhoto: boolean
  profilePhotoVersion: number
  isAuthor: boolean
}

// Rendered in place of the assignee rows only while editing; each edit mounts it afresh, so the
// draft starts from the saved assignees and survives a failed save, which keeps it mounted.
const props = withDefaults(defineProps<{
  participants: TodoParticipant[]
  selectedIds: number[]
  saving?: boolean
}>(), {
  saving: false,
})

const emit = defineEmits<{
  cancel: []
  save: [ids: number[]]
}>()

const { t } = useI18n()

const rootRef = ref<HTMLElement | null>(null)
let firstRow: HTMLElement | null = null
const draftIds = ref<number[]>([...props.selectedIds])

// Only members with an id can be assigned.
const choices = computed(() => props.participants.filter(
  (participant): participant is TodoParticipant & { id: number } => participant.id != null,
))
const draftCount = computed(() => draftIds.value.length)

// Registered after the modal's own handler, so Escape cancels the edit and leaves the modal open.
useEscapeKey(ref(true), () => {
  // The Escape that dismisses the save-failure alert also reaches this handler; it must not
  // discard the selection the alert asks the member to retry with. Toasts do not take Escape.
  if (Swal.isVisible() && !Swal.getPopup()?.classList.contains('swal2-toast')) return
  requestCancel()
})

function setFirstRow(element: unknown) {
  firstRow = element as HTMLElement | null
}

function isChecked(id: number) {
  return draftIds.value.includes(id)
}

function toggle(id: number) {
  if (props.saving) return
  draftIds.value = isChecked(id)
    ? draftIds.value.filter((selected) => selected !== id)
    : [...draftIds.value, id]
}

function requestCancel() {
  if (props.saving) return
  emit('cancel')
}

function requestSave() {
  if (props.saving) return
  const selected = new Set(draftIds.value)
  emit('save', choices.value.flatMap((participant) => selected.has(participant.id) ? [participant.id] : []))
}

onMounted(() => {
  ;(firstRow ?? rootRef.value)?.focus?.()
})

// Saving disables the focused control, which would drop focus to <body>; the editor keeps it, so
// the failure alert returns focus into the editor when it is dismissed.
watch(
  () => props.saving,
  (saving) => {
    if (saving) rootRef.value?.focus?.()
  },
)
</script>

<template>
  <div
    ref="rootRef"
    class="todo-assignee-editor outline-none"
    role="group"
    :aria-label="t('duty.todo.fields.assignees')"
    :aria-busy="saving ? 'true' : undefined"
    tabindex="-1"
  >
    <div class="-mx-2 space-y-0.5">
      <button
        v-for="(participant, index) in choices"
        :key="participant.key"
        :ref="index === 0 ? setFirstRow : undefined"
        type="button"
        role="checkbox"
        :aria-checked="isChecked(participant.id)"
        :disabled="saving"
        class="flex min-h-11 w-full cursor-pointer items-center gap-2.5 rounded-lg px-2 text-left text-sm text-dp-text-primary transition hover:bg-dp-bg-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-dp-accent-ring disabled:cursor-not-allowed disabled:opacity-60"
        :class="{ 'bg-dp-accent-soft hover:bg-dp-accent-soft-hover': isChecked(participant.id) }"
        @click="toggle(participant.id)"
      >
        <ProfileAvatar
          :member-id="participant.id"
          :name="participant.name"
          :has-profile-photo="participant.hasProfilePhoto"
          :profile-photo-version="participant.profilePhotoVersion"
          size="sm"
          aria-hidden="true"
        />
        <span class="min-w-0 flex-1 truncate">{{ participant.name }}</span>
        <span
          v-if="participant.isAuthor"
          class="shrink-0 rounded-full px-2 py-0.5 text-[11px] font-bold text-dp-text-secondary"
          :class="isChecked(participant.id) ? 'bg-dp-bg-card' : 'bg-dp-bg-tertiary'"
        >{{ t('duty.todo.labels.authorBadge') }}</span>
        <span
          class="grid h-5 w-5 shrink-0 place-items-center rounded-md border-2 transition"
          :class="isChecked(participant.id) ? 'border-dp-accent bg-dp-accent text-dp-text-on-dark' : 'border-dp-border-secondary bg-dp-bg-card'"
          aria-hidden="true"
        >
          <Check v-if="isChecked(participant.id)" class="h-3.5 w-3.5" :stroke-width="3" />
        </span>
      </button>
    </div>

    <div class="mt-2 flex items-center gap-2 border-t border-dp-border-primary pt-2.5">
      <span class="min-w-0 flex-1 truncate text-xs text-dp-text-muted" aria-live="polite">
        {{ t('duty.todo.assigneePicker.selectedCount', { count: draftCount }) }}
      </span>
      <button
        type="button"
        class="min-h-9 shrink-0 cursor-pointer rounded-lg px-3 text-sm transition btn-outline max-sm:min-h-11 max-sm:px-4 disabled:cursor-not-allowed disabled:opacity-50"
        :disabled="saving"
        @click="requestCancel"
      >{{ t('common.actions.cancel') }}</button>
      <button
        type="button"
        class="min-h-9 shrink-0 cursor-pointer rounded-lg bg-dp-accent px-3 text-sm font-bold text-dp-text-on-dark transition hover:bg-dp-accent-hover max-sm:min-h-11 max-sm:px-4 disabled:cursor-not-allowed disabled:opacity-50"
        :disabled="saving"
        @click="requestSave"
      >{{ t('common.actions.done') }}</button>
    </div>
  </div>
</template>
