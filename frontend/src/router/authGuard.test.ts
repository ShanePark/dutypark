import { afterEach, describe, expect, it, vi } from 'vitest'
import { defineComponent } from 'vue'
import { createMemoryHistory, createRouter, type RouteRecordRaw } from 'vue-router'

vi.mock('@/stores/auth', () => ({
  useAuthStore: () => ({ isInitialized: true, isLoggedIn: false, isAdmin: false }),
}))

import { authGuard } from './authGuard'
import { routes } from './routes'

const StubView = defineComponent({ render: () => null })

describe('authGuard', () => {
  afterEach(() => {
    vi.restoreAllMocks()
  })

  it('does not use the deprecated next() callback', async () => {
    const reported: unknown[][] = []
    for (const method of ['warn', 'error', 'log', 'info'] as const) {
      vi.spyOn(console, method).mockImplementation((...args) => {
        reported.push(args)
      })
    }
    const router = createRouter({
      history: createMemoryHistory(),
      routes: routes.map((route) => ({ ...route, component: StubView }) as RouteRecordRaw),
    })
    router.beforeEach(authGuard)

    await router.push('/auth/login')
    await router.push('/friends')

    expect(router.currentRoute.value.name).toBe('login')
    expect(reported.map((args) => args.join(' ')).join('\n')).not.toContain('VUE_ROUTER_R0025')
  })
})
