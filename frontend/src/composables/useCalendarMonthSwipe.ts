import { computed, onScopeDispose, readonly, ref } from 'vue'
import { useDragClickGuard } from '@/composables/useDragClickGuard'

export const MONTH_SWIPE_THRESHOLD = 56

/** Horizontal travel must beat vertical by this much; a vertical scroll drifts sideways. */
export const MONTH_SWIPE_VERTICAL_TOLERANCE = 28

/** Caps how far the calendar follows the finger, so a scroll barely moves it sideways. */
export const MONTH_SWIPE_MAX_FOLLOW = 72

export const MONTH_SLIDE_OUT_MS = 160
export const MONTH_SLIDE_IN_MS = 220

/** -1 for the previous month (left-to-right swipe), 1 for the next, 0 for no swipe. */
export function resolveMonthSwipe(deltaX: number, deltaY: number): -1 | 0 | 1 {
  const horizontal = Math.abs(deltaX)
  if (horizontal < MONTH_SWIPE_THRESHOLD) return 0
  if (horizontal <= Math.abs(deltaY) + MONTH_SWIPE_VERTICAL_TOLERANCE) return 0
  return deltaX > 0 ? -1 : 1
}

/**
 * Rubber-banded: follows the finger at first, then levels off at MONTH_SWIPE_MAX_FOLLOW.
 */
export function monthSwipeFollowOffset(deltaX: number, deltaY: number): number {
  if (Math.abs(deltaX) <= Math.abs(deltaY)) return 0
  const magnitude = MONTH_SWIPE_MAX_FOLLOW * (1 - Math.exp(-Math.abs(deltaX) / MONTH_SWIPE_MAX_FOLLOW))
  return deltaX < 0 ? -magnitude : magnitude
}

interface CalendarMonthSwipeOptions {
  onPrevMonth: () => void
  onNextMonth: () => void
  /** Width of the swiped calendar, used as the distance it slides out and back in. */
  getWidth: () => number
}

/**
 * The calendar also scrolls and is full of tappable days: attach the touch listeners as
 * passive with `touch-action: pan-y`. The click after a swipe is swallowed so no day modal
 * opens.
 */
export function useCalendarMonthSwipe(options: CalendarMonthSwipeOptions) {
  const dragClickGuard = useDragClickGuard({ resetDelay: 250 })
  const offset = ref(0)
  const isSliding = ref(false)
  const isAnimating = ref(false)

  let startX = 0
  let startY = 0
  let lastX = 0
  let lastY = 0
  let isTouching = false
  let hasFollowedFinger = false
  let slideTimer: ReturnType<typeof setTimeout> | null = null
  let frameHandle: number | null = null

  // No transform while idle: it would make the calendar the containing block of anything
  // fixed inside a day cell.
  const trackStyle = computed(() => {
    if (offset.value === 0 && !isAnimating.value) return {}
    const duration = isSliding.value ? MONTH_SLIDE_OUT_MS : MONTH_SLIDE_IN_MS
    return {
      transform: `translate3d(${offset.value}px, 0, 0)`,
      transition: isAnimating.value ? `transform ${duration}ms ease-out` : 'none',
    }
  })

  function clearSlideTimer() {
    if (slideTimer !== null) {
      clearTimeout(slideTimer)
      slideTimer = null
    }
    if (frameHandle !== null) {
      cancelAnimationFrame(frameHandle)
      frameHandle = null
    }
  }

  function resetTouch() {
    hasFollowedFinger = false
    startX = 0
    startY = 0
    lastX = 0
    lastY = 0
    isTouching = false
  }

  function settle() {
    isAnimating.value = true
    isSliding.value = false
    offset.value = 0
  }

  function handleTouchStart(event: TouchEvent) {
    if (isSliding.value) return
    const touch = event.touches[0]
    if (!touch) return

    startX = touch.clientX
    startY = touch.clientY
    lastX = touch.clientX
    lastY = touch.clientY
    isTouching = true
    hasFollowedFinger = false
    isAnimating.value = false
  }

  function handleTouchMove(event: TouchEvent) {
    if (!isTouching) return
    const touch = event.touches[0]
    if (!touch) return

    lastX = touch.clientX
    lastY = touch.clientY
    offset.value = monthSwipeFollowOffset(lastX - startX, lastY - startY)
    if (offset.value !== 0) {
      hasFollowedFinger = true
      dragClickGuard.startDrag()
    }
  }

  function handleTouchEnd(event: TouchEvent) {
    if (!isTouching) return

    const touch = event.changedTouches[0]
    const deltaX = (touch?.clientX ?? lastX) - startX
    const deltaY = (touch?.clientY ?? lastY) - startY
    const direction = resolveMonthSwipe(deltaX, deltaY)
    // Any sideways pull counts as a swipe, even a short one, so its click never reaches a
    // day.
    const wasSwiping = hasFollowedFinger

    resetTouch()

    if (direction === 0) {
      if (wasSwiping) dragClickGuard.endDrag()
      else dragClickGuard.cancelDrag()
      settle()
      return
    }

    event.stopPropagation()
    dragClickGuard.endDrag()
    slideToMonth(direction)
  }

  function handleTouchCancel() {
    if (!isTouching) return
    const wasSwiping = hasFollowedFinger
    resetTouch()
    if (wasSwiping) {
      dragClickGuard.endDrag()
      settle()
      return
    }
    dragClickGuard.cancelDrag()
    settle()
  }

  /** Slides out and back in without waiting for the new month's days, which load later. */
  function slideToMonth(direction: -1 | 1) {
    const travel = Math.max(options.getWidth(), MONTH_SWIPE_MAX_FOLLOW)
    clearSlideTimer()
    isSliding.value = true
    isAnimating.value = true
    offset.value = direction > 0 ? -travel : travel

    slideTimer = setTimeout(() => {
      slideTimer = null
      if (direction > 0) options.onNextMonth()
      else options.onPrevMonth()

      // Paint the far side first, or the browser merges both transforms and nothing slides.
      isAnimating.value = false
      offset.value = direction > 0 ? travel : -travel
      frameHandle = requestAnimationFrame(() => {
        frameHandle = requestAnimationFrame(() => {
          frameHandle = null
          settle()
          slideTimer = setTimeout(() => {
            isAnimating.value = false
            slideTimer = null
          }, MONTH_SLIDE_IN_MS)
        })
      })
    }, MONTH_SLIDE_OUT_MS)
  }

  onScopeDispose(() => {
    clearSlideTimer()
    resetTouch()
    isSliding.value = false
    isAnimating.value = false
  })

  return {
    dragClickGuard,
    offset: readonly(offset),
    trackStyle,
    handleTouchStart,
    handleTouchMove,
    handleTouchEnd,
    handleTouchCancel,
  }
}
