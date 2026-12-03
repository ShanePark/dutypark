<script setup lang="ts">
import { computed, ref, watch, onMounted, onUnmounted, toRef } from 'vue'
import { useI18n } from 'vue-i18n'
import { X, ChevronLeft, ChevronRight, Download, ZoomIn, ZoomOut } from '@lucide/vue'
import { fetchAuthenticatedImage } from '@/api/attachment'
import { useBodyScrollLock } from '@/composables/useBodyScrollLock'
import { useEscapeKey } from '@/composables/useEscapeKey'
import { useDragClickGuard } from '@/composables/useDragClickGuard'
import {
  UNZOOMED,
  canZoomIn,
  canZoomOut,
  clampOffset,
  panBy,
  stepZoom,
  toggleClickZoom,
  wheelZoomFactor,
  zoomAt,
  type Point,
  type ZoomGeometry,
  type ZoomState,
} from './imageViewerZoom'

interface ImageItem {
  id: string
  originalFilename: string
  /** Already-available full image (e.g. a local file not yet downloadable from the server). */
  url?: string
}

interface Props {
  isOpen: boolean
  images: ImageItem[]
  initialIndex?: number
}

const props = withDefaults(defineProps<Props>(), {
  initialIndex: 0,
})

useBodyScrollLock(toRef(props, 'isOpen'))
const { t } = useI18n()
const dragClickGuard = useDragClickGuard({ resetDelay: 320 })

const emit = defineEmits<{
  (e: 'close'): void
}>()

useEscapeKey(toRef(props, 'isOpen'), () => emit('close'))

// A text-selection drag that starts inside the panel and ends on the overlay makes the
// overlay the click target (nearest common ancestor), so only close on a click that also began there.
let pressStartedOnOverlay = false

function handleOverlayMousedown(event: MouseEvent) {
  pressStartedOnOverlay = event.target === event.currentTarget
}

function handleOverlayClick(event: MouseEvent) {
  const pressedOnOverlay = pressStartedOnOverlay
  pressStartedOnOverlay = false
  if (event.target === event.currentTarget && pressedOnOverlay) {
    emit('close')
  }
}

const currentIndex = ref(0)
const fullImageUrls = ref<Record<string, string>>({})
const isLoading = ref(false)

const touchStartX = ref(0)
const touchStartY = ref(0)
const touchEndX = ref(0)
const touchEndY = ref(0)
const isSwiping = ref(false)
const SWIPE_THRESHOLD = 50

const overlayRef = ref<HTMLElement | null>(null)
const imageRef = ref<HTMLImageElement | null>(null)
const zoom = ref<ZoomState>({ ...UNZOOMED })
const isZoomed = computed(() => canZoomOut(zoom.value))
// Button, click and keyboard zooms animate; wheel and drag follow the pointer directly.
const animateZoom = ref(false)
const isPanning = ref(false)
const PAN_CLICK_THRESHOLD = 3
let pan: { pointerId: number; startX: number; startY: number; lastX: number; lastY: number; moved: boolean } | null = null
let lastImagePointerType = ''

const imageStyle = computed(() => ({
  transform: `translate(${zoom.value.x}px, ${zoom.value.y}px) scale(${zoom.value.scale})`,
}))

const imageCursorClass = computed(() => {
  if (!isZoomed.value) return 'cursor-zoom-in'
  return isPanning.value ? 'cursor-grabbing' : 'cursor-grab'
})

watch(
  () => props.isOpen,
  (open) => {
    resetZoom()
    if (open) {
      currentIndex.value = props.initialIndex
      loadFullImage(props.images[props.initialIndex]?.id)
    }
  }
)

watch(currentIndex, () => resetZoom())

function readGeometry(): ZoomGeometry | null {
  const overlay = overlayRef.value
  const image = imageRef.value
  if (!overlay || !image || !image.offsetWidth || !image.offsetHeight) return null
  // offset* ignore transforms, so this is the fitted layout even mid-transition.
  // The fixed overlay is the image's offsetParent (its nearest positioned ancestor).
  return {
    viewport: { width: overlay.clientWidth, height: overlay.clientHeight },
    imageCenter: { x: image.offsetLeft + image.offsetWidth / 2, y: image.offsetTop + image.offsetHeight / 2 },
    imageSize: { width: image.offsetWidth, height: image.offsetHeight },
  }
}

