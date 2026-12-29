<script setup lang="ts">
import { computed, onUnmounted, toRef, useTemplateRef, watch, type HTMLAttributes } from 'vue'
import { useBodyScrollLock } from '@/composables/useBodyScrollLock'
import { useEscapeKey } from '@/composables/useEscapeKey'
import { useModalFocus } from '@/composables/useModalFocus'
import { useVisualViewport } from '@/composables/useVisualViewport'

type ModalSize = 'sm' | 'md' | 'lg' | 'xl' | '2xl' | '3xl' | '5xl'
type ModalHeight = 'fit' | 'default' | 'search' | 'viewport' | 'schedule'
type ModalOverlayPadding = 'default' | 'compact' | 'nav-safe' | 'none'
type ModalZIndex = 'base' | 'detail' | 'admin'
type ModalBackdropEvent = 'click' | 'mousedown'

const props = withDefaults(defineProps<{
  isOpen: boolean
  size?: ModalSize
  height?: ModalHeight
  rounded?: boolean
  overlayPadding?: ModalOverlayPadding
  zIndex?: ModalZIndex
  closeOnBackdrop?: boolean
  closeOnEscape?: boolean
  backdropEvent?: ModalBackdropEvent
  overlayClass?: HTMLAttributes['class']
  panelClass?: HTMLAttributes['class']
  panelStyle?: HTMLAttributes['style']
  ariaLabelledby?: string
  ariaDescribedby?: string
}>(), {
  size: 'lg',
  height: 'default',
  rounded: false,
  overlayPadding: 'default',
  zIndex: 'base',
  closeOnBackdrop: true,
  closeOnEscape: true,
  backdropEvent: 'click',
  overlayClass: undefined,
  panelClass: undefined,
  panelStyle: undefined,
})

const emit = defineEmits<{
  close: []
}>()

useBodyScrollLock(toRef(props, 'isOpen'))
useModalFocus(useTemplateRef<HTMLElement>('panel'))
useVisualViewport(toRef(props, 'isOpen'))
useEscapeKey(toRef(props, 'isOpen'), () => {
  if (props.closeOnEscape) {
    emit('close')
  }
})

const zIndexClassMap: Record<ModalZIndex, string> = {
  base: 'z-50',
  detail: 'z-[60]',
  admin: 'z-[70]',
}

const overlayClasses = computed(() => [
  'modal-overlay',
  `modal-overlay-padding-${props.overlayPadding}`,
  zIndexClassMap[props.zIndex],
  props.overlayClass,
])

const panelClasses = computed(() => [
  'modal-container',
  `modal-size-${props.size}`,
  `modal-height-${props.height}`,
  props.rounded ? 'modal-container-rounded' : null,
  props.panelClass,
])

// A text-selection drag that starts inside the panel and ends on the overlay makes the
// overlay the click target (nearest common ancestor), so only close on a click that also
// began there.
let pressStartedOnOverlay = false

function handleBackdrop(eventType: ModalBackdropEvent) {
  if (!props.closeOnBackdrop || props.backdropEvent !== eventType) {
    return
  }

  emit('close')
}

function handleOverlayMousedown(event: MouseEvent) {
  pressStartedOnOverlay = event.target === event.currentTarget
  if (pressStartedOnOverlay) {
    handleBackdrop('mousedown')
  }
}

function handleOverlayClick(event: MouseEvent) {
  const pressedOnOverlay = pressStartedOnOverlay
  pressStartedOnOverlay = false
  if (event.target === event.currentTarget && pressedOnOverlay) {
    handleBackdrop('click')
  }
}

let focusScrollTimer: ReturnType<typeof setTimeout> | undefined

function cancelFocusScroll() {
  clearTimeout(focusScrollTimer)
  focusScrollTimer = undefined
}

function handlePanelFocusIn(event: FocusEvent) {
  const target = event.target
  if (!(target instanceof HTMLElement)) {
    return
  }

  // The visual viewport settles only after the soft keyboard has finished opening.
  cancelFocusScroll()
  focusScrollTimer = setTimeout(() => {
    focusScrollTimer = undefined
    target.scrollIntoView({ block: 'nearest' })
  }, 300)
}

watch(() => props.isOpen, (open) => {
  if (!open) {
    cancelFocusScroll()
  }
})

onUnmounted(cancelFocusScroll)
</script>

<template>
  <Teleport to="body">
    <div
      v-if="isOpen"
      :class="overlayClasses"
      @mousedown="handleOverlayMousedown"
      @click="handleOverlayClick"
    >
      <div
        ref="panel"
        tabindex="-1"
        :class="panelClasses"
        :style="props.panelStyle"
        role="dialog"
        aria-modal="true"
        :aria-labelledby="props.ariaLabelledby"
        :aria-describedby="props.ariaDescribedby"
        @focusin="handlePanelFocusIn"
      >
        <slot />
      </div>
    </div>
  </Teleport>
</template>
