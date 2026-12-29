<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { Calendar, ChevronDown, ChevronLeft, ChevronRight, Lock, X } from '@lucide/vue'
import { useEscapeKey } from '@/composables/useEscapeKey'
import { useModalFocus } from '@/composables/useModalFocus'
import { formatDateOnly } from '@/utils/date'
import {
  DAYS_PER_WEEK,
  addDaysIso,
  addMonthsIso,
  buildMonthGrid,
  buildMonthOptions,
  buildYearOptions,
  buildWeekdayLabels,
  clampIsoToRange,
  countDaysInclusive,
  endOfWeekIso,
  formatDayLabel,
  formatFieldValue,
  formatMonthLabel,
  isDateDisabled,
  isIsoDate,
  maxPopoverWidth,
  resolveInitialMonth,
  resolveMonthFocus,
  resolvePopoverPosition,
  resolveRangeDayState,
  resolveRangeMin,
  startOfWeekIso,
  toMonth,
  type DatePickerMonth,
  type PopoverPosition,
} from './datePickerGrid'

// Forward the caller's id and layout attributes to the trigger, never the clear button.
defineOptions({ inheritAttrs: false })

const props = withDefaults(
  defineProps<{
    /** ISO `YYYY-MM-DD`; `''` means empty. */
    modelValue: string
    /**
     * `'range'` picks the end of a span from `rangeStart`; it emits only on the footer confirm.
     */
    mode?: 'single' | 'range'
    /** ISO anchor the range is measured from; required when `mode` is `'range'`. */
    rangeStart?: string
    /** ISO date, inclusive. */
    min?: string
    /** ISO date, inclusive. */
    max?: string
    disabled?: boolean
    /** Shows the value, opens nothing. */
    readonly?: boolean
    invalid?: boolean
    ariaLabel?: string
    /** Enables clearing an optional single date and names the clear button. */
    clearLabel?: string
    placeholder?: string
  }>(),
  {
    mode: 'single',
    rangeStart: undefined,
    min: undefined,
    max: undefined,
    disabled: false,
    readonly: false,
    invalid: false,
    ariaLabel: undefined,
    clearLabel: undefined,
    placeholder: undefined,
  },
)

const emit = defineEmits<{
  'update:modelValue': [value: string]
  'backdrop-dismiss': []
}>()

const { t, locale } = useI18n()

const triggerRef = ref<HTMLButtonElement | null>(null)
const popoverRef = ref<HTMLElement | null>(null)

const isOpen = ref(false)
const todayIso = ref(formatDateOnly(new Date()))
const visibleMonth = ref<DatePickerMonth>(toMonth(todayIso.value))
const focusedDate = ref(todayIso.value)
const position = ref<PopoverPosition | null>(null)
const popoverMaxWidth = ref<number | null>(null)

/** Range mode only: the day a click has staged, still unemitted until confirm. */
const pendingDate = ref('')
const hoveredDate = ref('')
const isFocusInGrid = ref(false)

const canOpen = computed(() => !props.disabled && !props.readonly)
const hasValue = computed(() => isIsoDate(props.modelValue))
const canClear = computed(
  () => props.clearLabel && props.mode === 'single' && canOpen.value && hasValue.value,
)
const displayValue = computed(() => formatFieldValue(props.modelValue, locale.value))
const placeholderText = computed(() => props.placeholder ?? t('common.datePicker.placeholder'))
const weekdayLabels = computed(() => buildWeekdayLabels(locale.value))
const monthLabel = computed(() =>
  formatMonthLabel(visibleMonth.value.year, visibleMonth.value.month, locale.value),
)

/** Empty outside a usable range mode, so it also serves as the mode switch. */
const rangeAnchor = computed(() =>
  props.mode === 'range' && isIsoDate(props.rangeStart) ? props.rangeStart : '',
)
const isRange = computed(() => rangeAnchor.value !== '')
/** Bounds disabling, keyboard moves and the previous-month arrow; range mode adds the anchor. */
const effectiveMin = computed(() =>
  isRange.value ? resolveRangeMin(props.min, rangeAnchor.value) : props.min,
)

const dialogLabel = computed(() =>
  t(isRange.value ? 'common.datePicker.rangeDialogLabel' : 'common.datePicker.dialogLabel'),
)