function viewportPoint(event: MouseEvent): Point {
  const rect = overlayRef.value?.getBoundingClientRect()
  return { x: event.clientX - (rect?.left ?? 0), y: event.clientY - (rect?.top ?? 0) }
}

function resetZoom(animate = false) {
  pan = null
  isPanning.value = false
  animateZoom.value = animate
  zoom.value = { ...UNZOOMED }
}

function stepZoomBy(direction: 1 | -1) {
  const geometry = readGeometry()
  if (!geometry) return
  animateZoom.value = true
  zoom.value = stepZoom(zoom.value, direction, geometry)
}

function handleWheel(event: WheelEvent) {
  // Registered without .passive so the page neither scrolls nor browser-zooms (ctrl + wheel pinch).
  event.preventDefault()
  const geometry = readGeometry()
  if (!geometry) return
  animateZoom.value = false
  zoom.value = zoomAt(zoom.value, zoom.value.scale * wheelZoomFactor(event), viewportPoint(event), geometry)
}

function handleImageClick(event: MouseEvent) {
  // Touch keeps the browser's own double-tap and pinch behaviour. A pan drag never gets here:
  // the overlay's drag click guard swallows the click that follows it.
  if (lastImagePointerType === 'touch') return
  // The second click of a habitual double-click would undo the first one's zoom.
  if (event.detail > 1) return
  const geometry = readGeometry()
  if (!geometry) return
  animateZoom.value = true
  zoom.value = toggleClickZoom(zoom.value, viewportPoint(event), geometry)
}

function handleImagePointerDown(event: PointerEvent) {
  lastImagePointerType = event.pointerType
  if (!isZoomed.value || event.button !== 0) return
  if (event.pointerType !== 'mouse' && event.pointerType !== 'pen') return
  const target = event.currentTarget as Element | null
  target?.setPointerCapture(event.pointerId)
  pan = {
    pointerId: event.pointerId,
    startX: event.clientX,
    startY: event.clientY,
    lastX: event.clientX,
    lastY: event.clientY,
    moved: false,
  }
  isPanning.value = true
  animateZoom.value = false
}

function handleImagePointerMove(event: PointerEvent) {
  if (!pan || event.pointerId !== pan.pointerId) return
  const geometry = readGeometry()
  if (!geometry) return
  zoom.value = panBy(zoom.value, event.clientX - pan.lastX, event.clientY - pan.lastY, geometry)
  pan.lastX = event.clientX
  pan.lastY = event.clientY
  if (!pan.moved && Math.hypot(event.clientX - pan.startX, event.clientY - pan.startY) > PAN_CLICK_THRESHOLD) {
    pan.moved = true
    dragClickGuard.startDrag()
  }
}

function handleImagePointerEnd(event: PointerEvent) {
  if (!pan || event.pointerId !== pan.pointerId) return
  if (pan.moved) dragClickGuard.endDrag()
  pan = null
  isPanning.value = false
}

async function loadFullImage(attachmentId: string | undefined) {
  if (!attachmentId || fullImageUrls.value[attachmentId]) return
  if (props.images.find((image) => image.id === attachmentId)?.url) return
  isLoading.value = true
  try {
    const blobUrl = await fetchAuthenticatedImage(`/api/attachments/${attachmentId}/download?inline=true`)
    if (blobUrl) {
      fullImageUrls.value[attachmentId] = blobUrl
    }
  } finally {
    isLoading.value = false
  }
}

function prevImage() {
  if (currentIndex.value > 0) {
    currentIndex.value--
    loadFullImage(props.images[currentIndex.value]?.id)
  }
}

function nextImage() {
  if (currentIndex.value < props.images.length - 1) {
    currentIndex.value++
    loadFullImage(props.images[currentIndex.value]?.id)
  }
}

function getCurrentImageUrl(): string | null {
  const image = props.images[currentIndex.value]
  if (!image) return null
  return image.url || fullImageUrls.value[image.id] || null
}

async function downloadImage() {
  const image = props.images[currentIndex.value]
  if (!image) return

  const blobUrl = image.url || await fetchAuthenticatedImage(`/api/attachments/${image.id}/download`)
  if (blobUrl) {
    const a = document.createElement('a')
    a.href = blobUrl
    a.download = image.originalFilename
    document.body.appendChild(a)
    a.click()
    document.body.removeChild(a)
    // A provided url is owned by the caller and may still be on display there.
    if (!image.url) URL.revokeObjectURL(blobUrl)
  }
}

