import { beforeEach, describe, expect, it, vi } from 'vitest'
import { createPinia } from 'pinia'
import { defineComponent, ref } from 'vue'
import { findHostNode, findHostNodes, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'

const storage = new Map<string, string>()
const noop = () => {}

Object.defineProperty(globalThis, 'window', {
  value: {
    localStorage: {
      getItem: (key: string) => storage.get(key) ?? null,
      setItem: (key: string, value: string) => { storage.set(key, value) },
      removeItem: (key: string) => { storage.delete(key) },
    },
    matchMedia: () => ({ matches: false, addEventListener: noop, removeEventListener: noop }),
    addEventListener: noop,
    removeEventListener: noop,
  },
  configurable: true,
})
Object.defineProperty(globalThis, 'localStorage', { value: (globalThis as any).window.localStorage, configurable: true })
Object.defineProperty(globalThis, 'document', {
  value: { documentElement: { lang: '', classList: { add: noop, remove: noop, toggle: noop } }, addEventListener: noop, removeEventListener: noop },
  configurable: true,
})
Object.defineProperty(globalThis, 'navigator', {
  value: {
    language: 'ko-KR',
    userAgent: 'vitest',
    serviceWorker: { getRegistration: () => Promise.resolve(undefined), ready: new Promise(noop), controller: null },
  },
  configurable: true,
})

vi.mock('@/composables/useSwal', () => ({ useSwal: () => ({ showError: vi.fn(), toastSuccess: vi.fn() }) }))
vi.mock('@/composables/usePushNotification', () => ({
  usePushNotification: () => ({
    isSupported: ref(false),
    isEnabled: ref(false),
    permission: ref('default'),
    isSubscribed: ref(false),
    checkSupport: noop,
    checkEnabled: async () => {},
  }),
}))
vi.mock('@/components/common/PageHeader.vue', () => ({ default: defineComponent({ setup: () => () => null }) }))

const { i18n } = await import('@/i18n')
const { useLocaleStore } = await import('@/stores/locale')
const { default: SettingsView } = await import('./SettingsView.vue')

function settle() {
  return new Promise(resolve => setTimeout(resolve, 0))
}

async function mountSettings() {
  const pinia = createPinia()
  const store = useLocaleStore(pinia)
  store.initializeLocale()
  const { root, app } = mountHost(SettingsView, {}, [pinia, i18n])
  await settle()
  return { root, app, store }
}

function languageSection(root: HostNode) {
  return findHostNode(root, node => node.type === 'section' && hostText(node).includes(i18n.global.t('member.language.sectionTitle')))
}

function languageOption(root: HostNode, label: string) {
  return findHostNodes(languageSection(root)!, node => node.type === 'button').find(button => hostText(button).trim() === label)
}

describe('SettingsView language section', () => {
  beforeEach(() => {
    storage.clear()
  })

  it('marks the selected theme and language visually and for assistive technologies', async () => {
    const { root, app } = await mountSettings()
    for (const section of findHostNodes(root, node => node.type === 'section').slice(0, 2)) {
      const options = findHostNodes(section, node => node.type === 'button')
      expect(options.filter(node => node.props['aria-pressed'] === true)).toHaveLength(1)
      for (const option of options) {
        const check = findHostNode(option, node => String(node.props.class).includes('lucide-check'))
        expect(Boolean(check)).toBe(option.props['aria-pressed'])
      }
    }
    app.unmount()
  })

  it('offers every supported language in its own section', async () => {
    const { root, app } = await mountSettings()

    expect(hostText(root)).toContain(i18n.global.t('member.theme.sectionTitle'))
    expect(languageSection(root), 'language section').not.toBeNull()
    expect(hostText(languageSection(root)!)).toContain('언어 설정')
    expect(languageOption(root, '한국어')?.props['aria-pressed']).toBe(true)
    expect(languageOption(root, 'English')?.props['aria-pressed']).toBe(false)

    app.unmount()
  })

  it('applies and persists a choice through the shared locale store, like the header switcher', async () => {
    const { root, app, store } = await mountSettings()

    triggerHost(languageOption(root, 'English')!, 'onClick')
    await settle()
    expect(store.locale).toBe('en')
    expect(store.explicitLocale).toBe('en')
    expect(storage.get('dp-locale')).toBe('en')
    expect(hostText(languageSection(root)!)).toContain('Language')
    expect(languageOption(root, 'English')?.props['aria-pressed']).toBe(true)

    triggerHost(languageOption(root, '한국어')!, 'onClick')
    await settle()
    expect(store.locale).toBe('ko')
    expect(storage.get('dp-locale')).toBe('ko')

    app.unmount()
  })
})
