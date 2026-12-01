<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import BaseModal from '@/components/common/BaseModal.vue'
import InlineErrorMessage from '@/components/common/InlineErrorMessage.vue'
import { useTouchedFields } from '@/composables/useTouchedFields'
import { useSwal } from '@/composables/useSwal'
import { teamApi } from '@/api/team'
import { validateFile } from '@/api/attachment'
import { resolveApiCodeMessage, resolveApiErrorMessage } from '@/utils/resolveApiError'
import { X, Loader2 } from '@lucide/vue'

const props = defineProps<{
  isOpen: boolean
  teamId: number
  saving: boolean
}>()

const emit = defineEmits<{
  close: []
  'update:saving': [boolean]
}>()

const { showWarning, toastSuccess } = useSwal()
const { t } = useI18n()

const batchForm = ref({
  file: null as File | null,
  year: new Date().getFullYear(),
  month: new Date().getMonth() + 1,
})
const currentYear = new Date().getFullYear()
const maxYear = currentYear + 1

const isFileMissing = computed(() => !batchForm.value.file)
const isPeriodInvalid = computed(() => {
  const year = Number(batchForm.value.year)
  const month = Number(batchForm.value.month)
  return !Number.isInteger(year) || !Number.isInteger(month) ||
    year < currentYear || year > maxYear || month < 1 || month > 12
})
const isUploadDisabled = computed(() => props.saving || isFileMissing.value || isPeriodInvalid.value)
const batchFields = useTouchedFields<'file' | 'period'>()
const showFileInvalid = computed(() => batchFields.showInvalid('file', isFileMissing.value))
const showPeriodInvalid = computed(() => batchFields.showInvalid('period', isPeriodInvalid.value))
const uploadError = ref<string | null>(null)

watch(() => props.isOpen, (open) => {
  if (!open) return
  batchForm.value = {
    file: null,
    year: new Date().getFullYear(),
    month: new Date().getMonth() + 1,
  }
  batchFields.reset()
  uploadError.value = null
})

watch(batchForm, () => { uploadError.value = null }, { deep: true, flush: 'sync' })

function close() {
  if (props.saving) return
  emit('close')
}

function handleFileChange(event: Event) {
  const target = event.target as HTMLInputElement
  if (target.files && target.files[0]) {
    batchForm.value.file = target.files[0]
  }
}

async function uploadBatch() {
  if (!batchForm.value.file) {
    showWarning(t('team.batchUpload.selectFile'))
    return
  }
  if (isPeriodInvalid.value) {
    showWarning(t('team.batchUpload.validation.period'))
    return
  }
  const validation = validateFile(batchForm.value.file)
  if (!validation.valid) {
    uploadError.value = validation.message ?? t('team.batchUpload.failed')
    return
  }

  uploadError.value = null
  emit('update:saving', true)
  try {
    const result = await teamApi.uploadDutyBatch(
      props.teamId,
      batchForm.value.file,
      batchForm.value.year,
      batchForm.value.month
    )
    if (result.data.result) {
      toastSuccess(t('team.batchUpload.success'))
      // Bypasses the saving guard in close(): the parent's saving prop is still true here.
      emit('close')
    } else {
      uploadError.value = resolveApiCodeMessage(result.data, { fallbackKey: 'team.batchUpload.failed' }, t)
    }
  } catch (error: any) {
    console.error('Failed to upload batch:', error)
    uploadError.value = resolveApiErrorMessage(error, { fallbackKey: 'team.batchUpload.failed' }, t)
  } finally {
    emit('update:saving', false)
  }
}
</script>

<template>
  <BaseModal
    :is-open="isOpen"
    size="md"
    height="fit"
    :close-on-backdrop="!saving"
    :close-on-escape="!saving"
    @close="close"
  >
    <div class="modal-header">
      <h2>{{ t('team.batchUpload.title') }}</h2>
      <button
        type="button"
        @click="close"
        :disabled="saving"
        class="p-1.5 rounded-full hover-close-btn cursor-pointer"
        :aria-label="t('common.actions.close')"
      >
        <X class="w-5 h-5" />
      </button>
    </div>

    <div class="modal-body-form">
      <div>
        <label class="form-label">
          {{ t('team.batchUpload.fileLabel') }}
        </label>
        <input
          type="file"
          accept=".xlsx"
          @change="handleFileChange"
          @blur="batchFields.touch('file')"
          class="form-control"
          :aria-invalid="showFileInvalid"
        />
      </div>

      <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
        <div>
          <label class="form-label">
            {{ t('team.batchUpload.year') }}
          </label>
          <input
            v-model.number="batchForm.year"
            type="number"
            :min="currentYear"
            :max="maxYear"
            class="form-control"
            :aria-invalid="showPeriodInvalid"
            @blur="batchFields.touch('period')"
          />
        </div>
        <div>
          <label class="form-label">
            {{ t('team.batchUpload.month') }}
          </label>
          <input
            v-model.number="batchForm.month"
            type="number"
            min="1"
            max="12"
            class="form-control"
            :aria-invalid="showPeriodInvalid"
            @blur="batchFields.touch('period')"
          />
        </div>
      </div>
    </div>

    <InlineErrorMessage :message="uploadError" />

    <div class="modal-actions modal-actions-end modal-footer-safe">
      <button
        type="button"
        @click="close"
        :disabled="saving"
        class="m-btn m-btn-outline flex-1 sm:flex-none px-4 py-2 rounded-lg font-medium hover-interactive cursor-pointer bg-dp-bg-tertiary text-dp-text-secondary disabled:opacity-50 disabled:cursor-not-allowed"
      >
        <span>{{ t('common.actions.cancel') }}</span>
      </button>
      <button
        type="button"
        @click="uploadBatch"
        :disabled="isUploadDisabled"
        class="m-btn m-btn-primary flex-1 sm:flex-none px-4 py-2 bg-dp-accent text-dp-text-on-dark rounded-lg font-medium hover:bg-dp-accent-hover transition disabled:opacity-50 disabled:cursor-not-allowed flex items-center justify-center gap-2 cursor-pointer"
      >
        <Loader2 v-if="saving" class="w-4 h-4 animate-spin" />
        <span>{{ t('common.actions.upload') }}</span>
      </button>
    </div>
  </BaseModal>
</template>
