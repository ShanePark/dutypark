<script setup lang="ts">
import { computed, ref, watch, nextTick, onUnmounted } from 'vue'
import { useI18n } from 'vue-i18n'
import BaseModal from '@/components/common/BaseModal.vue'
import { useSwal } from '@/composables/useSwal'
import { teamApi } from '@/api/team'
import Pickr from '@simonwep/pickr'
import '@simonwep/pickr/dist/themes/monolith.min.css'
import CharacterCounter from '@/components/common/CharacterCounter.vue'
import InlineErrorMessage from '@/components/common/InlineErrorMessage.vue'
import { useTouchedFields } from '@/composables/useTouchedFields'
import type { DutyTypeDto } from '@/types'
import { Check, X } from '@lucide/vue'
import { resolveApiErrorMessage } from '@/utils/resolveApiError'
import { useContentFilterStore } from '@/stores/contentFilter'
import {
  dutyAbbreviation,
  isValidDutyAbbreviation,
  normalizeDutyAbbreviation,
} from '@/utils/dutyAbbreviation'
import { isLightColor } from '@/utils/color'
import { dutyCalendarWeekendColor, defaultDutyTypeColor, dutyTypePalette, isDutyTypePaletteColor } from '@/utils/dutyTypePalette'

const props = defineProps<{
  isOpen: boolean
  teamId: number
  dutyType: DutyTypeDto | null
  dutyTypes: DutyTypeDto[]
  saving: boolean
}>()

const emit = defineEmits<{
  close: []
  saved: []
  'update:saving': [boolean]
}>()

const { showWarning, toastSuccess } = useSwal()
const { t, locale } = useI18n()
const contentFilterStore = useContentFilterStore()

const defaultDutyColor: string = defaultDutyTypeColor

const dutyTypeForm = ref({
  id: null as number | null,
  name: '',
  abbreviation: '',
  color: defaultDutyColor,
  isDefault: false,
})
const trimmedDutyTypeName = computed(() => dutyTypeForm.value.name.trim())
const trimmedDutyAbbreviation = computed(() => normalizeDutyAbbreviation(dutyTypeForm.value.abbreviation))
const isDutyAbbreviationInvalid = computed(() => !isValidDutyAbbreviation(trimmedDutyAbbreviation.value))
const automaticDutyAbbreviation = computed(() => dutyAbbreviation(trimmedDutyTypeName.value))
const dutyTypePreviewStyle = computed(() => ({
  backgroundColor: dutyTypeForm.value.color || 'var(--dp-duty-type-fallback)',
  color: isLightColor(dutyTypeForm.value.color) ? 'var(--dp-text-on-light)' : 'var(--dp-text-on-dark)',
}))
const weekendPreviews = computed(() => {
  const formatter = new Intl.DateTimeFormat(locale.value, { weekday: 'short' })
  return [
    { day: 'saturday' as const, label: formatter.format(new Date(2024, 0, 6)) },
    { day: 'sunday' as const, label: formatter.format(new Date(2024, 0, 7)) },
  ]
})

function dutyWeekendPreviewStyle(day: 'saturday' | 'sunday') {
  return {
    backgroundColor: dutyTypePreviewStyle.value.backgroundColor,
    color: dutyCalendarWeekendColor(dutyTypeForm.value.color, day),
  }
}

const submitting = ref(false)
const isDutyAbbreviationComposing = ref(false)
const hasDuplicateDutyTypeName = computed(() =>
  props.dutyTypes.some(
    dt => dt.name === trimmedDutyTypeName.value && dt.id !== dutyTypeForm.value.id
  )
)
const isDutyTypeNameInvalid = computed(() => !trimmedDutyTypeName.value || hasDuplicateDutyTypeName.value)
const dutyTypeFields = useTouchedFields<'name'>()
const showDutyTypeNameInvalid = computed(() => dutyTypeFields.showInvalid('name', isDutyTypeNameInvalid.value))
const saveError = ref<string | null>(null)
const isDutyTypeSaveDisabled = computed(() => props.saving || submitting.value || isDutyTypeNameInvalid.value || isDutyAbbreviationInvalid.value)