const visibleMonthStart = computed(
  () => `${visibleMonth.value.year}-${String(visibleMonth.value.month).padStart(2, '0')}-01`,
)
const canGoPrevious = computed(
  () => !isDateDisabled(addDaysIso(visibleMonthStart.value, -1), effectiveMin.value),
)
const canGoNext = computed(
  () => !isDateDisabled(addMonthsIso(visibleMonthStart.value, 1), undefined, props.max),
)
const yearFirst = computed(() => {
  const formatter = new Intl.DateTimeFormat(locale.value, { year: 'numeric', month: 'short' })
  return formatter.formatToParts()[0]?.type === 'year'
})
const monthControls = computed(() => {
  const { year } = visibleMonth.value
  const yearControl = {
    key: 'year' as const,
    label: t('common.datePicker.chooseYear'),
    options: buildYearOptions(year, effectiveMin.value, props.max).map(value => ({
      value,
      label: t('common.calendar.yearLabel', { year: value }),
      disabled: false,
    })),
  }
  const monthControl = {
    key: 'month' as const,
    label: t('common.datePicker.chooseMonth'),
    options: buildMonthOptions(year, locale.value, effectiveMin.value, props.max),
  }
  return yearFirst.value ? [yearControl, monthControl] : [monthControl, yearControl]
})
const canGoToToday = computed(() => !isDateDisabled(todayIso.value, effectiveMin.value, props.max))

/** Hover wins over the keyboard cursor, and both win over the staged day that confirm commits. */
const previewEnd = computed(() => {
  if (!isRange.value) return ''
  if (hoveredDate.value !== '') return hoveredDate.value
  return isFocusInGrid.value ? focusedDate.value : pendingDate.value
})

const canConfirm = computed(() => isRange.value && pendingDate.value !== '')

const pendingRange = computed(() => {
  if (!canConfirm.value) return null
  return {
    end: formatFieldValue(pendingDate.value, locale.value),
    days: countDaysInclusive(rangeAnchor.value, pendingDate.value),
  }
})

const anchorLabel = computed(() => formatFieldValue(rangeAnchor.value, locale.value))

const gridCells = computed(() =>
  buildMonthGrid(visibleMonth.value.year, visibleMonth.value.month).map((cell) => {
    const rangeState = isRange.value
      ? resolveRangeDayState(cell.date, rangeAnchor.value, previewEnd.value)
      : 'none'
    return {
      ...cell,
      label: formatDayLabel(cell.date, locale.value),
      isDisabled: isDateDisabled(cell.date, effectiveMin.value, props.max),
      isToday: cell.date === todayIso.value,
      isSelected: isRange.value
        ? cell.date === pendingDate.value
        : cell.date === props.modelValue,
      rangeClass: rangeState === 'none' ? '' : `date-picker-day--range-${rangeState}`,
    }
  }),
)

const weeks = computed(() => {
  const cells = gridCells.value
  return Array.from({ length: cells.length / DAYS_PER_WEEK }, (_, index) =>
    cells.slice(index * DAYS_PER_WEEK, (index + 1) * DAYS_PER_WEEK),
  )
})

// Roving tabindex: exactly one day is tabbable. A month the user paged to may not contain the
// focused day, so fall back to a day that can take focus.
const rovingDate = computed(() => {
  const cells = gridCells.value
  if (cells.some((cell) => cell.date === focusedDate.value && !cell.isDisabled)) {
    return focusedDate.value
  }
  const fallback =
    cells.find((cell) => cell.isCurrentMonth && !cell.isDisabled) ??
    cells.find((cell) => !cell.isDisabled)
  return fallback?.date ?? ''
})

const popoverStyle = computed(() => ({
  '--picker-top': `${position.value?.top ?? 0}px`,
  '--picker-left': `${position.value?.left ?? 0}px`,
  maxWidth: popoverMaxWidth.value === null ? undefined : `${popoverMaxWidth.value}px`,
}))

function updatePosition() {
  const trigger = triggerRef.value
  const popover = popoverRef.value
  if (!trigger || !popover) return

  const rect = trigger.getBoundingClientRect()
  position.value = resolvePopoverPosition(
    { top: rect.top, bottom: rect.bottom, left: rect.left, width: rect.width },
    { width: popover.offsetWidth, height: popover.offsetHeight },
    { width: window.innerWidth, height: window.innerHeight },
  )
}

