<script setup lang="ts">
import { computed } from 'vue'
import { ChevronLeft, ChevronRight, FileSpreadsheet, Loader2, PencilLine, Users, X } from '@lucide/vue'
import { useI18n } from 'vue-i18n'
import { isLightColor } from '@/utils/color'
import { dutyTypeLabel } from '@/utils/dutyAbbreviation'
import { formatMonthDayLabel } from '@/components/common/datePickerGrid'
import type { DutyType, DutyTypeWithCount } from '@/views/duty/dutyViewTypes'

const props = defineProps<{
  batchEditMode: boolean
  dutyTypes: DutyType[]
  dutyTypesWithCount: DutyTypeWithCount[]
  isLoadingDuties: boolean
  focusedDay: number | null
  focusedDayDutyType: string | null
  currentYear: number
  currentMonth: number
  lastDayInMonth: number
  isCalendarMonthLoaded: boolean
  canEdit: boolean
  canEditMyCalendar: boolean
  otherDutyCount: number
  isOtherDutyActive: boolean
  teamHasDutyBatchTemplate: boolean
}>()

const emit = defineEmits<{
  (e: 'toggle-other-duties'): void
  (e: 'clear-other-duties'): void
  (e: 'toggle-batch-edit', value: boolean): void
  (e: 'show-excel-upload-modal'): void
  (e: 'quick-duty-change', dutyTypeId: number | null): void
  (e: 'update:focusedDay', value: number): void
}>()

const { t, locale } = useI18n()

const focusedDayValue = computed(() => props.focusedDay ?? 1)
const focusedDayLabel = computed(() =>
  formatMonthDayLabel(props.currentYear, props.currentMonth, focusedDayValue.value, locale.value),
)

function moveFocusDay(delta: number) {
  if (!props.isCalendarMonthLoaded) return
  const next = Math.min(props.lastDayInMonth, Math.max(1, focusedDayValue.value + delta))
  emit('update:focusedDay', next)
}

function toggleBatchEdit() {
  emit('toggle-batch-edit', !props.batchEditMode)
}
</script>

