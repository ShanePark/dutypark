import { reactive, ref } from 'vue'

/**
 * Invalid state shows only after the field was edited and left, cleared, or a submit was
 * tried.
 */
export function useTouchedFields<K extends string>() {
  const touched = reactive(new Set<K>()) as Set<K>
  const allTouched = ref(false)

  const isTouched = (key: K) => allTouched.value || touched.has(key)

  const touch = (key: K) => {
    touched.add(key)
  }

  /** Without keys, every field (including ones not named yet) counts as touched. */
  const touchAll = (keys?: readonly K[]) => {
    if (keys) {
      keys.forEach(key => touched.add(key))
      return
    }
    allTouched.value = true
  }

  const showInvalid = (key: K, invalid: boolean) => invalid && isTouched(key)

  const reset = () => {
    touched.clear()
    allTouched.value = false
  }

  return { isTouched, touch, touchAll, showInvalid, reset }
}
