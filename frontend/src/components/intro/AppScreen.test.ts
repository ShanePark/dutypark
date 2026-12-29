import { describe, expect, it, vi } from 'vitest'
import { nextTick, reactive } from 'vue'
import { createI18n } from 'vue-i18n'
import en from '@/i18n/messages/en'
import ko from '@/i18n/messages/ko'
import { findHostNodes, mountHost } from '@/test/hostRenderer'
import AppScreen from './AppScreen.vue'
import handset from './AppScreen.vue?raw'
import { screens } from './showcaseMotion'

const theme = reactive({ isDark: false })
vi.mock('@/stores/theme', () => ({ useThemeStore: () => theme }))

describe('intro screenshots', () => {
  it('uses one matte surface with concentric corners at any device width', () => {
    const styles = handset.slice(handset.indexOf('<style'))
    expect(styles).not.toMatch(/gradient\(|background-clip:|border:|\.dark\b|background:\s*white/)
    expect(styles).toMatch(/\.handset\s*\{[^}]*container-type:\s*inline-size/)
    const thickness = Number(styles.match(/padding:\s*([\d.]+)cqi/)?.[1])
    const radii = [...styles.matchAll(/border-radius:\s*([\d.]+)cqi/g)].map(match => Number(match[1]))
    expect(radii).toHaveLength(2)
    expect(radii[0]! - radii[1]!).toBeCloseTo(thickness)
  })

  it('centers a non-interactive Dynamic Island within the captured status bar', () => {
    const island = handset.match(/\.bezel::after\s*\{([^}]*)\}/)?.[1] ?? ''
    expect(handset).toMatch(/\.bezel\s*\{[^}]*position: relative/)
    expect(island).toContain("content: ''")
    expect(island).toContain('position: absolute')
    expect(island).toContain('pointer-events: none')
    expect(island).toContain('inset-inline: 0')
    expect(island).toContain('margin-inline: auto')
    expect(island).toContain('background: #000')
    expect(island).toContain('border-radius: 999px')
    expect(island).toContain('aspect-ratio: 126 / 37')
    const width = Number(island.match(/width:\s*([\d.]+)cqi/)?.[1])
    const top = Number(island.match(/top:\s*([\d.]+)cqi/)?.[1])
    expect(width * 440 / 94).toBeCloseTo(126, 1)
    expect((top - 3) * 440 / 94).toBeCloseTo(11, 1)
  })

  it.each(screens)('updates the %s capture and accessible label on theme and locale changes', async screen => {
    const messages = { ko, en }
    const i18n = createI18n({ legacy: false, locale: 'ko', messages })
    theme.isDark = false
    const { root, app } = mountHost(AppScreen, { screen }, [i18n])
    try {
      for (const [locale, dark, suffix] of [
        ['ko', false, ''],
        ['ko', true, '-dark'],
        ['en', true, '-dark'],
        ['en', false, ''],
      ] as const) {
        i18n.global.locale.value = locale
        theme.isDark = dark
        await nextTick()
        const images = findHostNodes(root, node => node.type === 'img')
        expect(images).toHaveLength(1)
        const [image] = images
        const { features, hero } = messages[locale].intro
        expect(image?.props.src).toContain(`/art/${locale}/${screen}${suffix}.webp`)
        expect(image?.props.alt).toBe(hero.featureAlt.replace('{title}', features[screen].label))
      }
    } finally {
      app.unmount()
    }
  })
})