async function focusRovingDay() {
  await nextTick()
  popoverRef.value
    ?.querySelector<HTMLButtonElement>(`[data-date="${rovingDate.value}"]`)
    ?.focus()
}

function initialFocusDate(): string {
  if (isRange.value) {
    const start = isIsoDate(props.modelValue) ? props.modelValue : rangeAnchor.value
    return clampIsoToRange(start, effectiveMin.value, props.max)
  }
  return isIsoDate(props.modelValue)
    ? props.modelValue
    : clampIsoToRange(todayIso.value, props.min, props.max)
}

async function open() {
  if (!canOpen.value || isOpen.value) return

  todayIso.value = formatDateOnly(new Date())
  const initialFocus = initialFocusDate()
  focusedDate.value = initialFocus
  visibleMonth.value = isRange.value
    ? toMonth(initialFocus)
    : resolveInitialMonth(props.modelValue, props.min, props.max, todayIso.value)
  pendingDate.value =
    isRange.value && isIsoDate(props.modelValue) && !isDateDisabled(props.modelValue, effectiveMin.value, props.max)
      ? props.modelValue
      : ''
  hoveredDate.value = ''
  isFocusInGrid.value = false
  position.value = null
  popoverMaxWidth.value = maxPopoverWidth(window.innerWidth)
  isOpen.value = true

  await nextTick()
  updatePosition()
  await focusRovingDay()
}

/** Closing also discards a staged range. */
function close(options: { restoreFocus?: boolean } = {}) {
  if (!isOpen.value) return
  isOpen.value = false
  pendingDate.value = ''
  hoveredDate.value = ''
  isFocusInGrid.value = false
  if (options.restoreFocus) {
    triggerRef.value?.focus()
  }
}

function toggle() {
  if (isOpen.value) {
    close()
    return
  }
  void open()
}

/** The only place a value leaves this component. */
function commit(iso: string) {
  emit('update:modelValue', iso)
  close({ restoreFocus: true })
}

function clearDate() {
  commit('')
  triggerRef.value?.focus()
}

function selectDate(iso: string) {
  if (isDateDisabled(iso, effectiveMin.value, props.max)) return
  if (isRange.value) {
    pendingDate.value = iso
    focusedDate.value = iso
    return
  }
  commit(iso)
}

function confirmRange() {
  if (!canConfirm.value) return
  commit(pendingDate.value)
}

/** Never selects, so it cannot slip a value past the confirm step in range mode. */
function goToToday() {
  if (!canGoToToday.value) return
  visibleMonth.value = toMonth(todayIso.value)
  focusedDate.value = todayIso.value
  void focusRovingDay()
}

function navigateToMonth(target: DatePickerMonth) {
  // Keep focus on the control and only move the grid's tab stop, never the selection.
  focusedDate.value = resolveMonthFocus(focusedDate.value, target, effectiveMin.value, props.max)
  visibleMonth.value = toMonth(focusedDate.value)
}

function changeMonthPart(key: keyof DatePickerMonth, event: Event) {
  const select = event.target as HTMLSelectElement
  navigateToMonth({ ...visibleMonth.value, [key]: Number(select.value) })
}

function shiftMonth(delta: number) {
  navigateToMonth(toMonth(addMonthsIso(visibleMonthStart.value, delta)))
}

function moveFocusTo(iso: string) {
  if (isDateDisabled(iso, effectiveMin.value, props.max)) return
  focusedDate.value = iso
  visibleMonth.value = toMonth(iso)
  void focusRovingDay()
}

const gridKeyMoves: Record<string, (iso: string) => string> = {
  ArrowLeft: (iso) => addDaysIso(iso, -1),
  ArrowRight: (iso) => addDaysIso(iso, 1),
  ArrowUp: (iso) => addDaysIso(iso, -DAYS_PER_WEEK),
  ArrowDown: (iso) => addDaysIso(iso, DAYS_PER_WEEK),
  Home: startOfWeekIso,
  End: endOfWeekIso,
  PageUp: (iso) => addMonthsIso(iso, -1),
  PageDown: (iso) => addMonthsIso(iso, 1),
}

function handleGridKeydown(event: KeyboardEvent) {
  const move = gridKeyMoves[event.key]
  if (!move) return
  event.preventDefault()
  moveFocusTo(move(focusedDate.value))
}

