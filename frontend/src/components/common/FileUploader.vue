<script setup lang="ts">
import { ref, shallowRef, onMounted, onUnmounted, watch, computed, nextTick } from 'vue'
import { useI18n } from 'vue-i18n'
import Uppy, { RestrictionError } from '@uppy/core'
import XHRUpload from '@uppy/xhr-upload'
import { Upload, X, FileIcon, Image, Loader2, ZoomIn } from '@lucide/vue'
import type {
  AttachmentContextType,
  NormalizedAttachment,
  CreateSessionResponse,
} from '@/types'
import {
  attachmentApi,
  attachmentValidation,
  normalizeAttachment,
  getDownloadUrl,
  formatBytes,
  getAttachmentIcon,
  validateFile,
  fetchAuthenticatedImage,
} from '@/api/attachment'
import { resolveFileUploaderErrorMessage } from './fileUploaderError'
import { shouldRetryAttachmentUpload } from './fileUploaderRetry'
import {
  extractClipboardImageFiles,
  extractDroppedFiles,
  hasDroppedFiles,
  shouldPreventClipboardDefault,
} from './fileUploaderInput'
import ImageViewer from './ImageViewer.vue'

interface Props {
  contextType: AttachmentContextType
  targetContextId?: string | null
  existingAttachments?: NormalizedAttachment[]
}

const props = withDefaults(defineProps<Props>(), {
  targetContextId: null,
  existingAttachments: () => [],
})

const emit = defineEmits<{
  (e: 'update:attachments', attachments: NormalizedAttachment[]): void
  (e: 'session-created', sessionId: string): void
  (e: 'upload-start'): void
  (e: 'upload-complete'): void
  (e: 'error', message: string): void
}>()

const { t } = useI18n()
const uploadedAttachments = ref<NormalizedAttachment[]>([...props.existingAttachments])
const uploadProgress = ref<Record<string, number>>({})
const uploadMeta = ref<Record<string, { bytesUploaded: number; bytesTotal: number; startedAt: number }>>({})
const sessionId = ref<string | null>(null)
const sessionCreationPromise = ref<Promise<string> | null>(null)
const uppy = shallowRef<Uppy | null>(null)
const fileInputRef = ref<HTMLInputElement | null>(null)
const uploaderRootRef = ref<HTMLElement | null>(null)
const isDragging = ref(false)
const ticker = ref(0)
const imageBlobUrls = ref<Record<string, string>>({})
// Attachments whose imageBlobUrls entry is the uploaded local original rather than a server thumbnail.
const localFullImageIds = new Set<string>()
const imageViewerOpen = ref(false)
const imageViewerIndex = ref(0)
const imageViewerImages = ref<Array<{ id: string; originalFilename: string; url?: string }>>([])
const highlightedAttachmentIds = ref<Set<string>>(new Set())
const attachmentItemRefs = new Map<string, Element>()
const highlightTimers = new Map<string, number>()
const dialogTarget = shallowRef<HTMLElement | null>(null)
let dialogElement: HTMLElement | null = null
let focusRequestId = 0
let tickerInterval: number | null = null

const attachmentHighlightDurationMs = 1800

const isUploading = computed(() => Object.keys(uploadMeta.value).length > 0)
const hasAttachments = computed(() => uploadedAttachments.value.length > 0)

// Prevents an emit loop. Starts from the existing IDs so that removing one of them still emits.
let lastEmittedIds = props.existingAttachments.map(a => a.id).join(',')

watch(
  () => props.existingAttachments,
  (newVal) => {
    const newIds = newVal.map(a => a.id).join(',')
    // Differs from our last emit, so the change came from outside.
    if (newIds !== lastEmittedIds) {
      uploadedAttachments.value = [...newVal]
      lastEmittedIds = newIds
      loadExistingImages()
    }
  }
)

watch(uploadedAttachments, (newVal) => {
  const currentIds = newVal.map(a => a.id).join(',')
  if (currentIds !== lastEmittedIds) {
    lastEmittedIds = currentIds
    emit('update:attachments', [...newVal])
  }
})

async function ensureSession(): Promise<string> {
  if (sessionId.value) {
    return sessionId.value
  }

  if (!sessionCreationPromise.value) {
    sessionCreationPromise.value = attachmentApi
      .createSession({
        contextType: props.contextType,
        targetContextId: props.targetContextId,
      })
      .then((response: CreateSessionResponse) => {
        sessionId.value = response.sessionId
        emit('session-created', response.sessionId)
        return response.sessionId
      })
      .finally(() => {
        sessionCreationPromise.value = null
      })
  }

  return sessionCreationPromise.value
}

