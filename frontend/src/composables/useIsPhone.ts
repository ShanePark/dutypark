import { getCurrentScope, onScopeDispose, readonly, ref, type Ref } from 'vue'

/** Tailwind's `max-sm:`; keep in step with the phone block at the end of `style.css`. */
export const PHONE_MEDIA_QUERY = '(max-width: 639px)'

/** Whether the viewport is phone-sized. Always false without a window (tests, SSR). */
export function useIsPhone(): Readonly<Ref<boolean>> {
  const isPhone = ref(false)
  if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') {
    return readonly(isPhone)
  }

  const query = window.matchMedia(PHONE_MEDIA_QUERY)
  isPhone.value = query.matches
  const update = (event: { matches: boolean }) => {
    isPhone.value = event.matches
  }
  query.addEventListener('change', update)
  if (getCurrentScope()) {
    onScopeDispose(() => query.removeEventListener('change', update))
  }
  return readonly(isPhone)
}
