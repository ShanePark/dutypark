import { reactive, ref } from 'vue'

/**
 * A5: a field shows its invalid state only once the user has touched it (edited and left,
 * or cleared), or once every field is touched by a submit attempt. Pass the result of
 * `showInvalid(key, invalid)` to the existing input chrome.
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
