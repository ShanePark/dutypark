<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { X, RotateCcw, Lock, Unlock, Loader2 } from '@lucide/vue'
import { useI18n } from 'vue-i18n'
import BaseModal from '@/components/common/BaseModal.vue'
import CharacterCounter from '@/components/common/CharacterCounter.vue'
import DatePickerField from '@/components/common/DatePickerField.vue'
import InlineErrorMessage from '@/components/common/InlineErrorMessage.vue'
import ToggleSwitch from '@/components/common/ToggleSwitch.vue'
import { useTouchedFields } from '@/composables/useTouchedFields'
import { formatDateOnly, parseDateOnly } from '@/utils/date'

interface DDay {
  id?: number
  title: string
  date: string
  isPrivate: boolean
  calc?: number
  dDayText?: string
}

interface Props {
  isOpen: boolean
  dday?: DDay | null
  isSubmitting?: boolean
  /** A failed save, shown inline above the footer until the user edits or retries. */
  error?: string | null
}

const props = withDefaults(defineProps<Props>(), {
  isSubmitting: false,
  error: null,
})

const emit = defineEmits<{
  (e: 'close'): void
  (e: 'save', dday: DDay): void
}>()

const { t } = useI18n()

const title = ref('')
const date = ref('')
const isPrivate = ref(false)

const isTitleMissing = computed(() => !title.value.trim())
const isDateMissing = computed(() => !date.value)

const { touch, showInvalid, reset: resetTouched } = useTouchedFields<'title' | 'date'>()
const saveError = ref<string | null>(null)

watch(() => props.error, (error) => {
  saveError.value = error
})

// Only user edits count: the open watcher also rewrites these values.
function handleTitleInput(event: Event) {
  saveError.value = null
  if (!(event.target as HTMLInputElement).value) touch('title')
}

function handleDateChange(value: string) {
  saveError.value = null
  if (!value) touch('date')
}

function togglePrivate() {
  saveError.value = null
  isPrivate.value = !isPrivate.value
}

watch(
  () => props.isOpen,
  (open) => {
    if (open) {
      if (props.dday) {
        title.value = props.dday.title
        date.value = props.dday.date
        isPrivate.value = props.dday.isPrivate
      } else {
        title.value = ''
        date.value = formatDateOnly(new Date())
        isPrivate.value = false
      }
      resetTouched()
      saveError.value = props.error
    }
  }
)

function addDays(days: number) {
  saveError.value = null
  if (date.value) {
    const currentDate = parseDateOnly(date.value)
    currentDate.setDate(currentDate.getDate() + days)
    date.value = formatDateOnly(currentDate)
  }
}

function resetToToday() {
  saveError.value = null
  date.value = formatDateOnly(new Date())
}

function handleSave() {
  if (props.isSubmitting || !title.value.trim() || !date.value) {
    return
  }
  emit('save', {
    id: props.dday?.id,
    title: title.value.trim(),
    date: date.value,
    isPrivate: isPrivate.value,
  })
}

function handleClose() {
  if (props.isSubmitting) {
    return
  }
  emit('close')
}
</script>