function handleDayFocus(iso: string) {
  focusedDate.value = iso
  isFocusInGrid.value = true
}

// Day-to-day moves fire focusout too; clearing then would make the span blink on every arrow.
function handleGridFocusOut(event: FocusEvent) {
  const grid = event.currentTarget
  const next = event.relatedTarget
  if (grid instanceof Node && next instanceof Node && grid.contains(next)) return
  isFocusInGrid.value = false
}

function handlePointerDownOutside(event: PointerEvent) {
  const target = event.target
  if (!(target instanceof Node)) return
  if (triggerRef.value?.contains(target) || popoverRef.value?.contains(target)) return

  const dialog = triggerRef.value?.closest('[role="dialog"]')
  if (dialog && target === dialog.parentElement) {
    emit('backdrop-dismiss')
  }
  close()
}

function stopListening() {
  document.removeEventListener('pointerdown', handlePointerDownOutside, true)
  window.removeEventListener('resize', updatePosition)
  window.removeEventListener('scroll', updatePosition, true)
}

watch(isOpen, (open) => {
  if (open) {
    // Range mode consumes the whole click on its backdrop. Dismissing it on pointerdown
    // would expose the underlying save button before the tap finishes.
    if (!isRange.value) {
      document.addEventListener('pointerdown', handlePointerDownOutside, true)
    }
    window.addEventListener('resize', updatePosition)
    // Capture, because the field may live inside a scrolling modal body rather than the page.
    window.addEventListener('scroll', updatePosition, true)
    return
  }
  stopListening()
})

watch(
  () => [props.disabled, props.readonly] as const,
  () => {
    if (!canOpen.value) {
      close()
    }
  },
)

// An anchor that moves under an open popover must not leave a staged day behind it.
watch(effectiveMin, () => {
  if (pendingDate.value !== '' && isDateDisabled(pendingDate.value, effectiveMin.value, props.max)) {
    pendingDate.value = ''
  }
})

useModalFocus(popoverRef, { manageFocus: false })
useEscapeKey(isOpen, () => close({ restoreFocus: true }))

onBeforeUnmount(stopListening)
</script>