const customColorMode = ref(false)
const previewRef = ref<HTMLElement | null>(null)
let revealPicker = false
const colorPickerRef = ref<HTMLElement | null>(null)
let pickrInstance: Pickr | null = null

const hasLegacyColor = computed(() => !!props.dutyType?.color && !isDutyTypePaletteColor(props.dutyType.color))

function setFormFromProps() {
  revealPicker = false
  customColorMode.value = !!props.dutyType?.color && !isDutyTypePaletteColor(props.dutyType.color)
  if (!props.dutyType) {
      dutyTypeForm.value = {
        id: null,
        name: '',
        abbreviation: '',
        color: defaultDutyColor,
        isDefault: false,
      }
    return
  }

  dutyTypeForm.value = {
    id: props.dutyType.id,
    name: props.dutyType.name,
    abbreviation: normalizeDutyAbbreviation(props.dutyType.abbreviation),
    color: props.dutyType.color || defaultDutyColor,
    isDefault: props.dutyType.position === -1,
  }
}

function handleDutyAbbreviationInput(event: Event) {
  if (isDutyAbbreviationComposing.value || (event as InputEvent).isComposing) return
  const input = event.target as HTMLInputElement
  dutyTypeForm.value.abbreviation = normalizeDutyAbbreviation(input.value)
}

function startDutyAbbreviationComposition() {
  isDutyAbbreviationComposing.value = true
}

function finishDutyAbbreviationComposition(event: CompositionEvent) {
  isDutyAbbreviationComposing.value = false
  handleDutyAbbreviationInput(event)
}

watch(
  () => props.isOpen,
  (open) => {
    if (!open) return
    setFormFromProps()
    dutyTypeFields.reset()
    saveError.value = null
  },
  { immediate: true }
)

// Sync so an edit queued in the same tick cannot clear an error set by the save that follows it.
watch(dutyTypeForm, () => { saveError.value = null }, { deep: true, flush: 'sync' })

async function selectColor(color: string, event: Event) {
  if (props.saving || submitting.value) return
  const wasCustom = customColorMode.value
  customColorMode.value = false
  if (dutyTypeForm.value.color.toLowerCase() !== color.toLowerCase()) dutyTypeForm.value.color = color
  if (wasCustom) {
    const option = (event?.currentTarget as HTMLInputElement)?.closest('label')
    await nextTick()
    option?.scrollIntoView({ block: 'nearest' })
  }
}

function selectCustomColor() {
  if (props.saving || submitting.value || customColorMode.value) return
  revealPicker = true
  customColorMode.value = true
}

function destroyPickr() {
  pickrInstance?.destroyAndRemove()
  pickrInstance = null
}

watch(
  () => props.isOpen && customColorMode.value,
  async (showCustomPicker) => {
    destroyPickr()
    if (!showCustomPicker) return
    await nextTick()
    if (!props.isOpen || !customColorMode.value || !colorPickerRef.value || pickrInstance) return
    const instance = Pickr.create({
      el: colorPickerRef.value,
      theme: 'monolith',
      default: dutyTypeForm.value.color,
      defaultRepresentation: 'HEXA',
      inline: true,
      showAlways: true,
      components: {
        preview: true,
        opacity: false,
        hue: true,
        interaction: { hex: true, rgba: false, hsla: false, hsva: false, cmyk: false, input: true, save: false },
      },
    })
    pickrInstance = instance
    // Pickr initializes its internal color to black before applying the configured default.
    instance.setColor(dutyTypeForm.value.color, true)
    let initialized = false
    instance.on('init', () => {
      initialized = true
      if (pickrInstance !== instance || !revealPicker) return
      revealPicker = false
      previewRef.value?.scrollIntoView?.({ block: 'nearest' })
    })
    instance.on('change', (color: Pickr.HSVaColor) => {
      if (!initialized || pickrInstance !== instance || !props.isOpen || !customColorMode.value || props.saving || submitting.value) return
      const selectedColor = color.toHEXA().toString()
      if (dutyTypeForm.value.color.toLowerCase() !== selectedColor.toLowerCase()) dutyTypeForm.value.color = selectedColor
    })
  },
  { immediate: true }
)