function startTicker() {
  if (tickerInterval) return
  tickerInterval = window.setInterval(() => {
    ticker.value = Date.now()
  }, 500)
  ticker.value = Date.now()
}

function stopTicker() {
  if (tickerInterval) {
    clearInterval(tickerInterval)
    tickerInterval = null
  }
  ticker.value = 0
}

function addFileToUppy(file: File) {
  try {
    uppy.value?.addFile({
      name: file.name,
      type: file.type,
      data: file,
    })
  } catch (e) {
    // Uppy reports restriction errors through 'restriction-failed' before throwing them.
    if (!(e instanceof RestrictionError)) {
      console.error('Failed to add file:', e)
    }
  }
}

function addFilesToUppy(files: File[]) {
  files.forEach(addFileToUppy)
}

function prefersReducedMotion(): boolean {
  return typeof window !== 'undefined'
    && typeof window.matchMedia === 'function'
    && window.matchMedia('(prefers-reduced-motion: reduce)').matches
}

function setAttachmentItemRef(attachmentId: string, element: unknown) {
  if (element && typeof (element as { scrollIntoView?: unknown }).scrollIntoView === 'function') {
    attachmentItemRefs.set(attachmentId, element as Element)
  } else {
    attachmentItemRefs.delete(attachmentId)
  }
}

function scheduleScrollToAttachment(attachmentId: string) {
  const requestId = ++focusRequestId
  void nextTick(() => {
    // When several files are added in one drop, only the final item needs to be brought into view.
    if (requestId !== focusRequestId) return

    attachmentItemRefs.get(attachmentId)?.scrollIntoView({
      block: 'nearest',
      behavior: prefersReducedMotion() ? 'auto' : 'smooth',
    })
  })
}

function highlightAttachment(attachmentId: string) {
  const nextHighlightedIds = new Set(highlightedAttachmentIds.value)
  nextHighlightedIds.add(attachmentId)
  highlightedAttachmentIds.value = nextHighlightedIds

  const previousTimer = highlightTimers.get(attachmentId)
  if (previousTimer !== undefined) {
    clearTimeout(previousTimer)
  }

  const timer = window.setTimeout(() => {
    const remainingIds = new Set(highlightedAttachmentIds.value)
    remainingIds.delete(attachmentId)
    highlightedAttachmentIds.value = remainingIds
    highlightTimers.delete(attachmentId)
  }, attachmentHighlightDurationMs)
  highlightTimers.set(attachmentId, timer)
}

function clearAttachmentHighlights() {
  highlightTimers.forEach((timer) => clearTimeout(timer))
  highlightTimers.clear()
  highlightedAttachmentIds.value = new Set()
}

function handleDialogDragOver(event: DragEvent) {
  if (!hasDroppedFiles(event.dataTransfer)) return
  event.preventDefault()
  event.stopPropagation()
  isDragging.value = true
}

function handleDialogDragLeave(event: DragEvent) {
  const relatedTarget = event.relatedTarget
  if (dialogElement && relatedTarget instanceof Node && dialogElement.contains(relatedTarget)) {
    return
  }

  const isFileDrag = hasDroppedFiles(event.dataTransfer)
  if (!isFileDrag && !isDragging.value) return
  if (isFileDrag) {
    event.preventDefault()
    event.stopPropagation()
  }
  isDragging.value = false
}

function handleDialogDrop(event: DragEvent) {
  const isFileDrag = hasDroppedFiles(event.dataTransfer)
  if (!isFileDrag) {
    isDragging.value = false
    return
  }

  const files = extractDroppedFiles(event.dataTransfer)
  event.preventDefault()
  event.stopPropagation()
  isDragging.value = false
  if (files.length === 0) return

  addFilesToUppy(files)
}

function handleDialogPaste(event: ClipboardEvent) {
  const files = extractClipboardImageFiles(event.clipboardData)
  if (files.length === 0) return

  if (shouldPreventClipboardDefault(event.target, event.clipboardData)) {
    event.preventDefault()
    event.stopPropagation()
  }
  addFilesToUppy(files)
}

function handleWindowDragEnd() {
  isDragging.value = false
}

function handleWindowDrop() {
  isDragging.value = false
}

