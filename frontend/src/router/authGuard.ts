import type { NavigationGuard } from 'vue-router'
import { useAuthStore } from '@/stores/auth'
import { buildLoginRoute } from '@/utils/redirect'

export const authGuard: NavigationGuard = async (to) => {
  const authStore = useAuthStore()

  if (!authStore.isInitialized) {
    await authStore.initialize()
  }

  if (to.meta.requiresAuth && !authStore.isLoggedIn) {
    return buildLoginRoute(to.fullPath)
  }

  // Redirect logged-in users away from guest-only pages.
  // `replace` matters on back navigation: the bounce would otherwise push a new entry
  // on top of the page the user just left, so back could never get past it.
  if (to.meta.guestOnly && authStore.isLoggedIn) {
    return { name: 'dashboard', replace: true }
  }

  if (to.meta.requiresAdmin && !authStore.isAdmin) {
    return { name: 'dashboard', replace: true }
  }

  return true
}
