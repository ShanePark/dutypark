<script setup lang="ts">
import { computed, ref, useId, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { ChevronDown, X } from '@lucide/vue'
import BaseModal from '@/components/common/BaseModal.vue'
import { buildYearOptions } from './datePickerGrid'

const props = defineProps<{
  isOpen: boolean
  currentYear: number
  currentMonth: number
}>()

const emit = defineEmits<{
  close: []
  select: [year: number, month: number]
  goToThisMonth: []
}>()

const { t, locale } = useI18n()
const titleId = `year-month-picker-title-${useId()}`
const pickerYear = ref(props.currentYear)
const yearOptions = computed(() => buildYearOptions(pickerYear.value))
const monthFormatter = computed(() => new Intl.DateTimeFormat(locale.value, { month: 'long' }))
const dateFormatter = computed(() => new Intl.DateTimeFormat(locale.value, { year: 'numeric', month: 'long' }))
const monthNames = computed(() =>
  Array.from({ length: 12 }, (_, index) => monthFormatter.value.format(new Date(2024, index, 1))),
)

watch(() => props.isOpen, (open) => {
  if (open) {
    pickerYear.value = props.currentYear
  }
})

function changeYear(event: Event) {
  pickerYear.value = Number((event.target as HTMLSelectElement).value)
}

function selectYearMonth(month: number) {
  emit('select', pickerYear.value, month)
}

function handleGoToThisMonth() {
  emit('goToThisMonth')
}
</script>

<template>
  <BaseModal
    :is-open="isOpen"
    size="sm"
    height="fit"
    rounded
    panel-class="border border-dp-border-primary"
    :aria-labelledby="titleId"
    @close="emit('close')"
  >
    <div class="modal-header m-only">
      <h2 :id="titleId">{{ t('common.calendar.pickerTitle') }}</h2>
      <button
        type="button"
        @click="emit('close')"
        class="hover-close-btn cursor-pointer text-dp-text-primary"
        :aria-label="t('common.actions.close')"
      >
        <X class="w-5 h-5" aria-hidden="true" />
      </button>
    </div>

    <div class="year-month-picker__year-nav flex shrink-0 justify-center pt-3 sm:border-b sm:border-dp-border-primary sm:bg-dp-bg-tertiary sm:py-4">
      <div class="relative">
        <select
          :value="pickerYear"
          :aria-label="t('common.datePicker.chooseYear')"
          class="h-11 cursor-pointer appearance-none rounded-xl border border-dp-border-secondary bg-dp-bg-tertiary pl-4 pr-9 text-center text-lg font-bold text-dp-text-primary hover:border-dp-accent focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-dp-accent"
          @change="changeYear"
        >
          <option v-for="year in yearOptions" :key="year" :value="year">
            {{ t('common.calendar.yearLabel', { year }) }}
          </option>
        </select>
        <ChevronDown
          class="pointer-events-none absolute right-3 top-1/2 size-4 -translate-y-1/2 text-dp-text-secondary"
          aria-hidden="true"
        />
      </div>
    </div>

    <div class="modal-body-form-compact space-y-0">
      <div class="grid grid-cols-4 gap-1.5 sm:gap-2">
        <button
          v-for="(name, idx) in monthNames"
          :key="idx"
          @click="selectYearMonth(idx + 1)"
          class="py-2.5 sm:py-3 px-1.5 sm:px-2 max-sm:min-h-11 rounded-lg text-sm font-medium transition cursor-pointer"
          :class="
            pickerYear === currentYear && idx + 1 === currentMonth
              ? 'bg-dp-accent text-dp-text-on-dark'
              : 'month-btn'
          "
          :style="
            pickerYear === currentYear && idx + 1 === currentMonth
              ? {}
              : { color: 'var(--dp-text-secondary)' }
          "
        >
          {{ name }}
        </button>
      </div>
    </div>

    <div class="modal-actions modal-footer-safe">
      <button
        @click="emit('close')"
        class="close-btn m-btn m-btn-outline flex-1 px-3 sm:px-4 py-2 rounded-lg font-medium transition text-sm cursor-pointer bg-dp-bg-tertiary text-dp-text-secondary"
      >
        {{ t('common.actions.cancel') }}
      </button>
      <button
        @click="handleGoToThisMonth"
        class="m-btn m-btn-primary flex-[3] max-sm:flex-1 px-3 sm:px-4 py-2 bg-dp-accent hover:bg-dp-accent-hover rounded-lg text-dp-text-on-dark font-medium transition text-sm cursor-pointer"
      >
        <span class="m-hidden">{{ t('common.calendar.thisMonth', { date: dateFormatter.format(new Date()) }) }}</span>
        <span class="m-only">{{ t('common.calendar.currentMonthShort') }}</span>
      </button>
    </div>
  </BaseModal>
</template>