function attachDialogListeners() {
  const dialog = uploaderRootRef.value?.closest<HTMLElement>('[role="dialog"]')
  if (!dialog) return

  dialogElement = dialog
  dialogTarget.value = dialog
  dialogElement.classList.add('file-uploader-dialog')
  dialogElement.addEventListener('dragover', handleDialogDragOver)
  dialogElement.addEventListener('dragleave', handleDialogDragLeave)
  dialogElement.addEventListener('drop', handleDialogDrop)
  dialogElement.addEventListener('paste', handleDialogPaste)
  window.addEventListener('dragend', handleWindowDragEnd)
  window.addEventListener('drop', handleWindowDrop)
}

function detachDialogListeners() {
  if (!dialogElement) return

  dialogElement.removeEventListener('dragover', handleDialogDragOver)
  dialogElement.removeEventListener('dragleave', handleDialogDragLeave)
  dialogElement.removeEventListener('drop', handleDialogDrop)
  dialogElement.removeEventListener('paste', handleDialogPaste)
  window.removeEventListener('dragend', handleWindowDragEnd)
  window.removeEventListener('drop', handleWindowDrop)
  dialogElement.classList.remove('file-uploader-dialog')
  dialogElement = null
  dialogTarget.value = null
}

function setupUppy() {
  if (uppy.value) {
    try {
      uppy.value.cancelAll()
    } catch (e) {
      console.warn('Failed to cancel uppy:', e)
    }
  }

  const uppyInstance = new Uppy({
    restrictions: {
      maxFileSize: attachmentValidation.maxFileSizeBytes,
    },
    autoProceed: true,
  }).use(XHRUpload, {
    endpoint: '/api/attachments',
    fieldName: 'file',
    formData: true,
    bundle: false,
    withCredentials: true,
    shouldRetry: shouldRetryAttachmentUpload,
  })

  uppyInstance.on('file-added', (file) => {
    const fileData = file.data as File
    const validation = validateFile(fileData)
    if (!validation.valid) {
      uppyInstance.removeFile(file.id)
      emit('error', validation.message || t('fileUploader.validationFailed'))
      return
    }

    const fileType = fileData?.type || ''
    const tempAttachment: NormalizedAttachment = {
      id: file.id,
      name: file.name,
      originalFilename: file.name,
      contentType: fileType,
      size: fileData?.size || 0,
      isImage: fileType.startsWith('image/'),
      hasThumbnail: false,
      thumbnailUrl: null,
      downloadUrl: null,
      orderIndex: uploadedAttachments.value.length,
      createdAt: null,
      createdBy: null,
      previewUrl: fileType.startsWith('image/') ? URL.createObjectURL(fileData) : null,
    }

    const wasIdle = Object.keys(uploadMeta.value).length === 0
    uploadedAttachments.value.push(tempAttachment)
    uploadProgress.value[file.id] = 0
    uploadMeta.value[file.id] = {
      bytesUploaded: 0,
      bytesTotal: fileData?.size || 0,
      startedAt: Date.now(),
    }
    scheduleScrollToAttachment(file.id)

    if (wasIdle) {
      emit('upload-start')
      startTicker()
    }
  })

  uppyInstance.addPreProcessor(async (fileIDs: string[]) => {
    if (!fileIDs || fileIDs.length === 0) return

    try {
      const sid = await ensureSession()
      fileIDs.forEach((fileId) => {
        const file = uppyInstance.getFile(fileId)
        if (file) {
          uppyInstance.setFileMeta(fileId, {
            ...file.meta,
            sessionId: String(sid),
          })
        }
      })
    } catch (error) {
      emit('error', t('fileUploader.createSessionFailed'))
      fileIDs.forEach((fileId) => {
        removeFileFromState(fileId)
        const file = uppyInstance.getFile(fileId)
        if (file) uppyInstance.removeFile(fileId)
      })
      throw error
    }
  })

  uppyInstance.on('upload-progress', (file, progress) => {
    if (!file) return
    const bytesTotal = progress.bytesTotal ?? 1
    const bytesUploaded = progress.bytesUploaded ?? 0
    uploadProgress.value[file.id] = bytesUploaded / bytesTotal
    const meta = uploadMeta.value[file.id]
    if (meta) {
      meta.bytesUploaded = bytesUploaded
      meta.bytesTotal = bytesTotal
    }
  })

  uppyInstance.on('upload-success', (file, response) => {
    if (!file) return
    const dto = response.body as unknown
    if (!dto) return
    const normalized = normalizeAttachment(dto as import('@/types').AttachmentDto)

    const index = uploadedAttachments.value.findIndex((a) => a.id === file.id)
    if (index !== -1) {
      const existing = uploadedAttachments.value[index]
      const oldPreviewUrl = existing?.previewUrl

      if (normalized.isImage && oldPreviewUrl?.startsWith('blob:')) {
        imageBlobUrls.value[normalized.id] = oldPreviewUrl
        localFullImageIds.add(normalized.id)
      }

      // The watcher that emits the update only fires on a new array reference.
      uploadedAttachments.value = uploadedAttachments.value.map((a, i) =>
        i === index ? normalized : a
      )

      scheduleScrollToAttachment(normalized.id)
      highlightAttachment(normalized.id)
    }

    delete uploadProgress.value[file.id]
    delete uploadMeta.value[file.id]

    if (Object.keys(uploadMeta.value).length === 0) {
      emit('upload-complete')
      stopTicker()
    }
  })

  uppyInstance.on('upload-error', (file, error, response) => {
    if (!file) return
    console.error('Upload error:', error, response)

    removeFileFromState(file.id)

    const message = resolveFileUploaderErrorMessage(
      file.name,
      response as {
        status?: number
        body?: { code?: unknown; errorCode?: unknown; details?: unknown; errorDetails?: unknown }
      } | undefined,
      t,
    )

    emit('error', message)
  })

  uppyInstance.on('restriction-failed', (file, error) => {
    if (error && /maximum allowed size/i.test(error.message || '')) {
      emit('error', attachmentValidation.tooLargeMessage(file?.name))
    } else {
      emit('error', t('fileUploader.addFailed'))
    }
  })

  uppy.value = uppyInstance
}