<template>
  <div :class="canClear ? 'date-picker-row' : 'contents'">
    <button
      ref="triggerRef"
      type="button"
      class="date-picker-field form-control"
      :class="{
        'date-picker-field--readonly': readonly,
        'date-picker-field--empty': !hasValue,
        'date-picker-field--range-open': isOpen && isRange,
      }"
      :disabled="disabled"
      :aria-label="ariaLabel"
      :aria-invalid="invalid ? 'true' : undefined"
      :aria-readonly="readonly ? 'true' : undefined"
      :aria-haspopup="canOpen ? 'dialog' : undefined"
      :aria-expanded="canOpen ? isOpen : undefined"
      :title="readonly ? t('common.datePicker.locked') : undefined"
      @click="toggle"
      v-bind="$attrs"
    >
      <span class="date-picker-field__value">{{ hasValue ? displayValue : placeholderText }}</span>
      <!-- The only signal that survives every theme, so the lock stays on a narrow row. -->
      <Lock v-if="readonly" class="date-picker-field__icon date-picker-field__icon--lock" aria-hidden="true" />
      <Calendar v-else class="date-picker-field__icon date-picker-field__icon--calendar" aria-hidden="true" />
    </button>
    <button
      v-if="canClear"
      type="button"
      class="date-picker-clear"
      :aria-label="clearLabel"
      :title="clearLabel"
      @click="clearDate"
    >
      <X class="h-4 w-4" aria-hidden="true" />
    </button>
  </div>

  <Teleport to="body">
    <div
      v-if="isOpen && isRange"
      class="date-picker-range-backdrop"
      aria-hidden="true"
      @click="close({ restoreFocus: true })"
    />
    <div
      v-if="isOpen"
      ref="popoverRef"
      class="date-picker-popover"
      :class="{ 'date-picker-popover--placed': position !== null, 'date-picker-popover--range': isRange }"
      :style="popoverStyle"
      role="dialog"
      :aria-modal="isRange || undefined"
      tabindex="-1"
      :aria-label="dialogLabel"
    >
      <div class="date-picker-popover__header">
        <div class="date-picker-popover__controls">
          <button
            type="button"
            class="date-picker-popover__nav"
            :aria-label="t('common.calendar.previousMonth')"
            :disabled="!canGoPrevious"
            @click="shiftMonth(-1)"
          >
            <ChevronLeft class="h-5 w-5" aria-hidden="true" />
          </button>
          <span class="sr-only" aria-live="polite">{{ monthLabel }}</span>
          <div v-for="control in monthControls" :key="control.key" class="date-picker-popover__control">
            <select
              class="date-picker-popover__select"
              :aria-label="control.label"
              :value="visibleMonth[control.key]"
              @change="changeMonthPart(control.key, $event)"
            >
              <option
                v-for="option in control.options"
                :key="option.value"
                :value="option.value"
                :disabled="option.disabled"
              >{{ option.label }}</option>
            </select>
            <ChevronDown class="date-picker-popover__chevron" aria-hidden="true" />
          </div>
          <button
            type="button"
            class="date-picker-popover__nav"
            :aria-label="t('common.calendar.nextMonth')"
            :disabled="!canGoNext"
            @click="shiftMonth(1)"
          >
            <ChevronRight class="h-5 w-5" aria-hidden="true" />
          </button>
        </div>
        <button
          type="button"
          class="date-picker-popover__today"
          :aria-label="t('common.datePicker.goToToday')"
          :disabled="!canGoToToday"
          @click="goToToday"
        >
          {{ t('common.datePicker.today') }}
        </button>
      </div>

      <div
        class="date-picker-popover__grid"
        role="grid"
        :aria-label="monthLabel"
        @keydown="handleGridKeydown"
        @focusout="handleGridFocusOut"
        @mouseleave="hoveredDate = ''"
      >
        <div class="date-picker-popover__row" role="row">
          <span
            v-for="(label, index) in weekdayLabels"
            :key="index"
            role="columnheader"
            class="date-picker-popover__weekday"
            :class="{
              'date-picker-popover__weekday--sunday': index === 0,
              'date-picker-popover__weekday--saturday': index === 6,
            }"
          >{{ label }}</span>
        </div>
        <div v-for="(week, weekIndex) in weeks" :key="weekIndex" class="date-picker-popover__row" role="row">
          <!-- A disabled button still fires mouseenter; hovering a day before the anchor must not
               preview a span running backwards. -->
          <button
            v-for="cell in week"
            :key="cell.date"
            type="button"
            role="gridcell"
            class="date-picker-day"
            :class="[
              {
                'date-picker-day--outside': !cell.isCurrentMonth,
                'date-picker-day--today': cell.isToday,
                'date-picker-day--selected': cell.isSelected && !isRange,
              },
              cell.rangeClass,
            ]"
            :data-date="cell.date"
            :disabled="cell.isDisabled"
            :tabindex="cell.date === rovingDate ? 0 : -1"
            :aria-selected="cell.isSelected"
            :aria-current="cell.isToday ? 'date' : undefined"
            :aria-label="cell.label"
            @click="selectDate(cell.date)"
            @focus="handleDayFocus(cell.date)"
            @mouseenter="hoveredDate = cell.isDisabled ? '' : cell.date"
          >{{ cell.day }}</button>
        </div>
      </div>

      <div v-if="isRange" class="date-picker-popover__footer">
        <div class="date-picker-popover__summary">
          <span class="date-picker-popover__summary-leg">
            <span class="date-picker-popover__summary-label">{{ t('common.datePicker.rangeStart') }}</span>
            <span class="date-picker-popover__summary-value">{{ anchorLabel }}</span>
          </span>
          <span class="date-picker-popover__summary-arrow" aria-hidden="true">→</span>
          <span class="date-picker-popover__summary-leg">
            <span class="date-picker-popover__summary-label">{{ t('common.datePicker.rangeEnd') }}</span>
            <span
              class="date-picker-popover__summary-value"
              :class="{ 'date-picker-popover__summary-value--empty': !pendingRange }"
            >{{ pendingRange ? pendingRange.end : '—' }}</span>
          </span>
        </div>
        <p
          class="date-picker-popover__duration"
          :class="{ 'date-picker-popover__duration--hint': !pendingRange }"
          aria-live="polite"
        >{{
          pendingRange
            ? t('common.datePicker.rangeDuration', { count: pendingRange.days }, pendingRange.days)
            : t('common.datePicker.rangeHint')
        }}</p>
        <div class="date-picker-popover__actions">
          <button
            type="button"
            class="date-picker-popover__action"
            @click="close({ restoreFocus: true })"
          >
            {{ t('common.datePicker.cancel') }}
          </button>
          <button
            type="button"
            class="date-picker-popover__action date-picker-popover__action--primary"
            :disabled="!canConfirm"
            @click="confirmRange"
          >
            {{ t('common.datePicker.applyRange') }}
          </button>
        </div>
      </div>
    </div>
  </Teleport>