onUnmounted(destroyPickr)

function close() {
  if (props.saving || submitting.value) return
  emit('close')
}

async function saveDutyType() {
  if (props.saving || submitting.value) return
  if (!trimmedDutyTypeName.value) {
    showWarning(t('team.dutyType.warnings.nameRequired'))
    return
  }

  if (hasDuplicateDutyTypeName.value) {
    showWarning(t('team.dutyType.warnings.duplicate', { name: trimmedDutyTypeName.value }))
    return
  }

  if (isDutyAbbreviationInvalid.value) {
    showWarning(t('dutyAbbreviation.invalid'))
    return
  }

  if (contentFilterStore.isBlocked(trimmedDutyTypeName.value)
    || (trimmedDutyAbbreviation.value && contentFilterStore.isBlocked(trimmedDutyAbbreviation.value))) {
    saveError.value = t('contentFilter.blocked')
    return
  }

  saveError.value = null
  submitting.value = true
  emit('update:saving', true)
  let succeeded = false
  try {
    if (dutyTypeForm.value.isDefault) {
      await teamApi.updateDefaultDuty(
        props.teamId,
        trimmedDutyTypeName.value,
        dutyTypeForm.value.color,
        trimmedDutyAbbreviation.value
      )
    } else if (dutyTypeForm.value.id) {
      await teamApi.updateDutyType(props.teamId, {
        id: dutyTypeForm.value.id,
        name: trimmedDutyTypeName.value,
        color: dutyTypeForm.value.color,
        abbreviation: trimmedDutyAbbreviation.value || null,
      })
    } else {
      await teamApi.addDutyType(props.teamId, {
        teamId: props.teamId,
        name: trimmedDutyTypeName.value,
        color: dutyTypeForm.value.color,
        abbreviation: trimmedDutyAbbreviation.value || null,
      })
    }
    toastSuccess(t('team.dutyType.messages.saveSuccess'))
    emit('saved')
    succeeded = true
  } catch (error) {
    console.error('Failed to save duty type:', error)
    saveError.value = resolveApiErrorMessage(error, {
      fallbackKey: 'team.dutyType.messages.saveFailed',
    }, t)
  } finally {
    emit('update:saving', false)
    submitting.value = false
  }
  if (succeeded) emit('close')
}
</script>