function removeFileFromState(fileId: string) {
  const attachment = uploadedAttachments.value.find((a) => a.id === fileId)
  if (attachment && attachment.previewUrl?.startsWith('blob:')) {
    URL.revokeObjectURL(attachment.previewUrl)
  }
  // Not splice: the watcher only fires on a new array reference.
  uploadedAttachments.value = uploadedAttachments.value.filter((a) => a.id !== fileId)

  delete uploadProgress.value[fileId]
  delete uploadMeta.value[fileId]

  if (Object.keys(uploadMeta.value).length === 0) {
    stopTicker()
  }
}

function removeAttachment(attachmentId: string) {
  removeFileFromState(attachmentId)

  if (uppy.value) {
    const file = uppy.value.getFile(attachmentId)
    if (file) {
      try {
        uppy.value.removeFile(attachmentId)
      } catch (e) {
        console.warn('Failed to remove file from uppy:', e)
      }
    }
  }
}

function onFileSelect(event: Event) {
  const input = event.target as HTMLInputElement
  const files = Array.from(input.files || [])
  addFilesToUppy(files)
  input.value = ''
}

function onDragOver(event: DragEvent) {
  if (!hasDroppedFiles(event.dataTransfer)) return
  event.preventDefault()
  event.stopPropagation()
  isDragging.value = true
}

function onDragLeave(event: DragEvent) {
  const relatedTarget = event.relatedTarget
  if (dialogElement && relatedTarget instanceof Node && dialogElement.contains(relatedTarget)) {
    return
  }

  const isFileDrag = hasDroppedFiles(event.dataTransfer)
  if (!isFileDrag && !isDragging.value) return
  if (isFileDrag) {
    event.preventDefault()
    event.stopPropagation()
  }
  isDragging.value = false
}

function onDrop(event: DragEvent) {
  const files = extractDroppedFiles(event.dataTransfer)
  if (!hasDroppedFiles(event.dataTransfer)) {
    isDragging.value = false
    return
  }

  event.preventDefault()
  event.stopPropagation()
  isDragging.value = false
  if (files.length === 0) return

  addFilesToUppy(files)
}

function cleanup() {
  if (uppy.value) {
    const uppyInstance = uppy.value
    uppy.value = null
    try {
      uppyInstance.cancelAll()
    } catch (e) {
      console.warn('Failed to cleanup uppy:', e)
    }
  }

  uploadedAttachments.value.forEach((attachment) => {
    if (attachment.previewUrl?.startsWith('blob:')) {
      URL.revokeObjectURL(attachment.previewUrl)
    }
  })

  Object.values(imageBlobUrls.value).forEach((url) => {
    URL.revokeObjectURL(url)
  })
  imageBlobUrls.value = {}
  localFullImageIds.clear()
  imageViewerOpen.value = false

  uploadedAttachments.value = []
  uploadProgress.value = {}
  uploadMeta.value = {}
  sessionId.value = null
  sessionCreationPromise.value = null
  lastEmittedIds = ''
  isDragging.value = false
  focusRequestId += 1
  attachmentItemRefs.clear()
  clearAttachmentHighlights()
  stopTicker()
}