</template>

<style scoped>
.date-picker-row {
  display: flex;
  gap: 0.375rem;
}

.date-picker-clear {
  display: grid;
  place-items: center;
  flex: 0 0 2.75rem;
  min-height: 2.75rem;
  border-radius: 0.5rem;
  background-color: var(--dp-bg-tertiary);
  color: var(--dp-text-secondary);
  cursor: pointer;
}

.date-picker-clear:hover {
  background-color: var(--dp-bg-hover);
  color: var(--dp-text-primary);
}

.date-picker-clear:focus-visible {
  outline: 2px solid var(--dp-accent);
  outline-offset: 1px;
}

.date-picker-field {
  display: flex;
  width: 100%;
  align-items: center;
  justify-content: space-between;
  gap: 0.5rem;
  text-align: left;
  cursor: pointer;
  /* The icon reacts to this field's width, not the window's. Safe because the field takes its
     width from its parent, never from its text. */
  container-type: inline-size;
}

.date-picker-field:disabled {
  cursor: not-allowed;
}

/* Keeps an editable field's box so its row stays aligned. Background alone cannot show the state:
   --dp-bg-tertiary and --dp-bg-input are the same colour in the dark theme. */
.date-picker-field--readonly {
  background-color: var(--dp-bg-tertiary);
  border-style: dashed;
  border-color: var(--dp-border-secondary);
  color: var(--dp-text-muted);
  cursor: default;
}

/* Cancels the .form-control focus ring and transparent border so the field looks unpressable. */
.date-picker-field--readonly:hover,
.date-picker-field--readonly:focus,
.date-picker-field--readonly:active {
  border-color: var(--dp-border-secondary);
  background-color: var(--dp-bg-tertiary);
  box-shadow: none;
  outline: none;
}

/* Keyboard focus must stay visible; muted, not accent, because the field cannot be pressed. */
.date-picker-field--readonly:focus-visible {
  outline: 2px solid var(--dp-text-muted);
  outline-offset: 1px;
}

.date-picker-field--empty .date-picker-field__value {
  color: var(--dp-text-muted);
}

.date-picker-field__value {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.date-picker-field--readonly .date-picker-field__value {
  color: var(--dp-text-muted);
}

.date-picker-field__icon {
  width: 1rem;
  height: 1rem;
  flex-shrink: 0;
  color: var(--dp-text-muted);
}

.date-picker-field__icon--lock {
  width: 0.875rem;
  height: 0.875rem;
}

/* Below this width the icon would cut off the date, and the whole field is clickable anyway. The
   lock stays: it tells the user the field is locked. */
@container (max-width: 9rem) {
  .date-picker-field__icon--calendar {
    display: none;
  }
}

.date-picker-range-backdrop {
  position: fixed;
  inset: 0;
  z-index: 9998;
  touch-action: none;
}

.date-picker-popover {
  position: fixed;
  z-index: 9999;
  top: var(--picker-top);
  left: var(--picker-left);
  width: 18rem;
  max-height: calc(100dvh - 1rem);
  overflow: auto;
  padding: 0.5rem;
  border: 1px solid var(--dp-border-primary);
  border-radius: 0.75rem;
  background-color: var(--dp-bg-card);
  box-shadow: var(--dp-shadow-dropdown);
  /* Hidden until measured, so the first paint never lands at the top-left corner. */
  opacity: 0;
}

@media (max-width: 639px) {
  .date-picker-range-backdrop {
    background: var(--dp-overlay-scrim);
    backdrop-filter: blur(2px);
  }

  .date-picker-popover--range {
    top: 50%;
    left: 50%;
    transform: translate(-50%, -50%);
    width: min(calc(100vw - 2rem), 21.625rem);
    padding: 0.75rem;
    border-radius: 1.125rem;
  }
}

.date-picker-popover--placed {
  opacity: 1;
}

/* Global on purpose: `:global(.dark) .date-picker-popover` compiles to a bare
   `.dark { box-shadow }`, which paints the shadow on <html>. */
:global(.dark .date-picker-popover) {
  box-shadow: var(--dp-shadow-dropdown-dark);
}

.date-picker-popover__header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 0.375rem;
  padding-bottom: 0.375rem;
}

