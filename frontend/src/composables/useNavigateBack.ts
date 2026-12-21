import { useRouter } from 'vue-router'
import type { RouteLocationRaw } from 'vue-router'

export function useNavigateBack() {
  const router = useRouter()

  /**
   * vue-router sets `history.state.back` only for its own navigations. Without it (deep
   * link, push notification, new tab) going back would leave the app.
   */
  function goBack(fallback: RouteLocationRaw = '/') {
    if (window.history.state?.back) {
      router.back()
      return
    }
    router.replace(fallback)
  }

  return { goBack }
}
