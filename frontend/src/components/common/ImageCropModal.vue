<script setup lang="ts">
import { ref, watch, computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { X, ZoomIn, ZoomOut, Upload, ImagePlus, RotateCcw } from '@lucide/vue'
import { Cropper, CircleStencil } from 'vue-advanced-cropper'
import 'vue-advanced-cropper/dist/style.css'
import { attachmentValidation, validateFile } from '@/api/attachment'
import BaseModal from '@/components/common/BaseModal.vue'
import { useSwal } from '@/composables/useSwal'
import {
  createCropSnapshot,
  hasCropChanged,
  type CropResultLike,
  type CropSnapshot,
} from './imageCropModalState'

interface Props {
  isOpen: boolean
  initialImageSource?: string | null
  hasExistingPhoto?: boolean
}

const props = withDefaults(defineProps<Props>(), {
  initialImageSource: null,
  hasExistingPhoto: false,
})

const emit = defineEmits<{
  (e: 'close'): void
  (e: 'confirm', croppedFile: File): void
  (e: 'delete'): void
}>()

const { showError } = useSwal()
const { t } = useI18n()

const cropperRef = ref<InstanceType<typeof Cropper> | null>(null)
const fileInputRef = ref<HTMLInputElement | null>(null)
const imageSource = ref<string | null>(null)
const fileName = ref<string>('profile.png')
const zoom = ref(1)
const isProcessing = ref(false)
const isDragging = ref(false)
const hasCropChanges = ref(false)
const isCropperReady = ref(false)
const initialCropSnapshot = ref<CropSnapshot | null>(null)

const minZoom = 1
const maxZoom = 3
const zoomStep = 0.1

const hasImage = computed(() => !!imageSource.value)
const isEditingExistingPhoto = ref(false)
const hasChanges = computed(() => {
  if (!hasImage.value) return false
  if (!isEditingExistingPhoto.value) return true

  return hasCropChanges.value || Math.abs(zoom.value - minZoom) > 0.0001
})

watch(
  () => props.isOpen,
  (open) => {
    if (open) {
      zoom.value = 1
      isProcessing.value = false
      hasCropChanges.value = false
      isCropperReady.value = false
      initialCropSnapshot.value = null
      imageSource.value = props.initialImageSource || null
      isEditingExistingPhoto.value = !!props.initialImageSource
    } else {
      imageSource.value = null
      fileName.value = 'profile.png'
      isEditingExistingPhoto.value = false
      hasCropChanges.value = false
      isCropperReady.value = false
      initialCropSnapshot.value = null
    }
  }
)

function triggerFileInput() {
  fileInputRef.value?.click()
}

function onFileSelect(event: Event) {
  const input = event.target as HTMLInputElement
  const files = Array.from(input.files || [])
  if (files.length > 0 && files[0]) {
    processFile(files[0])
  }
  input.value = ''
}

function processFile(file: File) {
  const validation = validateFile(file)
  if (!validation.valid) {
    showError(validation.message || t('imageCropModal.validationFailed'))
    return
  }

  if (!file.type.startsWith('image/')) {
    showError(t('imageCropModal.imagesOnly'))
    return
  }

  fileName.value = file.name
  const reader = new FileReader()
  reader.onload = (e) => {
    isEditingExistingPhoto.value = false
    isCropperReady.value = false
    initialCropSnapshot.value = null
    imageSource.value = e.target?.result as string
    zoom.value = 1
  }
  reader.onerror = () => {
    showError(t('imageCropModal.readFailed'))
  }
  reader.readAsDataURL(file)
}

function onDragOver(event: DragEvent) {
  event.preventDefault()
  isDragging.value = true
}

function onDragLeave() {
  isDragging.value = false
}

function onDrop(event: DragEvent) {
  event.preventDefault()
  isDragging.value = false

  const files = event.dataTransfer?.files
  if (files && files.length > 0 && files[0]) {
    processFile(files[0])
  }
}

function handleZoomIn() {
  if (zoom.value < maxZoom) {
    zoom.value = Math.min(maxZoom, zoom.value + zoomStep)
    cropperRef.value?.zoom(1 + zoomStep)
    updateCropChangeState()
  }
}

function handleZoomOut() {
  if (zoom.value > minZoom) {
    zoom.value = Math.max(minZoom, zoom.value - zoomStep)
    cropperRef.value?.zoom(1 - zoomStep)
    updateCropChangeState()
  }
}

function handleZoomChange(event: Event) {
  const target = event.target as HTMLInputElement
  const newZoom = parseFloat(target.value)
  const currentZoom = zoom.value
  if (newZoom === currentZoom) return

  const ratio = newZoom / currentZoom
  zoom.value = newZoom
  cropperRef.value?.zoom(ratio)
  updateCropChangeState()
}

function updateCropChangeState(result?: CropResultLike) {
  if (!isCropperReady.value || !isEditingExistingPhoto.value) return

  const currentResult = result || (cropperRef.value?.getResult() as CropResultLike | undefined)
  if (!currentResult) return

  hasCropChanges.value = hasCropChanged(initialCropSnapshot.value, currentResult)
}

function onCropperReady() {
  const result = cropperRef.value?.getResult() as CropResultLike | undefined
  if (!result) return

  isCropperReady.value = true
  if (isEditingExistingPhoto.value && !initialCropSnapshot.value) {
    initialCropSnapshot.value = createCropSnapshot(result)
    hasCropChanges.value = false
  }
}

function onCropperChange(result: CropResultLike) {
  updateCropChangeState(result)
}

function handleConfirm() {
  if (isProcessing.value || !hasImage.value || !hasChanges.value) return

  const result = cropperRef.value?.getResult()
  if (!result?.canvas) {
    showError(t('imageCropModal.cropFailed'))
    return
  }

  isProcessing.value = true

  result.canvas.toBlob(
    (blob) => {
      if (!blob) {
        isProcessing.value = false
        showError(t('imageCropModal.cropFailed'))
        return
      }

      const name = fileName.value.replace(/\.[^.]+$/, '.jpg')
      const file = new File([blob], name, {
        type: 'image/jpeg',
      })
      emit('confirm', file)
      isProcessing.value = false
    },
    'image/jpeg',
    0.9
  )
}

function handleClose() {
  if (!isProcessing.value) {
    emit('close')
  }
}

function handleDelete() {
  if (!isProcessing.value) {
    emit('delete')
  }
}

function changeImage() {
  triggerFileInput()
}

const zoomPercent = computed(() => Math.round(zoom.value * 100))

function maxSizeDefault({ imageSize }: { imageSize: { width: number; height: number } }) {
  const size = Math.min(imageSize.width, imageSize.height)
  return {
    width: size,
    height: size,
  }
}
</script>

<template>
  <BaseModal
    :is-open="isOpen"
    size="xl"
    height="default"
    panel-class="crop-modal"
    backdrop-event="mousedown"
    @close="handleClose"
  >
        <div class="modal-header">
          <h2>{{ t('imageCropModal.title') }}</h2>
          <button
            :aria-label="t('common.actions.close')"
            @click="handleClose"
            class="p-2 rounded-full hover-close-btn cursor-pointer"
            :disabled="isProcessing"
          >
            <X class="w-6 h-6 text-dp-text-primary" />
          </button>
        </div>

        <div class="flex-1 overflow-hidden p-4 flex flex-col gap-4">
          <button
            v-if="!hasImage"
            type="button"
            class="upload-area"
            :class="{ 'upload-area-dragging': isDragging }"
            @click="triggerFileInput"
            @dragover="onDragOver"
            @dragleave="onDragLeave"
            @drop="onDrop"
          >
            <span class="upload-content">
              <ImagePlus class="w-12 h-12 mb-3" />
              <span class="upload-title">{{ t('imageCropModal.uploadTitle') }}</span>
              <span class="upload-hint">{{ t('imageCropModal.uploadHint') }}</span>
              <span class="upload-size">{{ t('imageCropModal.maxSize', { size: attachmentValidation.maxFileSizeLabel }) }}</span>
            </span>
          </button>

          <template v-else>
            <div
              class="cropper-wrapper"
              :class="{ 'cropper-wrapper-dragging': isDragging }"
              @dragover="onDragOver"
              @dragleave="onDragLeave"
              @drop="onDrop"
            >
              <Cropper
                ref="cropperRef"
                :src="imageSource!"
                :stencil-component="CircleStencil"
                :stencil-props="{
                  aspectRatio: 1,
                }"
                :resize-image="{
                  adjustStencil: false,
                }"
                :default-size="isEditingExistingPhoto ? maxSizeDefault : undefined"
                class="cropper"
                @ready="onCropperReady"
                @change="onCropperChange"
              />
              <Transition name="fade">
                <div v-if="isDragging" class="drag-overlay">
                  <ImagePlus class="w-12 h-12" />
                  <span>{{ t('imageCropModal.changeImageDuringDrag') }}</span>
                </div>
              </Transition>
            </div>

            <div class="zoom-controls">
              <button
                type="button"
                :aria-label="t('imageViewer.zoomOutAria')"
                @click="handleZoomOut"
                class="zoom-btn"
                :disabled="zoom <= minZoom || isProcessing"
              >
                <ZoomOut class="w-5 h-5" />
              </button>
              <div class="zoom-slider-wrapper">
                <input
                  type="range"
                  :aria-label="t('imageCropModal.zoom')"
                  :aria-valuetext="zoomPercent + '%'"
                  :min="minZoom"
                  :max="maxZoom"
                  :step="zoomStep"
                  :value="zoom"
                  @input="handleZoomChange"
                  class="zoom-slider"
                  :disabled="isProcessing"
                />
                <span class="zoom-label">{{ zoomPercent }}%</span>
              </div>
              <button
                type="button"
                :aria-label="t('imageViewer.zoomInAria')"
                @click="handleZoomIn"
                class="zoom-btn"
                :disabled="zoom >= maxZoom || isProcessing"
              >
                <ZoomIn class="w-5 h-5" />
              </button>
            </div>

            <button
              type="button"
              @click="changeImage"
              class="change-image-btn"
              :disabled="isProcessing"
            >
              <Upload class="w-4 h-4" />
              <span>{{ t('imageCropModal.chooseAnother') }}</span>
            </button>
          </template>
        </div>

        <div class="modal-actions modal-actions-end modal-footer-safe flex-shrink-0">
          <button
            type="button"
            @click="handleClose"
            class="btn-cancel"
            :disabled="isProcessing"
          >
            {{ t('common.actions.close') }}
          </button>
          <button
            v-if="hasExistingPhoto"
            type="button"
            @click="handleDelete"
            class="btn-default-image"
            :disabled="isProcessing"
          >
            <RotateCcw class="w-4 h-4" />
            {{ t('profilePhoto.useDefault') }}
          </button>
          <button
            type="button"
            @click="handleConfirm"
            class="btn-confirm"
            :disabled="isProcessing || !hasImage || !hasChanges"
          >
            {{ isProcessing ? t('imageCropModal.saving') : t('common.actions.save') }}
          </button>
        </div>

        <input
          ref="fileInputRef"
          type="file"
          accept="image/*"
          class="hidden"
          @change="onFileSelect"
        />
  </BaseModal>