.date-picker-popover__controls {
  display: flex;
  min-width: 0;
  align-items: center;
}

.date-picker-popover__control {
  position: relative;
  min-width: 0;
}

.date-picker-popover__select {
  appearance: none;
  height: 2.5rem;
  width: 100%;
  padding: 0 0.9375rem 0 0.125rem;
  border-radius: 0.5rem;
  background-color: transparent;
  color: var(--dp-text-primary);
  font-size: 1rem;
  font-weight: 700;
  text-align: center;
  cursor: pointer;
}

.date-picker-popover__select option {
  background-color: var(--dp-bg-card);
}

.date-picker-popover__chevron {
  position: absolute;
  top: 50%;
  right: 0.0625rem;
  transform: translateY(-50%);
  width: 0.8125rem;
  height: 0.8125rem;
  color: var(--dp-text-secondary);
  pointer-events: none;
}

.date-picker-popover__nav {
  display: flex;
  height: 2.5rem;
  width: 2.5rem;
  flex-shrink: 0;
  align-items: center;
  justify-content: center;
  border-radius: 9999px;
  color: var(--dp-text-secondary);
  cursor: pointer;
  transition: background-color 0.15s ease;
}

.date-picker-popover__select:hover,
.date-picker-popover__nav:hover:not(:disabled) {
  background-color: var(--dp-bg-hover);
}

.date-picker-popover__nav:disabled {
  opacity: 0.35;
  cursor: not-allowed;
}

.date-picker-popover__today {
  display: inline-flex;
  min-height: 2.25rem;
  align-items: center;
  min-width: 2.75rem;
  justify-content: center;
  flex-shrink: 0;
  border-radius: 0.5rem;
  padding: 0 0.4375rem;
  background-color: var(--dp-accent-bg);
  font-size: 0.8125rem;
  font-weight: 700;
  white-space: nowrap;
  color: var(--dp-text-primary);
  cursor: pointer;
  transition: background-color 0.15s ease;
}

.date-picker-popover__today:hover:not(:disabled) {
  background-color: var(--dp-accent-bg-hover);
}

.date-picker-popover__today:disabled {
  opacity: 0.4;
  cursor: not-allowed;
}

.date-picker-popover__select:focus-visible,
.date-picker-popover__nav:focus-visible,
.date-picker-popover__today:focus-visible {
  outline: 2px solid var(--dp-accent);
  outline-offset: 1px;
}

.date-picker-popover__row {
  display: grid;
  grid-template-columns: repeat(7, minmax(0, 1fr));
}

.date-picker-popover__weekday {
  padding-bottom: 0.25rem;
  text-align: center;
  font-size: 0.6875rem;
  font-weight: 600;
  color: var(--dp-text-muted);
}

.date-picker-popover__weekday--sunday {
  color: var(--dp-sunday);
}

.date-picker-popover__weekday--saturday {
  color: var(--dp-saturday);
}

.date-picker-day {
  display: flex;
  aspect-ratio: 1;
  align-items: center;
  justify-content: center;
  border-radius: 0.5rem;
  border: 1px solid transparent;
  font-size: 0.8125rem;
  color: var(--dp-text-primary);
  cursor: pointer;
  transition: background-color 0.15s ease;
}

.date-picker-day:hover:not(:disabled) {
  background-color: var(--dp-bg-hover);
}

.date-picker-day:focus-visible {
  outline: 2px solid var(--dp-accent);
  outline-offset: -2px;
}

.date-picker-day--outside {
  color: var(--dp-text-muted);
}

.date-picker-day:disabled {
  opacity: 0.3;
  cursor: not-allowed;
}

.date-picker-day--today {
  border-color: var(--dp-accent-border);
  font-weight: 700;
}

.date-picker-day--selected,
.date-picker-day--selected.date-picker-day--outside {
  border-color: var(--dp-accent);
  background-color: var(--dp-accent);
  color: var(--dp-text-on-dark);
  font-weight: 700;
}