async function discardSession() {
  if (sessionId.value) {
    try {
      await attachmentApi.discardSession(sessionId.value)
    } catch (e) {
      console.warn('Failed to discard session:', e)
    }
  }
  cleanup()
}

defineExpose({
  getSessionId: () => sessionId.value,
  getAttachments: () => uploadedAttachments.value,
  isUploading: () => isUploading.value,
  cleanup,
  discardSession,
})

onMounted(() => {
  setupUppy()
  attachDialogListeners()
  loadExistingImages()
})

onUnmounted(() => {
  detachDialogListeners()
  cleanup()
})

function getIconComponent(attachment: NormalizedAttachment) {
  const iconName = getAttachmentIcon(attachment)
  if (iconName === 'image') return Image
  return FileIcon
}

function getDisplayImageUrl(attachment: NormalizedAttachment): string | null {
  const blobUrl = imageBlobUrls.value[attachment.id]
  if (blobUrl) {
    return blobUrl
  }
  if (attachment.previewUrl?.startsWith('blob:')) {
    return attachment.previewUrl
  }
  return null
}

function getFullImageUrl(attachment: NormalizedAttachment): string | undefined {
  if (attachment.previewUrl?.startsWith('blob:')) return attachment.previewUrl
  // Unsaved session attachments cannot be downloaded from the server yet, so reuse the local original.
  if (localFullImageIds.has(attachment.id)) return imageBlobUrls.value[attachment.id]
  return undefined
}

function openImageViewer(attachment: NormalizedAttachment) {
  const images = uploadedAttachments.value.filter((a) => a.isImage)
  imageViewerImages.value = images.map((a) => ({
    id: a.id,
    originalFilename: a.originalFilename,
    url: getFullImageUrl(a),
  }))
  imageViewerIndex.value = Math.max(0, images.findIndex((a) => a.id === attachment.id))
  imageViewerOpen.value = true
}

async function loadAuthenticatedImage(attachment: NormalizedAttachment) {
  if (!attachment.isImage) return
  if (imageBlobUrls.value[attachment.id]) return
  if (attachment.previewUrl?.startsWith('blob:')) return

  const imageUrl = attachment.thumbnailUrl || getDownloadUrl(attachment, true)
  if (!imageUrl) return

  const blobUrl = await fetchAuthenticatedImage(imageUrl)
  if (blobUrl) {
    imageBlobUrls.value[attachment.id] = blobUrl
  }
}

async function loadExistingImages() {
  for (const attachment of uploadedAttachments.value) {
    await loadAuthenticatedImage(attachment)
  }
}
</script>