</template>

<style scoped>
.crop-modal {
  background-color: var(--dp-bg-modal);
}

.upload-area {
  width: 100%;
  height: 400px;
  border: 2px dashed var(--dp-border-primary);
  border-radius: 0.75rem;
  display: flex;
  align-items: center;
  justify-content: center;
  cursor: pointer;
  transition: all 0.2s ease;
  background-color: var(--dp-bg-tertiary);
}

.upload-area:focus-visible {
  outline: 3px solid var(--dp-accent);
  outline-offset: 3px;
}

.upload-area:hover {
  border-color: var(--dp-accent);
  background-color: var(--dp-bg-hover);
}

.upload-area-dragging {
  border-color: var(--dp-accent);
  background-color: var(--dp-bg-hover);
}

.upload-content {
  display: flex;
  flex-direction: column;
  align-items: center;
  color: var(--dp-text-muted);
}

.upload-title {
  font-size: 1rem;
  font-weight: 500;
  color: var(--dp-text-secondary);
  margin-bottom: 0.25rem;
}

.upload-hint {
  font-size: 0.875rem;
  margin-bottom: 0.5rem;
}

.upload-size {
  font-size: 0.75rem;
}

.cropper-wrapper {
  width: 100%;
  height: 400px;
  border-radius: 0.5rem;
  overflow: hidden;
  background-color: var(--dp-bg-tertiary);
  position: relative;
  transition: outline 0.15s ease;
}

