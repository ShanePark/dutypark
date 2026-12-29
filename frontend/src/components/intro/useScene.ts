import { inject, onMounted, onUnmounted, ref, watch, type Ref } from 'vue'

const clamp = (value: number) => Math.max(0, Math.min(1, value))

export function getSceneProgress(top: number, height: number, viewport: number) {
  if (viewport <= 0) return { progress: 0, passage: 0 }
  const distance = height - viewport
  return {
    progress: distance > 0 ? clamp(-top / distance) : 0,
    passage: clamp((viewport - top) / (height + viewport)),
  }
}

export function getSceneOffset(fraction: number, height: number, viewport: number) {
  return clamp(fraction) * Math.max(0, height - viewport)
}

export function useScene(
  target: Ref<HTMLElement | null>,
  onResize?: (port: HTMLElement, scene: HTMLElement, previousOffset: number) => void,
) {
  const container = inject<Ref<HTMLElement | null>>('introContainer', ref(null))
  const progress = ref(0)
  const passage = ref(0)
  const reduced = ref(false)

  let motion: MediaQueryList
  function syncMotion() {
    reduced.value = motion.matches
  }
  onMounted(() => {
    motion = window.matchMedia('(prefers-reduced-motion: reduce)')
    syncMotion()
    motion.addEventListener('change', syncMotion)
  })
  onUnmounted(() => motion.removeEventListener('change', syncMotion))

  watch([container, target], ([port, scene], _, cleanup) => {
    if (!port || !scene) return
    let frame: number | undefined
    let viewport = 0
    let height = 0
    let previousOffset = 0
    const update = () => {
      frame = undefined
      if (onResize && (viewport !== port.clientHeight || height !== scene.offsetHeight)) {
        viewport = port.clientHeight
        height = scene.offsetHeight
        onResize(port, scene, previousOffset)
      }
      previousOffset = port.scrollTop
      const rect = scene.getBoundingClientRect()
      const state = getSceneProgress(rect.top - port.getBoundingClientRect().top, rect.height, port.clientHeight)
      progress.value = state.progress
      passage.value = state.passage
    }
    const schedule = () => {
      if (frame === undefined) frame = requestAnimationFrame(update)
    }
    const observer = new ResizeObserver(schedule)
    observer.observe(port)
    observer.observe(scene)
    port.addEventListener('scroll', schedule, { passive: true })
    update()
    cleanup(() => {
      port.removeEventListener('scroll', schedule)
      observer.disconnect()
      if (frame !== undefined) cancelAnimationFrame(frame)
    })
  }, { immediate: true, flush: 'post' })

  function jump(fraction = 0) {
    const port = container.value
    const scene = target.value
    if (!port || !scene) return
    const rect = scene.getBoundingClientRect()
    const start = port.scrollTop + rect.top - port.getBoundingClientRect().top
    port.scrollTo({
      top: start + getSceneOffset(fraction, rect.height, port.clientHeight),
      behavior: reduced.value ? 'instant' : 'smooth',
    })
  }

  return { progress, passage, reduced, jump }
}
