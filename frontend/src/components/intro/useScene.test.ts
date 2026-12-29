import { describe, expect, it } from 'vitest'
import { getSceneOffset, getSceneProgress } from './useScene'

describe('intro scene motion', () => {
  it('tracks the full passage and the shorter sticky interval separately', () => {
    expect(getSceneProgress(800, 2400, 800)).toEqual({ progress: 0, passage: 0 })
    expect(getSceneProgress(0, 2400, 800)).toEqual({ progress: 0, passage: 0.25 })
    expect(getSceneProgress(-800, 2400, 800)).toEqual({ progress: 0.5, passage: 0.5 })
    expect(getSceneProgress(-1600, 2400, 800)).toEqual({ progress: 1, passage: 0.75 })
    expect(getSceneProgress(-2400, 2400, 800)).toEqual({ progress: 1, passage: 1 })
  })

  it('clamps out-of-view scenes and handles short or hidden sections', () => {
    expect(getSceneProgress(2000, 2400, 800)).toEqual({ progress: 0, passage: 0 })
    expect(getSceneProgress(-3000, 2400, 800)).toEqual({ progress: 1, passage: 1 })
    expect(getSceneProgress(200, 400, 800)).toEqual({ progress: 0, passage: 0.5 })
    expect(getSceneProgress(0, 800, 800)).toEqual({ progress: 0, passage: 0.5 })
    expect(getSceneProgress(0, 0, 0)).toEqual({ progress: 0, passage: 0 })
    expect(getSceneProgress(-400, 800, 0)).toEqual({ progress: 0, passage: 0 })
  })

  it('lands jumps on the requested sticky frame without leaving the scene', () => {
    for (const height of [568, 844, 900]) {
      for (const fraction of [0, 0.35, 0.8, 1]) {
        const offset = getSceneOffset(fraction, 4 * height, height)
        expect(getSceneProgress(-offset, 4 * height, height).progress).toBeCloseTo(fraction)
      }
    }
    expect(getSceneOffset(-1, 2400, 800)).toBe(0)
    expect(getSceneOffset(2, 2400, 800)).toBe(1600)
    expect(getSceneOffset(1, 400, 800)).toBe(0)
  })
})