<template>
  <BaseModal
    :is-open="isOpen"
    size="md"
    height="fit"
    @close="close"
  >
    <div class="modal-header">
      <h2>{{ dutyTypeForm.id !== null || dutyTypeForm.isDefault ? t('team.dutyType.titleEdit') : t('team.dutyType.titleAdd') }}</h2>
      <button
        @click="close"
        class="p-1.5 rounded-full hover-close-btn cursor-pointer"
        :aria-label="t('common.actions.close')"
      >
        <X class="w-5 h-5" />
      </button>
    </div>

    <div class="modal-body-form-compact space-y-3">
      <div class="grid grid-cols-[minmax(0,1fr)_minmax(0,0.8fr)] gap-x-3 gap-y-1">
        <div class="min-w-0">
          <label for="duty-type-name" class="form-label flex min-h-5 items-center justify-between gap-1 whitespace-nowrap text-xs">
            <span class="inline-flex min-w-0 items-center gap-1 whitespace-nowrap">
              {{ t('team.dutyType.fields.name') }}
              <span
                aria-hidden="true"
                class="duty-type-required-indicator h-1.5 w-1.5 shrink-0 rounded-full bg-dp-danger"
              ></span>
            </span>
            <CharacterCounter :current="dutyTypeForm.name.length" :max="10" />
          </label>
          <input
            id="duty-type-name"
            v-model="dutyTypeForm.name"
            type="text"
            maxlength="10"
            :placeholder="t('team.dutyType.placeholders.name')"
            class="form-control"
            required
            aria-required="true"
            :aria-invalid="showDutyTypeNameInvalid"
            @blur="dutyTypeFields.touch('name')"
          />
        </div>

        <div class="min-w-0">
          <label for="duty-type-abbreviation" class="form-label flex min-h-5 items-center justify-between gap-1 whitespace-nowrap text-xs">
            <span class="min-w-0 truncate">{{ t('dutyAbbreviation.label') }}</span>
            <CharacterCounter :current="dutyTypeForm.abbreviation.length" :max="3" />
          </label>
          <input
            id="duty-type-abbreviation"
            :value="dutyTypeForm.abbreviation"
            type="text"
            maxlength="3"
            pattern="[A-Za-z가-힣]{1,3}"
            autocomplete="off"
            :placeholder="automaticDutyAbbreviation || t('dutyAbbreviation.placeholder')"
            class="form-control"
            :aria-invalid="isDutyAbbreviationInvalid"
            aria-describedby="duty-type-abbreviation-help"
            @input="handleDutyAbbreviationInput"
            @compositionstart="startDutyAbbreviationComposition"
            @compositionend="finishDutyAbbreviationComposition"
          />
        </div>
        <p
          id="duty-type-abbreviation-help"
          class="col-span-2 text-xs break-keep text-balance"
          :class="isDutyAbbreviationInvalid ? 'text-dp-danger' : 'text-dp-text-secondary'"
          aria-live="polite"
        >
          <template v-if="isDutyAbbreviationInvalid">
            {{ t('dutyAbbreviation.invalid') }}
            <span class="whitespace-nowrap">{{ t('dutyAbbreviation.placeholder') }}</span>
          </template>
          <template v-else>{{ t('team.dutyType.abbreviationHint') }}</template>
        </p>
      </div>

      <fieldset class="min-w-0">
        <legend class="form-label">{{ t('team.dutyType.fields.color') }}</legend>
        <div class="grid grid-cols-2 gap-2">
          <label v-for="option in dutyTypePalette" :key="option.color" class="relative cursor-pointer">
            <input
              type="radio"
              name="duty-type-color"
              :value="option.color"
              :checked="!customColorMode && dutyTypeForm.color.toLowerCase() === option.color.toLowerCase()"
              :disabled="saving || submitting"
              :aria-label="t(`team.dutyType.palette.${option.name}`)"
              class="peer sr-only"
              @change="selectColor(option.color, $event)"
            />
            <span class="duty-color-option">
              <span
                class="h-6 w-6 shrink-0 rounded-full border border-dp-border-secondary"
                :style="{ backgroundColor: option.color }"
                aria-hidden="true"
              ></span>
              <span class="min-w-0 truncate">{{ t(`team.dutyType.palette.${option.name}`) }}</span>
              <Check v-if="!customColorMode && dutyTypeForm.color.toLowerCase() === option.color.toLowerCase()" class="ml-auto h-3.5 w-3.5 shrink-0" aria-hidden="true" />
            </span>
          </label>
          <label class="relative cursor-pointer">
            <input
              type="radio"
              name="duty-type-color"
              value="custom"
              :checked="customColorMode"
              :disabled="saving || submitting"
              :aria-label="t('team.dutyType.palette.custom')"
              class="peer sr-only"
              @change="selectCustomColor"
            />
            <span class="duty-color-option">
              <span class="min-w-0 truncate">{{ t('team.dutyType.palette.custom') }}</span>
              <Check v-if="customColorMode" class="h-3.5 w-3.5 shrink-0" aria-hidden="true" />
              <span class="duty-color-custom-well ml-auto" aria-hidden="true">
                <span :style="{ backgroundColor: dutyTypeForm.color }"></span>
              </span>
            </span>
          </label>
        </div>
        <div v-if="hasLegacyColor" class="mt-2 flex items-center gap-2 text-xs text-dp-text-secondary">
          <span class="h-5 w-5 shrink-0 rounded border border-dp-border-primary" :style="{ backgroundColor: dutyType?.color || undefined }" aria-hidden="true"></span>
          {{ t('team.dutyType.palette.currentColor') }}
        </div>
      </fieldset>

      <div v-if="customColorMode" class="color-picker-wrapper items-center" :inert="saving || submitting" :aria-disabled="saving || submitting">
        <div ref="colorPickerRef" class="color-picker color-picker--compact"></div>
      </div>

      <div ref="previewRef" class="flex scroll-mb-3 items-center gap-3">
        <label class="form-label shrink-0">
          {{ t('team.dutyType.fields.preview') }}
        </label>
        <div class="flex min-w-0 flex-wrap items-center gap-2">
          <span
            class="duty-type-preview max-w-full truncate px-2.5 py-0.5 rounded-md font-semibold text-sm"
            :style="dutyTypePreviewStyle"
          >
            {{ dutyTypeForm.name || t('team.dutyType.placeholders.preview') }}
          </span>
          <span
            v-for="preview in weekendPreviews"
            :key="preview.day"
            class="duty-weekend-preview px-2.5 py-0.5 rounded-md font-semibold text-sm"
            :style="dutyWeekendPreviewStyle(preview.day)"
          >
            {{ preview.label }}
          </span>
        </div>
      </div>
    </div>

    <InlineErrorMessage :message="saveError" />

    <div class="modal-actions-compact modal-actions-end modal-footer-safe">
      <button
        type="button"
        @click="close"
        :disabled="saving || submitting"
        class="m-btn m-btn-outline flex-1 sm:flex-none px-4 py-2 rounded-lg font-medium hover-interactive cursor-pointer bg-dp-bg-tertiary text-dp-text-secondary disabled:opacity-50 disabled:cursor-not-allowed"
      >
        <span>{{ t('common.actions.cancel') }}</span>
      </button>
      <button
        type="button"
        @click="saveDutyType"
        :disabled="isDutyTypeSaveDisabled"
        class="m-btn m-btn-primary flex-1 sm:flex-none px-4 py-2 bg-dp-success text-dp-text-on-dark rounded-lg font-medium hover:bg-dp-success-hover transition disabled:opacity-50 disabled:cursor-not-allowed cursor-pointer"
      >
        <span>{{ dutyTypeForm.id !== null || dutyTypeForm.isDefault ? t('common.actions.save') : t('common.actions.add') }}</span>
      </button>
    </div>
  </BaseModal>