<template>
  <BaseModal
    :is-open="isOpen"
    size="md"
    height="default"
    :close-on-backdrop="!isSubmitting"
    :close-on-escape="!isSubmitting"
    @close="handleClose"
  >
    <div class="modal-header">
      <h2>{{ dday ? t('duty.ddayModal.editTitle') : t('duty.ddayModal.addTitle') }}</h2>
      <button @click="handleClose" :disabled="isSubmitting" class="p-2 rounded-full hover-close-btn cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed">
        <X class="w-6 h-6 text-dp-text-primary" />
      </button>
    </div>

    <div class="modal-body-form-compact">
      <div>
        <label class="form-label">
          {{ t('duty.ddayModal.fields.title') }} <span class="text-dp-danger">*</span>
          <CharacterCounter :current="title.length" :max="30" />
        </label>
        <input
          v-model="title"
          type="text"
          maxlength="30"
          class="form-control"
          :placeholder="t('duty.ddayModal.placeholders.title')"
          :aria-invalid="showInvalid('title', isTitleMissing)"
          :disabled="isSubmitting"
          @input="handleTitleInput"
          @blur="touch('title')"
        />
      </div>

      <div>
        <label class="form-label">
          {{ t('duty.ddayModal.fields.date') }} <span class="text-dp-danger">*</span>
        </label>
        <DatePickerField
          v-model="date"
          :invalid="showInvalid('date', isDateMissing)"
          @update:model-value="handleDateChange"
          :aria-label="t('duty.ddayModal.fields.date')"
          :disabled="isSubmitting"
        />
      </div>

      <div class="grid grid-cols-5 gap-[5px] text-xs min-[350px]:gap-1.5 min-[350px]:text-[13px] sm:gap-2 sm:text-sm">
        <button
          @click="addDays(-7)"
          :disabled="isSubmitting"
          class="date-adjust-btn"
        >
          {{ t('duty.ddayModal.quick.minusWeek') }}
        </button>
        <button
          @click="addDays(-1)"
          :disabled="isSubmitting"
          class="date-adjust-btn"
        >
          {{ t('duty.ddayModal.quick.minusDay') }}
        </button>
        <button
          @click="resetToToday"
          :disabled="isSubmitting"
          class="date-adjust-btn date-adjust-btn--today"
        >
          <RotateCcw class="w-3 h-3 shrink-0" />
          {{ t('duty.ddayModal.quick.today') }}
        </button>
        <button
          @click="addDays(1)"
          :disabled="isSubmitting"
          class="date-adjust-btn"
        >
          {{ t('duty.ddayModal.quick.plusDay') }}
        </button>
        <button
          @click="addDays(7)"
          :disabled="isSubmitting"
          class="date-adjust-btn"
        >
          {{ t('duty.ddayModal.quick.plusWeek') }}
        </button>
      </div>

      <div class="flex items-center justify-between p-3 rounded-lg bg-dp-bg-secondary">
        <div class="flex items-center gap-2">
          <component :is="isPrivate ? Lock : Unlock" class="w-5 h-5 text-dp-text-secondary" />
          <span class="text-sm text-dp-text-primary">{{ t('visibility.labels.private') }}</span>
        </div>
        <ToggleSwitch
          :model-value="isPrivate"
          class="m-only"
          :disabled="isSubmitting"
          :label="t('visibility.labels.private')"
          @update:model-value="togglePrivate"
        />
        <button
          @click="togglePrivate"
          :disabled="isSubmitting"
          class="m-hidden relative inline-flex h-6 w-11 items-center rounded-full transition cursor-pointer"
          :class="isPrivate ? 'bg-dp-accent' : 'bg-dp-border-secondary'"
        >
          <span
            class="inline-block h-4 w-4 transform rounded-full bg-dp-bg-primary transition"
            :class="isPrivate ? 'translate-x-6' : 'translate-x-1'"
          ></span>
        </button>
      </div>
    </div>

    <InlineErrorMessage :message="saveError" />
    <div class="modal-actions-compact modal-actions-end modal-footer-safe">
      <button
        @click="handleClose"
        :disabled="isSubmitting"
        class="m-btn m-btn-outline flex-1 sm:flex-none px-4 py-2 rounded-lg transition btn-outline cursor-pointer"
      >
        <span>{{ t('common.actions.cancel') }}</span>
      </button>
      <button
        @click="handleSave"
        :disabled="isSubmitting || isTitleMissing || isDateMissing"
        class="m-btn m-btn-primary flex-1 sm:flex-none px-4 py-2 bg-dp-accent text-dp-text-on-dark rounded-lg hover:bg-dp-accent-hover transition disabled:opacity-50 disabled:cursor-not-allowed cursor-pointer flex items-center justify-center gap-2"
      >
        <Loader2 v-if="isSubmitting" class="w-4 h-4 animate-spin" />
        <span>{{ isSubmitting ? t('duty.ddayModal.saving') : t('duty.ddayModal.save') }}</span>
      </button>
    </div>
  </BaseModal>
</template>

<style scoped>
@media (max-height: 480px) {
  .modal-header,
  .modal-body-form-compact,
  .modal-actions-compact {
    padding-block: 8px;
  }

  .modal-body-form-compact > :not(:last-child) {
    margin-block-end: 8px;
  }
}

.date-adjust-btn {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 2px;
  min-width: 0;
  min-height: 44px;
  border-radius: 0.5rem;
  font-weight: 500;
  cursor: pointer;
  background-color: var(--dp-bg-tertiary);
  color: var(--dp-text-primary);
  border: 1px solid transparent;
  transition: all 0.15s ease;
  position: relative;
  overflow: hidden;
}

@media (min-width: 640px) and (pointer: fine) {
  .date-adjust-btn {
    min-height: 40px;
    gap: 4px;
  }
}

@media (max-width: 379px) {
  .date-adjust-btn:lang(en) {
    letter-spacing: -0.025em;
  }

  .date-adjust-btn--today:lang(en) svg {
    display: none;
  }
}

.date-adjust-btn:hover {
  border-color: var(--dp-border-secondary);
  box-shadow: var(--dp-shadow-sm);
}

.date-adjust-btn:active {
  transform: scale(0.92);
  box-shadow: inset 0 1px 3px color-mix(in srgb, var(--dp-overlay-scrim) 30%, transparent);
}

/* The dark accent fill is close to the modal surface, so the outline is what sets Today apart. */
.date-adjust-btn--today,
.date-adjust-btn--today:hover {
  border-color: var(--dp-accent-border);
}

.date-adjust-btn--today {
  background-color: var(--dp-accent-bg);
  color: var(--dp-accent-text);
  font-weight: 600;
}

.date-adjust-btn--today:hover {
  filter: brightness(0.95);
}
</style>
