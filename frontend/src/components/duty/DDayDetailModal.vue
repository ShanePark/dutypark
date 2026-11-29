<script setup lang="ts">
import { computed } from 'vue'
import { X, Star, Pencil, Trash2, Lock, CalendarCheck } from '@lucide/vue'
import { useI18n } from 'vue-i18n'
import BaseModal from '@/components/common/BaseModal.vue'
import ToggleSwitch from '@/components/common/ToggleSwitch.vue'
import { formatDisplayDate } from '@/utils/date'

interface DDay {
  id: number
  title: string
  date: string
  isPrivate: boolean
  calc: number
  dDayText: string
}

interface Props {
  isOpen: boolean
  dday: DDay | null
  isPinned: boolean
  canEdit: boolean
}

const props = defineProps<Props>()

const { t } = useI18n()

const emit = defineEmits<{
  (e: 'close'): void
  (e: 'edit', dday: DDay): void
  (e: 'delete', dday: DDay): void
  (e: 'toggle-pin', dday: DDay): void
}>()

function handleClose() {
  emit('close')
}

function handleEdit() {
  if (props.dday) {
    emit('edit', props.dday)
  }
}

function handleDelete() {
  if (props.dday) {
    emit('delete', props.dday)
  }
}

function handleTogglePin() {
  if (props.dday) {
    emit('toggle-pin', props.dday)
  }
}

const formattedDate = computed(() => (props.dday ? formatDisplayDate(props.dday.date) : ''))

// Phones follow the D-Day list's colour rule (DDayList `stateClass`); desktop keeps the badges above.
const ddayPhoneBadgeClass = computed(() => {
  if (!props.dday) return ''
  const calc = props.dday.calc
  if (calc < 0) return 'dday-detail-badge--past'
  if (calc <= 3) return 'dday-detail-badge--urgent'
  if (calc <= 14) return 'dday-detail-badge--soon'
  return 'dday-detail-badge--future'
})

// Get D-Day badge color based on calc value
const ddayBadgeClass = computed(() => {
  if (!props.dday) return ''
  const calc = props.dday.calc

  if (calc === 0) {
    // D-DAY
    return 'dday-badge-today'
  } else if (calc < 0) {
    // D+ (past)
    return 'dday-badge-past'
  } else if (calc <= 3) {
    // D-1 to D-3 (upcoming)
    return `dday-badge-upcoming-${calc}`
  } else {
    // D-4 or more
    return 'dday-badge-future'
  }
})
</script>

<template>
  <BaseModal
    :is-open="isOpen && !!dday"
    size="md"
    height="default"
    rounded
    @close="handleClose"
  >
    <template v-if="dday">
      <div class="modal-header">
        <h2>{{ t('duty.ddayDetail.title') }}</h2>
        <button
          @click="handleClose"
          class="p-2 rounded-full hover-close-btn cursor-pointer"
        >
          <X class="w-5 h-5 text-dp-text-primary" />
        </button>
      </div>

      <div class="modal-body-form-lg">
        <div class="flex items-center justify-center">
          <div
            class="dday-detail-badge inline-flex items-center px-6 py-3 rounded-full text-2xl font-bold shadow-lg"
            :class="[ddayBadgeClass, ddayPhoneBadgeClass]"
          >
            {{ dday.dDayText }}
          </div>
        </div>

        <div>
          <label class="block text-xs font-medium mb-1 text-dp-text-muted">
            {{ t('duty.ddayDetail.labels.title') }}
          </label>
          <p class="text-lg flex items-center gap-2 text-dp-text-primary">
            <Lock v-if="dday.isPrivate" class="w-4 h-4 flex-shrink-0 text-dp-text-muted" />
            {{ dday.title }}
          </p>
        </div>

        <div>
          <label class="block text-xs font-medium mb-1 text-dp-text-muted">
            {{ t('duty.ddayDetail.labels.date') }}
          </label>
          <p class="text-base flex items-center gap-2 text-dp-text-primary">
            <CalendarCheck class="w-4 h-4 text-dp-text-muted" />
            {{ formattedDate }}
          </p>
        </div>

        <div class="flex items-center justify-between p-3 rounded-lg bg-dp-bg-secondary">
          <div class="flex items-center gap-2">
            <Star
              class="w-5 h-5"
              :class="isPinned ? 'text-dp-warning fill-dp-warning' : ''"
              :style="!isPinned ? { color: 'var(--dp-text-muted)' } : {}"
            />
            <span class="text-sm text-dp-text-primary">
              {{ t('duty.ddayDetail.pin') }}
            </span>
          </div>
          <ToggleSwitch
            class="m-only"
            :model-value="isPinned"
            :label="t('duty.ddayDetail.pin')"
            @update:model-value="handleTogglePin"
          />
          <button
            @click="handleTogglePin"
            class="m-hidden relative inline-flex h-6 w-11 items-center rounded-full transition-colors cursor-pointer"
            :class="isPinned ? 'bg-dp-warning' : 'bg-dp-border-secondary'"
          >
            <span
              class="inline-block h-4 w-4 transform rounded-full bg-dp-bg-primary transition"
              :class="isPinned ? 'translate-x-6' : 'translate-x-1'"
            ></span>
          </button>
        </div>
      </div>

      <div class="modal-actions modal-actions-between modal-footer-safe" :class="{ 'm-hidden': !canEdit }">
        <div class="flex gap-2">
          <button
            v-if="canEdit"
            @click="handleEdit"
            class="m-btn m-btn-outline flex items-center gap-1.5 px-3 py-2 rounded-lg transition btn-outline cursor-pointer"
          >
            <Pencil class="w-4 h-4" />
            <span>{{ t('duty.ddayDetail.edit') }}</span>
          </button>
          <button
            v-if="canEdit"
            @click="handleDelete"
            class="m-btn m-btn-danger flex items-center gap-1.5 px-3 py-2 rounded-lg text-dp-danger border border-dp-danger-border hover:bg-dp-danger-soft transition cursor-pointer"
          >
            <Trash2 class="w-4 h-4" />
            <span>{{ t('common.actions.delete') }}</span>
          </button>
        </div>
        <button
          @click="handleClose"
          class="m-hidden px-4 py-2 rounded-lg transition btn-outline cursor-pointer"
        >
          {{ t('common.actions.close') }}
        </button>
      </div>
    </template>
  </BaseModal>
</template>

<style scoped>
/* B1: a 12% tint of the list's state colour, so the text keeps its contrast. */
@media (max-width: 639px) {
  .dday-detail-badge {
    box-shadow: none;
    animation: none;
  }

  .dday-detail-badge--urgent {
    color: var(--dp-danger-hover);
    background: color-mix(in srgb, var(--dp-danger-hover) 12%, transparent);
  }

  .dday-detail-badge--soon {
    color: var(--dp-warning-hover);
    background: color-mix(in srgb, var(--dp-warning-hover) 12%, transparent);
  }

  .dday-detail-badge--past {
    color: var(--dp-text-muted);
    background: color-mix(in srgb, var(--dp-text-muted) 12%, transparent);
  }

  .dday-detail-badge--future {
    color: var(--dp-text-primary);
    background: var(--dp-bg-tertiary);
  }

  :global(.dark .dday-detail-badge--urgent) {
    color: color-mix(in srgb, var(--dp-danger) 70%, white);
    background: color-mix(in srgb, var(--dp-danger) 18%, transparent);
  }

  :global(.dark .dday-detail-badge--soon) {
    color: color-mix(in srgb, var(--dp-warning) 85%, white);
    background: color-mix(in srgb, var(--dp-warning) 18%, transparent);
  }
}
</style>
