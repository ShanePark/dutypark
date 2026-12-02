<script setup lang="ts">
import { nextTick, ref, toRef, useId, watch } from 'vue'
import { X } from '@lucide/vue'
import { useI18n } from 'vue-i18n'
import ProfileAvatar from '@/components/common/ProfileAvatar.vue'
import { useEscapeKey } from '@/composables/useEscapeKey'
import type { TodoParticipant } from '@/components/todo/TodoAssigneeEditor.vue'

const props = withDefaults(defineProps<{
  open: boolean
  participants: TodoParticipant[]
  assigneeIds: number[]
  /** The control that opened the sheet; focus returns to it. */
  anchor?: HTMLElement | null
}>(), {
  anchor: null,
})

const emit = defineEmits<{
  close: []
}>()

const { t } = useI18n()
const titleId = `todo-participants-sheet-title-${useId()}`
const closeButtonRef = ref<HTMLButtonElement | null>(null)

useEscapeKey(toRef(props, 'open'), requestClose)

function requestClose() {
  emit('close')
}

// The close button is the sheet's only control, so Tab stays on it.
function keepFocusInside(event: KeyboardEvent) {
  if (event.key !== 'Tab') return
  event.preventDefault()
  closeButtonRef.value?.focus()
}

function isAssignee(participant: TodoParticipant) {
  return participant.id != null && props.assigneeIds.includes(participant.id)
}

watch(
  () => props.open,
  (open, wasOpen) => {
    if (open) {
      void nextTick(() => closeButtonRef.value?.focus?.())
    } else if (wasOpen) {
      const anchor = props.anchor
      if (anchor?.isConnected) void nextTick(() => anchor.focus())
    }
  },
)
</script>

<template>
  <Teleport to="body">
    <div
      v-if="open"
      class="todo-participants-sheet-overlay fixed inset-0 z-[9998]"
      @click.stop="requestClose"
    />
    <div
      v-if="open"
      class="todo-participants-sheet fixed inset-x-0 bottom-0 z-[9999] flex flex-col"
      role="dialog"
      aria-modal="true"
      :aria-labelledby="titleId"
      @click.stop
      @keydown="keepFocusInside"
    >
      <div class="todo-participants-sheet-grabber" aria-hidden="true">
        <span />
      </div>
      <div class="flex items-center gap-3 px-4 pt-1 pb-2">
        <h3 :id="titleId" class="min-w-0 flex-1 truncate text-base font-bold text-dp-text-primary">
          {{ t('duty.todo.labels.participantsCount', { count: participants.length }) }}
        </h3>
        <button
          ref="closeButtonRef"
          type="button"
          class="-mr-2 grid h-11 w-11 shrink-0 cursor-pointer place-items-center rounded-xl text-dp-text-muted transition hover:bg-dp-bg-hover hover:text-dp-text-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
          :aria-label="t('common.actions.close')"
          :title="t('common.actions.close')"
          @click="requestClose"
        >
          <X class="h-5 w-5" aria-hidden="true" />
        </button>
      </div>
      <ul class="min-h-0 flex-1 overflow-y-auto px-4 pb-3">
        <li
          v-for="participant in participants"
          :key="participant.key"
          class="flex min-h-[3.25rem] items-center gap-3 border-t border-dp-border-primary text-sm text-dp-text-primary first:border-t-0"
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
            class="shrink-0 rounded-full bg-dp-bg-tertiary px-2 py-0.5 text-[11px] font-bold text-dp-text-secondary"
          >{{ t('duty.todo.labels.authorBadge') }}</span>
          <span
            v-if="isAssignee(participant)"
            class="shrink-0 rounded-full bg-dp-accent-soft px-2 py-0.5 text-[11px] font-bold text-dp-accent"
          >{{ t('duty.todo.labels.assignedBadge') }}</span>
        </li>
      </ul>
    </div>
  </Teleport>
</template>

<style scoped>
.todo-participants-sheet-overlay {
  background-color: var(--dp-overlay-scrim-soft);
  backdrop-filter: blur(var(--dp-overlay-blur));
}

.todo-participants-sheet {
  max-height: min(80dvh, 36rem);
  padding-bottom: env(safe-area-inset-bottom);
  background-color: var(--dp-bg-card);
  border-top: 1px solid var(--dp-border-primary);
  border-radius: 1.5rem 1.5rem 0 0;
  box-shadow: var(--dp-shadow-dropdown);
  overscroll-behavior: contain;
}

:global(.dark) .todo-participants-sheet {
  box-shadow: var(--dp-shadow-dropdown-dark);
}

.todo-participants-sheet-grabber {
  display: flex;
  justify-content: center;
  padding: 0.625rem 0 0.125rem;
}

.todo-participants-sheet-grabber span {
  width: 2.5rem;
  height: 0.25rem;
  border-radius: 9999px;
  background-color: var(--dp-border-secondary);
}
</style>