function handleKeydown(e: KeyboardEvent) {
  if (!props.isOpen) return
  if (e.key === 'ArrowLeft') prevImage()
  if (e.key === 'ArrowRight') nextImage()
  // Leave modified keys (e.g. Cmd/Ctrl + =) to the browser.
  if (e.ctrlKey || e.metaKey || e.altKey) return
  if (e.key === '+' || e.key === '=') stepZoomBy(1)
  if (e.key === '-') stepZoomBy(-1)
  if (e.key === '0') resetZoom(true)
}

function handleTouchStart(e: TouchEvent) {
  const touch = e.touches[0]
  if (!touch) return
  touchStartX.value = touch.clientX
  touchStartY.value = touch.clientY
  touchEndX.value = touch.clientX
  touchEndY.value = touch.clientY
  isSwiping.value = true
}

function handleTouchMove(e: TouchEvent) {
  if (!isSwiping.value) return
  const touch = e.touches[0]
  if (!touch) return
  touchEndX.value = touch.clientX
  touchEndY.value = touch.clientY
}

function handleTouchEnd(e: TouchEvent) {
  if (!isSwiping.value) return
  isSwiping.value = false

  const touch = e.changedTouches[0]
  const endX = touch?.clientX ?? touchEndX.value
  const endY = touch?.clientY ?? touchEndY.value
  const deltaX = endX - touchStartX.value
  const deltaY = Math.abs(endY - touchStartY.value)

  // Only handle horizontal swipes (ignore vertical scrolling), and not while the image is zoomed.
  if (!isZoomed.value && Math.abs(deltaX) > SWIPE_THRESHOLD && Math.abs(deltaX) > deltaY) {
    dragClickGuard.suppressNextClick()
    if (deltaX > 0) {
      prevImage()
    } else {
      nextImage()
    }
  }

  touchStartX.value = 0
  touchStartY.value = 0
  touchEndX.value = 0
  touchEndY.value = 0
}

// The fitted size follows the window, so keep a zoomed image inside the new bounds.
function handleResize() {
  if (!props.isOpen || !isZoomed.value) return
  const geometry = readGeometry()
  if (!geometry) return
  animateZoom.value = false
  zoom.value = clampOffset(zoom.value, geometry)
}

onMounted(() => {
  window.addEventListener('keydown', handleKeydown)
  window.addEventListener('resize', handleResize)
})

onUnmounted(() => {
  window.removeEventListener('keydown', handleKeydown)
  window.removeEventListener('resize', handleResize)
})
</script>