<template>
  <div
    v-if="batchEditMode"
    role="status"
    class="mb-2 rounded-xl border border-dp-warning-border bg-dp-warning-soft px-2.5 py-2 shadow-sm sm:px-4"
  >
    <div class="flex items-center justify-between gap-2">
      <div class="flex items-center gap-2">
        <span class="grid size-8 shrink-0 place-items-center rounded-full bg-dp-bg-primary text-dp-warning shadow-sm">
          <PencilLine class="size-4.5" aria-hidden="true" />
        </span>
        <p class="text-sm font-bold text-dp-text-primary">
          {{ t('duty.typesBar.editModeActive') }}
        </p>
      </div>
      <button
        type="button"
        @click="toggleBatchEdit"
        class="flex min-h-[44px] shrink-0 items-center justify-center gap-1.5 rounded-lg border border-dp-warning-border bg-dp-bg-primary px-2.5 sm:px-3.5 py-2 text-sm font-bold text-dp-warning-hover shadow-sm transition-colors hover:bg-dp-bg-hover focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-dp-warning cursor-pointer"
      >
        <X class="size-4" aria-hidden="true" />
        {{ t('duty.typesBar.exitEditMode') }}
      </button>
    </div>
    <p class="mt-1 text-xs leading-relaxed text-dp-text-secondary sm:text-sm">
      {{ t('duty.typesBar.editModeDescription') }}
    </p>
  </div>

  <div class="flex flex-wrap items-center justify-between gap-1 mb-1.5">
    <div class="flex flex-wrap items-center sm:gap-3" :class="batchEditMode ? 'w-full gap-2.5 sm:w-auto' : 'gap-2'">
      <template v-if="batchEditMode && dutyTypes.length > 0">
        <div class="flex flex-auto sm:flex-none items-center justify-between overflow-hidden rounded-lg border bg-dp-bg-tertiary border-dp-border-secondary">
          <button
            type="button"
            @click="moveFocusDay(-1)"
            :disabled="!isCalendarMonthLoaded || focusedDayValue === 1"
            :aria-label="t('duty.typesBar.prevDay')"
            class="flex size-11 shrink-0 items-center justify-center transition-all cursor-pointer disabled:opacity-30 disabled:cursor-not-allowed hover:bg-dp-bg-hover focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-dp-warning"
          >
            <ChevronLeft class="w-5 h-5 text-dp-text-secondary" />
          </button>
          <span class="flex items-center whitespace-nowrap px-1 text-sm font-bold text-dp-text-primary">{{ focusedDayLabel }}</span>
          <button
            type="button"
            @click="moveFocusDay(1)"
            :disabled="!isCalendarMonthLoaded || focusedDayValue === lastDayInMonth"
            :aria-label="t('duty.typesBar.nextDay')"
            class="flex size-11 shrink-0 items-center justify-center transition-all cursor-pointer disabled:opacity-30 disabled:cursor-not-allowed hover:bg-dp-bg-hover focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-dp-warning"
          >
            <ChevronRight class="w-5 h-5 text-dp-text-secondary" />
          </button>
        </div>
        <button
          v-for="dutyType in dutyTypes"
          type="button"
          :key="dutyType.id ?? 'off'"
          :disabled="!isCalendarMonthLoaded"
          @click="emit('quick-duty-change', dutyType.id)"
          class="duty-quick-btn"
          :title="dutyType.name"
          :aria-label="dutyType.name"
          :class="{ 'duty-quick-btn-active': focusedDayDutyType === dutyType.name || (!focusedDayDutyType && dutyType.id === null) }"
          :style="{
            '--duty-color': dutyType.color || 'var(--dp-duty-fallback)',
            '--duty-text': isLightColor(dutyType.color) ? 'var(--dp-text-on-light)' : 'var(--dp-text-on-dark)'
          } as any"
        >
          <span class="duty-quick-btn-inner">
            {{ dutyTypeLabel(dutyType, canEditMyCalendar) }}
          </span>
        </button>
      </template>

      <template v-else-if="dutyTypesWithCount.length > 0">
        <div v-for="dutyType in dutyTypesWithCount" :key="dutyType.id ?? 'off'" class="flex items-center gap-1">
          <span
            class="w-4 h-4 rounded border-2"
            :style="{ backgroundColor: dutyType.color || 'var(--dp-duty-fallback)', borderColor: 'var(--dp-border-primary)' }"
          ></span>
          <span class="text-xs sm:text-sm text-dp-text-secondary">{{ dutyType.name }}</span>
          <span class="text-xs sm:text-sm font-bold text-dp-text-primary">{{ dutyType.cnt }}</span>
        </div>
      </template>
      <span v-else-if="isLoadingDuties" class="text-sm text-dp-text-muted">
        <Loader2 class="w-4 h-4 animate-spin inline mr-1" />
        {{ t('duty.typesBar.loading') }}
      </span>
      <span v-else class="text-sm text-dp-text-muted">
        {{ t('duty.typesBar.empty') }}
      </span>
    </div>
    <div v-if="!batchEditMode" class="inline-flex rounded-lg border overflow-hidden ml-auto border-dp-border-secondary">
      <div
        v-if="!batchEditMode && isOtherDutyActive"
        class="flex min-h-[44px] items-stretch border-r border-dp-border-secondary bg-dp-accent-soft text-dp-accent-hover"
      >
        <button
          type="button"
          :aria-label="t('duty.typesBar.compare')"
          @click="emit('toggle-other-duties')"
          class="flex items-center gap-1.5 px-2.5 sm:px-3 py-1.5 text-xs sm:text-sm transition-colors duration-150 cursor-pointer hover:bg-dp-accent-soft-hover"
        >
          <Users class="w-4 h-4" />
          <span class="hidden sm:inline font-medium">{{ t('duty.typesBar.compare') }}</span>
          <span
            class="inline-flex min-w-[22px] items-center justify-center rounded-full border border-dp-accent-border bg-dp-bg-primary px-1.5 py-0.5 text-[11px] font-semibold leading-none text-dp-accent-hover shadow-sm"
          >
            {{ otherDutyCount }}
          </span>
        </button>
        <div class="my-2 w-px bg-dp-accent-border/80"></div>
        <button
          type="button"
          @click="emit('clear-other-duties')"
          class="grid min-w-[44px] place-items-center px-2 text-dp-accent-hover transition-colors duration-150 cursor-pointer hover:bg-dp-accent-soft-hover"
          :aria-label="t('duty.otherDuties.turnOff')"
          :title="t('duty.otherDuties.turnOff')"
        >
          <X class="w-4 h-4" />
        </button>
      </div>
      <button
        v-else-if="!batchEditMode"
        type="button"
        :aria-label="t('duty.typesBar.compare')"
        @click="emit('toggle-other-duties')"
        class="px-2.5 sm:px-3 py-1.5 min-h-[44px] text-xs sm:text-sm transition-colors duration-150 flex items-center gap-1.5 border-r cursor-pointer border-dp-border-secondary hover:bg-dp-bg-hover hover:text-dp-text-primary text-dp-text-secondary"
      >
        <Users class="w-4 h-4" />
        <span class="hidden sm:inline font-medium">{{ t('duty.typesBar.compare') }}</span>
      </button>
      <button
        v-if="canEdit && !batchEditMode"
        @click="toggleBatchEdit"
        class="px-2 sm:px-3 py-1.5 min-h-[44px] text-xs sm:text-sm transition-colors duration-150 border-r last:border-r-0 cursor-pointer border-dp-border-secondary hover:bg-dp-bg-hover"
      >
        {{ t('duty.typesBar.editMode') }}
      </button>
      <button
        v-if="canEditMyCalendar && teamHasDutyBatchTemplate && !batchEditMode"
        @click="emit('show-excel-upload-modal')"
        class="px-2 sm:px-3 py-1.5 min-h-[44px] text-xs sm:text-sm transition-colors duration-150 flex items-center gap-1 cursor-pointer hover:bg-dp-bg-hover"
      >
        <FileSpreadsheet class="w-4 h-4" />
        <span class="hidden sm:inline">{{ t('duty.typesBar.excel') }}</span>
      </button>
    </div>
  </div>
</template>
