import { ref, onMounted, onUnmounted, type Ref } from 'vue'

export interface ScrollProgressOptions {
  // Progress range to map to 0-1
  start?: number
  end?: number
  clamp?: boolean
}

export function useScrollProgress(
  elementRef: Ref<HTMLElement | null>,
  containerRef: Ref<HTMLElement | null>,
  options: ScrollProgressOptions = {}
) {
  const progress = ref(0)
  const isInView = ref(false)
  let rafId: number | null = null

  const {
    start = 0,
    end = 1,
    clamp = true
  } = options

  const calculateProgress = () => {
    if (!elementRef.value || !containerRef.value) return

    const container = containerRef.value
    const element = elementRef.value
    const containerRect = container.getBoundingClientRect()
    const elementRect = element.getBoundingClientRect()

    const elementTop = elementRect.top - containerRect.top
    const viewportHeight = containerRect.height

    // 0 when the element's top edge enters at the bottom of the container, 1 when it reaches the top.
    let rawProgress = 1 - (elementTop / viewportHeight)

    rawProgress = (rawProgress - start) / (end - start)

    if (clamp) {
      rawProgress = Math.max(0, Math.min(1, rawProgress))
    }

    progress.value = rawProgress
    isInView.value = rawProgress > 0 && rawProgress < 1
  }

  const onScroll = () => {
    if (rafId) return
    rafId = requestAnimationFrame(() => {
      calculateProgress()
      rafId = null
    })
  }

  onMounted(() => {
    if (!containerRef.value) return

    containerRef.value.addEventListener('scroll', onScroll, { passive: true })
    calculateProgress()
  })

  onUnmounted(() => {
    if (containerRef.value) {
      containerRef.value.removeEventListener('scroll', onScroll)
    }
    if (rafId) {
      cancelAnimationFrame(rafId)
    }
  })

  return { progress, isInView }
}
