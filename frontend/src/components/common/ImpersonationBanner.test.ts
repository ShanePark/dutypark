import { afterEach, describe, expect, it, vi } from 'vitest'
import { createI18n } from 'vue-i18n'
import en from '@/i18n/messages/en'
import ko from '@/i18n/messages/ko'
import { findHostNode, hostText, mountHost } from '@/test/hostRenderer'

vi.mock('@/stores/auth', () => ({
  useAuthStore: () => ({ user: { name: '회원68' }, impersonationExpiresAt: null }),
}))
vi.mock('vue-router', () => ({
  useRoute: () => ({ fullPath: '/' }),
  useRouter: () => ({ resolve: () => ({ href: '/' }) }),
}))
vi.mock('@/composables/useSwal', () => ({
  useSwal: () => ({ confirmAction: vi.fn(), showError: vi.fn(), showInfo: vi.fn() }),
}))

const { default: ImpersonationBanner } = await import('./ImpersonationBanner.vue')

let unmount: (() => void) | null = null
afterEach(() => {
  unmount?.()
  unmount = null
})

function render(locale: 'ko' | 'en') {
  const i18n = createI18n({ legacy: false, locale, messages: { ko, en } })
  const { root, app } = mountHost(ImpersonationBanner, {}, [i18n])
  unmount = () => app.unmount()
  // The full and short lines are both rendered; CSS shows one per breakpoint.
  const line = (className: string) => hostText(findHostNode(root, node => node.props.class === className)!)
  return { full: line('hidden sm:inline'), short: line('sm:hidden') }
}

describe('ImpersonationBanner', () => {
  it('separates the acting account name from the banner text in ko', () => {
    expect(render('ko')).toEqual({ full: '회원68 계정으로 활동 중', short: '회원68 계정' })
  })

  it('separates the acting account name from the banner text in en', () => {
    expect(render('en')).toEqual({ full: 'Acting as 회원68', short: 'As 회원68' })
  })
})