<template>
  <Teleport to="body">
    <div
      v-if="isOpen && images.length > 0"
      ref="overlayRef"
      class="fixed inset-0 z-[60] flex items-center justify-center overflow-hidden bg-dp-overlay-dark/90"
      @wheel="handleWheel"
      @mousedown="handleOverlayMousedown"
      @pointerdown.capture="dragClickGuard.handlePointerDown"
      @click.capture="dragClickGuard.handleClick"
      @click="handleOverlayClick"
      @touchstart="handleTouchStart"
      @touchmove="handleTouchMove"
      @touchend="handleTouchEnd"
    >
      <button
        @click="emit('close')"
        class="absolute top-4 right-4 p-2 text-dp-text-on-dark hover:bg-dp-overlay-light/20 rounded-full transition z-10 cursor-pointer"
        :class="{ 'bg-dp-overlay-dark/60': isZoomed }"
        :aria-label="t('imageViewer.closeAria')"
      >
        <X class="w-6 h-6" />
      </button>

      <button
        v-if="currentIndex > 0"
        @click="prevImage"
        class="absolute left-2 sm:left-4 top-1/2 -translate-y-1/2 p-3 sm:p-2 text-dp-text-on-dark hover:bg-dp-overlay-light/20 active:bg-dp-overlay-light/30 rounded-full transition z-10 cursor-pointer"
        :class="{ 'bg-dp-overlay-dark/60': isZoomed }"
        :aria-label="t('imageViewer.previousAria')"
      >
        <ChevronLeft class="w-8 h-8" />
      </button>

      <div class="max-w-[90vw] max-h-[90vh] flex flex-col items-center">
        <img
          v-if="getCurrentImageUrl()"
          ref="imageRef"
          :src="getCurrentImageUrl()!"
          :alt="images[currentIndex]?.originalFilename"
          draggable="false"
          class="max-w-full max-h-[70vh] sm:max-h-[80vh] object-contain select-none"
          :class="[imageCursorClass, { 'transition-transform duration-150 ease-out motion-reduce:transition-none': animateZoom }]"
          :style="imageStyle"
          @click="handleImageClick"
          @pointerdown="handleImagePointerDown"
          @pointermove="handleImagePointerMove"
          @pointerup="handleImagePointerEnd"
          @pointercancel="handleImagePointerEnd"
          @dragstart.prevent
        />
        <div v-else class="text-dp-text-on-dark">{{ isLoading ? t('imageViewer.loading') : t('imageViewer.loadFailed') }}</div>

        <!-- Positioned above the transformed image so a zoomed image never covers these controls. -->
        <div
          class="relative z-10 mt-1 flex flex-col items-center rounded-xl px-3 pt-3 pb-2 transition-colors"
          :class="{ 'bg-dp-overlay-dark/70': isZoomed }"
        >
          <div class="text-dp-text-on-dark text-center">
            <div class="text-sm">{{ images[currentIndex]?.originalFilename }}</div>
            <div class="text-xs mt-1 text-dp-text-on-dark-muted">
              {{ t('imageViewer.position', { current: currentIndex + 1, total: images.length }) }}
            </div>
            <div v-if="!isZoomed && getCurrentImageUrl()" class="hidden pointer-fine:block text-xs mt-1 text-dp-text-on-dark-dim">
              {{ t('imageViewer.zoomHint') }}
            </div>
          </div>

          <div class="mt-4 flex items-center gap-2">
            <button
              @click="downloadImage"
              class="flex items-center gap-2 px-5 py-3 sm:px-4 sm:py-2 bg-dp-overlay-light/20 hover:bg-dp-overlay-light/30 active:bg-dp-overlay-light/40 rounded-lg text-dp-text-on-dark transition cursor-pointer"
            >
              <Download class="w-5 h-5 sm:w-4 sm:h-4" />
              {{ t('common.actions.download') }}
            </button>

            <div
              v-if="getCurrentImageUrl()"
              class="hidden pointer-fine:flex items-center rounded-lg bg-dp-overlay-light/20 text-dp-text-on-dark"
            >
              <button
                type="button"
                class="p-2 rounded-l-lg hover:bg-dp-overlay-light/20 transition cursor-pointer disabled:opacity-40 disabled:cursor-default disabled:hover:bg-transparent"
                :disabled="!canZoomOut(zoom)"
                :aria-label="t('imageViewer.zoomOutAria')"
                @click="stepZoomBy(-1)"
              >
                <ZoomOut class="w-4 h-4" />
              </button>
              <button
                type="button"
                class="min-w-[3.5rem] px-1 py-2 text-sm tabular-nums hover:bg-dp-overlay-light/20 transition cursor-pointer"
                :aria-label="t('imageViewer.zoomResetAria')"
                @click="resetZoom(true)"
              >
                {{ t('imageViewer.zoomPercent', { percent: Math.round(zoom.scale * 100) }) }}
              </button>
              <button
                type="button"
                class="p-2 rounded-r-lg hover:bg-dp-overlay-light/20 transition cursor-pointer disabled:opacity-40 disabled:cursor-default disabled:hover:bg-transparent"
                :disabled="!canZoomIn(zoom)"
                :aria-label="t('imageViewer.zoomInAria')"
                @click="stepZoomBy(1)"
              >
                <ZoomIn class="w-4 h-4" />
              </button>
            </div>
          </div>
        </div>
      </div>

      <button
        v-if="currentIndex < images.length - 1"
        @click="nextImage"
        class="absolute right-2 sm:right-4 top-1/2 -translate-y-1/2 p-3 sm:p-2 text-dp-text-on-dark hover:bg-dp-overlay-light/20 active:bg-dp-overlay-light/30 rounded-full transition z-10 cursor-pointer"
        :class="{ 'bg-dp-overlay-dark/60': isZoomed }"
        :aria-label="t('imageViewer.nextAria')"
      >
        <ChevronRight class="w-8 h-8" />
      </button>
    </div>
  </Teleport>
</template>