</template>


<style scoped>
.duty-color-option {
  display: flex;
  align-items: center;
  gap: 0.5rem;
  min-height: 44px;
  padding: 0 0.625rem;
  border: 1px solid var(--dp-border-secondary);
  border-radius: 0.375rem;
  background-color: var(--dp-bg-input);
  color: var(--dp-text-primary);
  font-size: 0.875rem;
  font-weight: 500;
  transition: border-color 150ms, background-color 150ms;
}

.peer:checked + .duty-color-option {
  border-color: var(--dp-text-primary);
  box-shadow: inset 0 0 0 1px var(--dp-text-primary);
}

.peer:focus-visible + .duty-color-option {
  outline: 2px solid var(--dp-accent);
  outline-offset: 2px;
}

.peer:disabled + .duty-color-option {
  cursor: not-allowed;
  opacity: 0.5;
}

@media (hover: hover) {
  .peer:not(:disabled) + .duty-color-option:hover {
    background-color: var(--dp-bg-hover);
  }
}

.duty-color-custom-well {
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  width: 28px;
  height: 28px;
  border-radius: 50%;
  background: conic-gradient(#f87171, #fbbf24, #a3e635, #34d399, #22d3ee, #818cf8, #e879f9, #f87171);
}

.duty-color-custom-well > span {
  width: 22px;
  height: 22px;
  border: 2px solid var(--dp-bg-input);
  border-radius: 50%;
}
</style>