.date-picker-day--selected:hover:not(:disabled) {
  background-color: var(--dp-accent-hover);
}

.date-picker-day--range-middle,
.date-picker-day--range-middle.date-picker-day--outside {
  border-radius: 0;
  background-color: var(--dp-accent-bg);
  color: var(--dp-text-primary);
}

.date-picker-day--range-middle:hover:not(:disabled) {
  background-color: var(--dp-accent-bg-hover);
}

.date-picker-day--range-start,
.date-picker-day--range-end,
.date-picker-day--range-single,
.date-picker-day--range-start.date-picker-day--outside,
.date-picker-day--range-end.date-picker-day--outside,
.date-picker-day--range-single.date-picker-day--outside {
  border-color: var(--dp-accent);
  background-color: var(--dp-accent);
  color: var(--dp-text-on-dark);
  font-weight: 700;
}

.date-picker-day--range-start {
  border-radius: 0.5rem 0 0 0.5rem;
}

.date-picker-day--range-end {
  border-radius: 0 0.5rem 0.5rem 0;
}

.date-picker-day--range-start:hover:not(:disabled),
.date-picker-day--range-end:hover:not(:disabled),
.date-picker-day--range-single:hover:not(:disabled) {
  background-color: var(--dp-accent-hover);
}

.date-picker-popover__footer {
  display: flex;
  flex-direction: column;
  gap: 0.75rem;
  margin-top: 0.5rem;
  padding-top: 0.75rem;
  border-top: 1px solid var(--dp-border-primary);
}

.date-picker-popover__summary {
  display: flex;
  align-items: center;
  gap: 0.375rem;
  padding: 0 0.125rem;
}

.date-picker-popover__summary-leg {
  display: flex;
  min-width: 0;
  flex: 1;
  flex-direction: column;
  gap: 0.125rem;
}

.date-picker-popover__summary-label {
  font-size: 0.6875rem;
  font-weight: 600;
  color: var(--dp-text-muted);
}

.date-picker-popover__summary-value {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  font-size: 0.8125rem;
  font-weight: 700;
  color: var(--dp-text-primary);
}

.date-picker-popover__summary-value--empty {
  color: var(--dp-text-muted);
}

.date-picker-popover__summary-arrow {
  flex-shrink: 0;
  color: var(--dp-text-muted);
}

.date-picker-popover__duration {
  text-align: center;
  font-size: 0.75rem;
  font-weight: 700;
  color: var(--dp-accent);
}

.date-picker-popover__duration--hint {
  font-weight: 500;
  color: var(--dp-text-muted);
}

.date-picker-popover__actions {
  display: flex;
  gap: 0.375rem;
}

.date-picker-popover__action {
  flex: 1;
  min-height: 2.25rem;
  border-radius: 0.5rem;
  border: 1px solid var(--dp-border-input);
  padding: 0.4375rem 0.75rem;
  font-size: 0.8125rem;
  font-weight: 600;
  color: var(--dp-text-secondary);
  cursor: pointer;
  transition: background-color 0.15s ease;
}

.date-picker-popover__action:hover:not(:disabled) {
  background-color: var(--dp-bg-hover);
}

.date-picker-popover__action:focus-visible {
  outline: 2px solid var(--dp-accent);
  outline-offset: 1px;
}

.date-picker-popover__action--primary {
  border-color: var(--dp-accent);
  background-color: var(--dp-accent);
  color: var(--dp-text-on-dark);
}

.date-picker-popover__action--primary:hover:not(:disabled) {
  border-color: var(--dp-accent-hover);
  background-color: var(--dp-accent-hover);
}

.date-picker-popover__action:disabled {
  opacity: 0.4;
  cursor: not-allowed;
}

@media (pointer: coarse) {
  .date-picker-popover__select,
  .date-picker-popover__nav,
  .date-picker-popover__today,
  .date-picker-popover__action {
    min-height: 2.75rem;
  }

  .date-picker-popover__nav {
    width: 2.75rem;
  }
}
</style>

<style>
/* Only the owning modal's footer sits behind the range confirmation. */
@media (min-width: 640px) {
  .modal-container:has(.date-picker-field--range-open) > .modal-footer-safe {
    opacity: 0.35;
    filter: grayscale(0.45) blur(0.65px);
  }
}
</style>