.cropper-wrapper-dragging {
  outline: 3px dashed var(--dp-accent);
  outline-offset: -3px;
}

.drag-overlay {
  position: absolute;
  inset: 0;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 0.5rem;
  background-color: color-mix(in srgb, var(--dp-accent) 85%, transparent);
  color: var(--dp-text-on-dark);
  font-size: 1rem;
  font-weight: 500;
  z-index: 10;
  pointer-events: none;
}

.fade-enter-active,
.fade-leave-active {
  transition: opacity 0.15s ease;
}

.fade-enter-from,
.fade-leave-to {
  opacity: 0;
}

@media (min-width: 640px) {
  .cropper-wrapper {
    height: 450px;
  }
}

.cropper {
  width: 100%;
  height: 100%;
}

.zoom-controls {
  display: flex;
  align-items: center;
  gap: 0.75rem;
  padding: 0.5rem 0;
}

.zoom-btn {
  display: flex;
  align-items: center;
  justify-content: center;
  min-width: 44px;
  min-height: 44px;
  padding: 0.5rem;
  border-radius: 0.5rem;
  border: none;
  background-color: var(--dp-bg-tertiary);
  color: var(--dp-text-secondary);
  cursor: pointer;
  transition: all 0.15s ease;
}

.zoom-btn:hover:not(:disabled) {
  background-color: var(--dp-bg-hover);
  color: var(--dp-text-primary);
}