<template>
  <div ref="uploaderRootRef" class="file-uploader">
    <button
      type="button"
      class="drop-zone cursor-pointer"
      :class="{
        'drag-over': isDragging,
        'drop-zone--compact': contextType === 'SCHEDULE' && !hasAttachments && !isDragging,
      }"
      @dragover="onDragOver"
      @dragleave="onDragLeave"
      @drop="onDrop"
      @click="fileInputRef?.click()"
    >
      <Upload class="upload-icon" :size="20" />
      <span class="drop-text-desktop">{{ t('fileUploader.dropDesktop') }}</span>
      <span class="drop-text-compact">{{ t('fileUploader.chooseFile') }}</span>
      <span class="drop-text-mobile">{{ t('fileUploader.dropMobile') }}</span>
      <span class="drop-hint-desktop">{{ t('fileUploader.maxSize', { size: attachmentValidation.maxFileSizeLabel }) }}</span>
    </button>

    <input
      ref="fileInputRef"
      type="file"
      multiple
      class="hidden"
      @change="onFileSelect"
    />

    <div v-if="hasAttachments" class="attachment-list">
      <div
        v-for="attachment in uploadedAttachments"
        :key="attachment.id"
        :ref="(element) => setAttachmentItemRef(attachment.id, element)"
        :class="[
          'attachment-item',
          { 'attachment-item--highlighted': highlightedAttachmentIds.has(attachment.id) },
        ]"
      >
        <div class="attachment-preview">
          <button
            v-if="attachment.isImage && getDisplayImageUrl(attachment)"
            type="button"
            class="attachment-preview-button"
            :aria-label="t('fileUploader.previewImageAria', { name: attachment.name })"
            @click.stop="openImageViewer(attachment)"
          >
            <img
              :src="getDisplayImageUrl(attachment) || ''"
              :alt="attachment.name"
              class="thumbnail"
            />
            <span class="attachment-preview-zoom" aria-hidden="true">
              <ZoomIn :size="16" />
            </span>
          </button>
          <template v-else>
            <component :is="getIconComponent(attachment)" :size="24" class="file-icon" />
          </template>
        </div>

        <div class="attachment-info">
          <span class="attachment-name" :title="attachment.name">{{ attachment.name }}</span>
          <span class="attachment-size">{{ formatBytes(attachment.size) }}</span>
        </div>

        <div class="attachment-actions">
          <template v-if="uploadProgress[attachment.id] !== undefined">
            <div class="upload-progress">
              <Loader2 class="spinner" :size="16" />
              <span class="progress-text">
                {{ Math.round((uploadProgress[attachment.id] || 0) * 100) }}%
              </span>
            </div>
          </template>
          <template v-else>
            <button
              type="button"
              class="remove-btn"
              @click.stop="removeAttachment(attachment.id)"
            >
              <X :size="16" />
            </button>
          </template>
        </div>
      </div>
    </div>

    <ImageViewer
      :is-open="imageViewerOpen"
      :images="imageViewerImages"
      :initial-index="imageViewerIndex"
      @close="imageViewerOpen = false"
    />

    <Teleport v-if="isDragging && dialogTarget" :to="dialogTarget">
      <div class="file-uploader-drop-overlay" aria-hidden="true">
        <div class="file-uploader-drop-overlay__content">
          <Upload class="file-uploader-drop-overlay__icon" :size="34" stroke-width="2.5" />
          <span class="file-uploader-drop-overlay__title">{{ t('fileUploader.dropOverlay') }}</span>
        </div>
      </div>
    </Teleport>
  </div>
</template>

<style scoped>
.file-uploader {
  display: flex;
  flex-direction: column;
  gap: 0.75rem;
}

:global(.file-uploader-dialog) {
  position: relative;
}

.drop-zone {
  display: flex;
  flex-direction: row;
  align-items: center;
  justify-content: center;
  gap: 0.5rem;
  padding: 0.625rem 1rem;
  border: 2px dashed var(--dp-border-primary);
  border-radius: 0.5rem;
  background-color: var(--dp-bg-secondary);
  transition: all 0.2s ease;
}

@media (min-width: 640px) {
  .drop-zone {
    flex-direction: column;
    padding: 1.5rem;
  }
}

.drop-zone:hover {
  border-color: var(--dp-accent);
  background-color: var(--dp-bg-tertiary);
}

.drop-zone.drag-over {
  border-color: var(--dp-accent);
  background-color: var(--dp-accent-bg);
}

.file-uploader-drop-overlay {
  position: absolute;
  inset: 0;
  z-index: 20;
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 1.5rem;
  border: 3px solid var(--dp-accent);
  background-color: var(--dp-accent-ring);
  pointer-events: none;
  transition: border-color 0.15s ease, background-color 0.15s ease;
}

.file-uploader-drop-overlay__content {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 0.625rem;
  max-width: min(100%, 22rem);
  padding: 1.25rem 1.5rem;
  border: 1px solid var(--dp-accent-border);
  border-radius: 0.75rem;
  background-color: var(--dp-bg-modal);
  box-shadow: 0 0.5rem 1.5rem var(--dp-accent-ring);
  color: var(--dp-text-primary);
  text-align: center;
}

.file-uploader-drop-overlay__icon {
  color: var(--dp-accent);
}

.file-uploader-drop-overlay__title {
  font-size: 1rem;
  font-weight: 700;
}

.upload-icon {
  color: var(--dp-text-secondary);
}

.drop-text-compact,
.drop-text-desktop {
  display: none;
  font-size: 0.875rem;
  color: var(--dp-text-secondary);
}

.drop-text-mobile {
  display: inline;
  font-size: 0.875rem;
  color: var(--dp-text-secondary);
}

