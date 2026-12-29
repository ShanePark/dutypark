import { describe, expect, it } from 'vitest'
import { resizeOffset, reelAt, screens, slotFor, stopAt } from './showcaseMotion'
import { getSceneOffset, getSceneProgress } from './useScene'

describe('showcase scroll motion', () => {
  it('opens on the calendar with the home and team previews', () => {
    expect(screens).toEqual(['calendar', 'team', 'social', 'todo', 'dday', 'home'])
    for (const progress of [-0.1, 0]) {
      expect(reelAt(progress)).toEqual({ intro: true, index: 0, closeUp: 0 })
    }
    expect(slotFor(screens.length - 1, 0)).toBe(-1)
    expect(slotFor(1, 0)).toBe(1)
    expect(reelAt(stopAt(0) / 2).closeUp).toBeCloseTo(0.5)
  })

  it('lands each direct jump in a settled close-up even after rounding to pixels', () => {
    for (const height of [568, 667, 844, 900]) {
      const scene = Math.round(height * 5.4)
      screens.forEach((_, index) => {
        const target = Math.round(getSceneOffset(stopAt(index), scene, height))
        const { progress } = getSceneProgress(-target, scene, height)
        expect(reelAt(progress)).toEqual({ intro: false, index, closeUp: 1 })
      })
    }
  })

  it('returns to the opening fan when the scene is not scrollable', () => {
    for (const height of [0, 600, 900]) {
      const { progress } = getSceneProgress(-100, height, 900)
      expect(reelAt(progress)).toEqual({ intro: true, index: 0, closeUp: 0 })
    }
  })

  it('switches at the same midpoint in either direction without skipping a frame', () => {
    for (let index = 0; index < screens.length; index++) {
      const boundary = ((index ? stopAt(index - 1) : 0) + stopAt(index)) / 2
      for (const offset of [-0.0001, 0.0001, -0.0001]) {
        const state = reelAt(boundary + offset)
        expect(state.intro).toBe(index === 0 && offset < 0)
        expect(state.index).toBe(Math.max(0, offset < 0 ? index - 1 : index))
        expect(state.closeUp).toBeGreaterThanOrEqual(0)
        expect(state.closeUp).toBeLessThanOrEqual(1)
      }
    }
  })

  it('keeps one adjacent preview per side with wraparound on every screen', () => {
    screens.forEach((_, index) => {
      const slots = screens.map((_, device) => slotFor(device, index))
      expect(slots.filter(slot => Math.abs(slot) <= 1).sort()).toEqual([-1, 0, 1])
      expect(slots[index]).toBe(0)
      expect(slots[(index + screens.length - 1) % screens.length]).toBe(-1)
      expect(slots[(index + 1) % screens.length]).toBe(1)
    })
  })

  it('holds the last close-up through the exit toward the CTA', () => {
    const index = screens.length - 1
    expect(stopAt(index)).toBeLessThan(1)
    for (const progress of [stopAt(index), 1, 1.1]) {
      expect(reelAt(progress)).toEqual({ intro: false, index, closeUp: 1 })
    }
  })
})

describe('tour resize', () => {
  const desktop = { viewport: 900, height: 4860 }
  const shorter = { viewport: 700, height: 3780 }
  const landscape = { viewport: 390, height: 5400, articles: [80, 960, 1840, 2720, 3600, 4480] }

  it('preserves an in-between frame and the last feature as the viewport shrinks', () => {
    for (const progress of [0, 0.42, stopAt(2), stopAt(5)]) {
      expect(resizeOffset(desktop, shorter, progress * 3960)).toBeCloseTo(progress * 3080)
    }
  })

  it('switches between sticky frames and the article under the viewport center', () => {
    expect(resizeOffset(desktop, landscape, 0)).toBe(0)
    expect(resizeOffset(landscape, desktop, 0)).toBe(0)
    landscape.articles.forEach((top, index) => {
      expect(resizeOffset(desktop, landscape, stopAt(index) * 3960)).toBe(top - 74)
      expect(resizeOffset(landscape, desktop, top + 300)).toBeCloseTo(stopAt(index) * 3960)
    })
  })

  it('prioritizes the enlarged screen when the article under the center differs', () => {
    expect(resizeOffset(landscape, desktop, 3600, 'todo')).toBeCloseTo(stopAt(3) * 3960)
    expect(resizeOffset(desktop, landscape, 0, 'calendar')).toBe(6)
  })

  it('does not jump to the top of an article when only the linear viewport height changes', () => {
    expect(resizeOffset(landscape, { ...landscape, viewport: 370 }, 3100)).toBe(3100)
  })

  it('keeps the CTA in view after the stage unpins', () => {
    expect(resizeOffset(desktop, shorter, 4410)).toBe(3430)
    expect(resizeOffset(landscape, desktop, 5400)).toBe(4860)
  })
})
