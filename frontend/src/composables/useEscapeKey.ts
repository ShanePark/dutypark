import { watch, onUnmounted, type Ref } from 'vue'

// Global stack to track active escape handlers (most recent last)
const escapeHandlerStack: (() => void)[] = []

function globalKeyHandler(event: KeyboardEvent) {
  if (event.key === 'Escape' && escapeHandlerStack.length > 0) {
    // Only call the most recently registered handler (top of stack)
    const handler = escapeHandlerStack[escapeHandlerStack.length - 1]
    if (handler) {
      handler()
    }
  }
}

let isGlobalHandlerRegistered = false
function ensureGlobalHandler() {
  if (!isGlobalHandlerRegistered) {
    document.addEventListener('keydown', globalKeyHandler)
    isGlobalHandlerRegistered = true
  }
}

export function useEscapeKey(isActive: Ref<boolean>, onEscape: () => void) {
  ensureGlobalHandler()

  watch(
    () => isActive.value,
    (active) => {
      if (active) {
        escapeHandlerStack.push(onEscape)
      } else {
        const index = escapeHandlerStack.indexOf(onEscape)
        if (index > -1) {
          escapeHandlerStack.splice(index, 1)
        }
      }
    },
    { immediate: true }
  )

  onUnmounted(() => {
    const index = escapeHandlerStack.indexOf(onEscape)
    if (index > -1) {
      escapeHandlerStack.splice(index, 1)
    }
  })
}