.zoom-btn:disabled {
  opacity: 0.5;
  cursor: not-allowed;
}

.zoom-slider-wrapper {
  flex: 1;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 0.25rem;
}

.zoom-slider {
  width: 100%;
  height: 6px;
  border-radius: 3px;
  appearance: none;
  background-color: var(--dp-bg-tertiary);
  cursor: pointer;
}

.zoom-slider::-webkit-slider-thumb {
  appearance: none;
  width: 18px;
  height: 18px;
  border-radius: 50%;
  background-color: var(--dp-accent);
  cursor: pointer;
  transition: transform 0.15s ease;
}

.zoom-slider::-webkit-slider-thumb:hover {
  transform: scale(1.1);
}

.zoom-slider::-moz-range-thumb {
  width: 18px;
  height: 18px;
  border-radius: 50%;
  background-color: var(--dp-accent);
  border: none;
  cursor: pointer;
}

.zoom-slider:disabled {
  opacity: 0.5;
  cursor: not-allowed;
}

.zoom-label {
  font-size: 0.75rem;
  color: var(--dp-text-muted);
}

.change-image-btn {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 0.5rem;
  width: 100%;
  padding: 0.75rem;
  font-size: 0.875rem;
  font-weight: 500;
  border-radius: 0.5rem;
  border: 1px solid var(--dp-border-primary);
  background-color: transparent;
  color: var(--dp-text-secondary);
  cursor: pointer;
  transition: all 0.15s ease;
}

.change-image-btn:hover:not(:disabled) {
  background-color: var(--dp-bg-hover);
  color: var(--dp-text-primary);
}

.change-image-btn:disabled {
  opacity: 0.5;
  cursor: not-allowed;
}

.btn-cancel,
.btn-default-image,
.btn-confirm {
  min-width: 80px;
  min-height: 44px;
  padding: 0.625rem 1.25rem;
  font-size: 0.875rem;
  font-weight: 500;
  border-radius: 0.5rem;
  border: none;
  cursor: pointer;
  transition: all 0.15s ease;
}

.btn-cancel {
  background-color: var(--dp-bg-tertiary);
  color: var(--dp-text-secondary);
}

.btn-cancel:hover:not(:disabled) {
  background-color: var(--dp-bg-hover);
}

.btn-default-image {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 0.375rem;
  background-color: var(--dp-bg-tertiary);
  color: var(--dp-text-secondary);
}

.btn-default-image:hover:not(:disabled) {
  background-color: var(--dp-bg-hover);
  color: var(--dp-text-primary);
}

.btn-confirm {
  background-color: var(--dp-accent);
  color: var(--dp-text-on-dark);
}

.btn-confirm:hover:not(:disabled) {
  background-color: var(--dp-accent-hover);
}

.btn-cancel:disabled,
.btn-default-image:disabled,
.btn-confirm:disabled {
  opacity: 0.5;
  cursor: not-allowed;
}

/* Match the shared modal footer sizing: full-width actions below the sm breakpoint. */
@media (max-width: 639px) {
  .btn-cancel,
  .btn-default-image,
  .btn-confirm {
    flex: 1 1 0;
    min-width: 0;
  }
}

.hidden {
  display: none;
}
</style>

<style>
/* vue-advanced-cropper overrides for dark mode */
.vue-advanced-cropper__background {
  background-color: var(--dp-bg-secondary) !important;
}

.vue-advanced-cropper__foreground {
  background-color: var(--dp-overlay-scrim) !important;
}
</style>
