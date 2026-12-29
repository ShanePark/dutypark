import { describe, expect, it } from 'vitest'
import { screens } from '@/components/intro/showcaseMotion'
import ko from './messages/ko'
import en from './messages/en'

const messages = { ko, en }

describe.each(['ko', 'en'] as const)('guest introduction (%s)', locale => {
  const { features, hero } = messages[locale].intro

  it.each(screens)('introduces the %s screen', screen => {
    const { label, title, description } = features[screen]
    expect(label).toBeTruthy()
    expect(title).toBeTruthy()
    expect(title).not.toBe(label)
    expect(description).toMatch(/^[^!?]+\.$/)
  })

  it('names the current screen in preview and navigation labels', () => {
    for (const text of [hero.featureAlt, hero.featureAriaLabel, hero.zoom]) {
      expect(text).toContain('{title}')
    }
  })
})