.drop-hint-desktop {
  display: none;
  font-size: 0.75rem;
  color: var(--dp-text-muted);
}

@media (min-width: 640px) {
  .drop-text-desktop {
    display: inline;
  }
  .drop-text-mobile {
    display: none;
  }
  .drop-hint-desktop {
    display: inline;
  }
}

@media (min-width: 640px) and (max-height: 50rem) {
  .drop-zone--compact {
    flex-direction: row;
    min-height: 3rem;
    padding: 0.5rem 1rem;
    color: var(--dp-accent-hover);
  }

  :global(.dark .drop-zone--compact) {
    color: var(--dp-accent-light);
  }

  .drop-zone--compact .drop-text-desktop {
    display: none;
  }

  .drop-zone--compact .drop-text-compact {
    display: inline;
    font-weight: 600;
  }

  .drop-zone--compact .upload-icon,
  .drop-zone--compact .drop-text-compact {
    color: inherit;
  }

  .drop-zone--compact .drop-hint-desktop {
    padding-left: 0.625rem;
    border-left: 1px solid var(--dp-border-secondary);
    color: var(--dp-text-secondary);
  }
}

.hidden {
  display: none;
}

.attachment-list {
  display: flex;
  flex-direction: column;
  gap: 0.5rem;
}

.attachment-item {
  display: flex;
  align-items: center;
  gap: 0.75rem;
  padding: 0.5rem;
  border: 1px solid var(--dp-border-primary);
  border-radius: 0.375rem;
  background-color: var(--dp-bg-card);
}

.attachment-item--highlighted {
  border-color: var(--dp-accent);
  background-color: var(--dp-accent-bg);
  box-shadow: 0 0 0 2px var(--dp-accent-ring);
  animation: attachment-upload-highlight 1.8s ease-out;
}

@keyframes attachment-upload-highlight {
  0% {
    box-shadow: 0 0 0 4px var(--dp-accent-ring);
  }
  100% {
    box-shadow: 0 0 0 2px var(--dp-accent-ring);
  }
}

@media (prefers-reduced-motion: reduce) {
  .file-uploader-drop-overlay {
    transition: none;
  }

  .attachment-item--highlighted {
    animation: none;
  }

  .attachment-preview-zoom {
    transition: none;
  }
}

.attachment-preview {
  flex-shrink: 0;
  width: 2.5rem;
  height: 2.5rem;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: 0.25rem;
  background-color: var(--dp-bg-secondary);
  overflow: hidden;
}

.attachment-preview-button {
  position: relative;
  display: block;
  width: 100%;
  height: 100%;
  padding: 0;
  border: none;
  border-radius: inherit;
  background: transparent;
  cursor: zoom-in;
}

.attachment-preview-button:focus-visible {
  outline: 2px solid var(--dp-accent);
  outline-offset: -2px;
}

.attachment-preview-zoom {
  position: absolute;
  inset: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  background-color: var(--dp-overlay-scrim-medium);
  color: var(--dp-text-on-dark);
  opacity: 0;
  transition: opacity 0.15s ease;
}

.attachment-preview-button:focus-visible .attachment-preview-zoom {
  opacity: 1;
}

@media (hover: hover) {
  .attachment-preview-button:hover .attachment-preview-zoom {
    opacity: 1;
  }
}

.thumbnail {
  display: block;
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.file-icon {
  color: var(--dp-text-secondary);
}

.attachment-info {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 0.125rem;
}

.attachment-name {
  font-size: 0.875rem;
  color: var(--dp-text-primary);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.attachment-size {
  font-size: 0.75rem;
  color: var(--dp-text-muted);
}

.attachment-actions {
  flex-shrink: 0;
}

.upload-progress {
  display: flex;
  align-items: center;
  gap: 0.375rem;
}

.spinner {
  animation: spin 1s linear infinite;
  color: var(--dp-accent);
}

@keyframes spin {
  from {
    transform: rotate(0deg);
  }
  to {
    transform: rotate(360deg);
  }
}

.progress-text {
  font-size: 0.75rem;
  color: var(--dp-text-secondary);
  min-width: 2.5rem;
}

.remove-btn {
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 0.25rem;
  border: none;
  border-radius: 0.25rem;
  background: transparent;
  color: var(--dp-text-secondary);
  cursor: pointer;
  transition: all 0.15s ease;
}

.remove-btn:hover {
  background-color: var(--dp-danger-bg);
  color: var(--dp-danger);
}
</style>
