export const screens = ['calendar', 'team', 'social', 'todo', 'dday', 'home'] as const
export type Screen = (typeof screens)[number]

// Leave a short reading interval after the final screen arrives, before the stage unpins.
const duration = screens.length + 0.4
export const stopAt = (index: number) => (index + 1) / duration

export function reelAt(progress: number) {
  const position = Math.max(0, Math.min(progress, 1)) * duration
  const phase = Math.min(1, Math.max(0, (position - 0.1) / 0.8))
  return {
    intro: position < 0.5,
    index: Math.max(0, Math.round(position) - 1),
    closeUp: phase * phase * (3 - 2 * phase),
  }
}

export function slotFor(device: number, index: number) {
  const half = screens.length / 2
  return (device - index + half + screens.length) % screens.length - half
}

export type TourLayout = {
  viewport: number
  height: number
  articles?: number[]
}

export const articleInset = 74

export function resizeOffset(from: TourLayout, to: TourLayout, offset: number, enlarged?: Screen) {
  const distance = from.height - from.viewport
  const nextDistance = to.height - to.viewport
  if (!enlarged && offset > distance) {
    // Preserve how much of the CTA is visible once the stage unpins.
    return nextDistance + (offset - distance) * to.viewport / from.viewport
  }
  if (!enlarged && offset <= 0) return 0

  const progress = offset / distance
  if (!from.articles && !to.articles && !enlarged) return progress * nextDistance

  const frame = reelAt(progress)
  let index = frame.intro ? -1 : frame.index
  if (enlarged) {
    index = screens.indexOf(enlarged)
  } else if (from.articles) {
    index = from.articles.filter(top => top <= offset + from.viewport / 2).length - 1
    if (index >= 0 && to.articles) return offset + to.articles[index]! - from.articles[index]!
  }
  if (index < 0) return 0
  return to.articles ? to.articles[index]! - articleInset : stopAt(index) * nextDistance
}
