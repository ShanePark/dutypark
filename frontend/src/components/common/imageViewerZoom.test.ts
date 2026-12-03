import { describe, expect, it } from 'vitest'
import {
  CLICK_ZOOM,
  MAX_ZOOM,
  MIN_ZOOM,
  UNZOOMED,
  canZoomIn,
  canZoomOut,
  clampOffset,
  clampScale,
  panBy,
  stepZoom,
  toggleClickZoom,
  wheelZoomFactor,
  zoomAt,
  type ZoomGeometry,
} from './imageViewerZoom'

// A 1000×800 viewport with an 800×600 fitted image centred in it.
const geometry: ZoomGeometry = {
  viewport: { width: 1000, height: 800 },
  imageCenter: { x: 500, y: 400 },
  imageSize: { width: 800, height: 600 },
}

describe('clampScale', () => {
  it('keeps the scale between fit and the maximum', () => {
    expect(clampScale(0.5)).toBe(MIN_ZOOM)
    expect(clampScale(3)).toBe(3)
    expect(clampScale(20)).toBe(MAX_ZOOM)
  })
})

describe('zoomAt', () => {
  it('keeps the image point under the cursor in place', () => {
    const zoomed = zoomAt(UNZOOMED, 2, { x: 600, y: 500 }, geometry)

    expect(zoomed).toEqual({ scale: 2, x: -100, y: -100 })
    // The image point under the cursor is (cursor - centre - offset) / scale, before and after.
    expect((600 - 500 - zoomed.x) / zoomed.scale).toBe(100)
    expect((500 - 400 - zoomed.y) / zoomed.scale).toBe(100)
  })

  it('zooms relative to the current zoom', () => {
    const first = zoomAt(UNZOOMED, 2, { x: 600, y: 500 }, geometry)
    const second = zoomAt(first, 3, { x: 600, y: 500 }, geometry)

    expect(second.scale).toBe(3)
    expect((600 - 500 - second.x) / second.scale).toBeCloseTo(100)
  })

  it('returns to the fitted image at or below fit', () => {
    const zoomed = zoomAt(UNZOOMED, 3, { x: 900, y: 700 }, geometry)

    expect(zoomAt(zoomed, 0.5, { x: 100, y: 100 }, geometry)).toEqual(UNZOOMED)
    expect(zoomAt(zoomed, 1.0000001, { x: 100, y: 100 }, geometry)).toEqual(UNZOOMED)
  })

  it('never zooms past the maximum', () => {
    expect(zoomAt(UNZOOMED, 50, { x: 500, y: 400 }, geometry).scale).toBe(MAX_ZOOM)
  })
})

describe('clampOffset', () => {
  it('stops the image edge at the viewport edge when the image is larger', () => {
    // At 2× the image is 1600×1200: its edges may travel 300 px horizontally and 200 px vertically.
    expect(clampOffset({ scale: 2, x: 1000, y: 1000 }, geometry)).toEqual({ scale: 2, x: 300, y: 200 })
    expect(clampOffset({ scale: 2, x: -1000, y: -1000 }, geometry)).toEqual({ scale: 2, x: -300, y: -200 })
    expect(clampOffset({ scale: 2, x: 120, y: -80 }, geometry)).toEqual({ scale: 2, x: 120, y: -80 })
  })

  it('keeps an axis at its fitted centre while the image is smaller than the viewport on it', () => {
    const small: ZoomGeometry = { ...geometry, imageSize: { width: 400, height: 300 } }

    expect(clampOffset({ scale: 2, x: 250, y: -90 }, small)).toEqual({ scale: 2, x: 0, y: 0 })
  })

  it('nudges a smaller axis back inside the viewport', () => {
    // The fitted image sits above the viewport centre (captions below it). At 1.5× its 750 px height
    // would cross the top edge if it stayed centred at y = 300.
    const raised: ZoomGeometry = {
      viewport: { width: 1000, height: 800 },
      imageCenter: { x: 500, y: 300 },
      imageSize: { width: 400, height: 500 },
    }

    expect(clampOffset({ scale: 1.5, x: 0, y: 0 }, raised)).toEqual({ scale: 1.5, x: 0, y: 75 })
  })

  it('resets the offset at fit', () => {
    expect(clampOffset({ scale: 1, x: 40, y: 40 }, geometry)).toEqual(UNZOOMED)
  })
})

describe('panBy', () => {
  it('moves the zoomed image within its limits', () => {
    const zoomed = { scale: 2, x: 0, y: 0 }

    expect(panBy(zoomed, 50, -30, geometry)).toEqual({ scale: 2, x: 50, y: -30 })
    expect(panBy(zoomed, 900, 900, geometry)).toEqual({ scale: 2, x: 300, y: 200 })
  })

  it('does not move the fitted image', () => {
    expect(panBy(UNZOOMED, 50, 50, geometry)).toEqual(UNZOOMED)
  })
})

describe('stepZoom', () => {
  it('steps about the viewport centre and stops at the limits', () => {
    const zoomedIn = stepZoom(UNZOOMED, 1, geometry)
    expect(zoomedIn).toEqual({ scale: 1.5, x: 0, y: 0 })
    expect(stepZoom(zoomedIn, -1, geometry)).toEqual(UNZOOMED)
    expect(stepZoom({ scale: 5, x: 0, y: 0 }, 1, geometry).scale).toBe(MAX_ZOOM)
    expect(stepZoom(UNZOOMED, -1, geometry)).toEqual(UNZOOMED)
  })

  it('reports whether another step is possible', () => {
    expect(canZoomOut(UNZOOMED)).toBe(false)
    expect(canZoomIn(UNZOOMED)).toBe(true)
    expect(canZoomOut({ scale: MAX_ZOOM, x: 0, y: 0 })).toBe(true)
    expect(canZoomIn({ scale: MAX_ZOOM, x: 0, y: 0 })).toBe(false)
  })
})

describe('toggleClickZoom', () => {
  it('zooms in on the clicked point from fit', () => {
    const zoomed = toggleClickZoom(UNZOOMED, { x: 600, y: 450 }, geometry)

    expect(zoomed.scale).toBe(CLICK_ZOOM)
    expect((600 - 500 - zoomed.x) / zoomed.scale).toBeCloseTo(100)
    expect((450 - 400 - zoomed.y) / zoomed.scale).toBeCloseTo(50)
  })

  it('returns to fit when already zoomed', () => {
    expect(toggleClickZoom({ scale: 3, x: 100, y: 50 }, { x: 600, y: 450 }, geometry)).toEqual(UNZOOMED)
  })
})

describe('wheelZoomFactor', () => {
  const PIXEL = 0
  const LINE = 1
  const PAGE = 2

  it('zooms in when scrolling up and out when scrolling down', () => {
    expect(wheelZoomFactor({ deltaY: 0, deltaMode: PIXEL, ctrlKey: false })).toBe(1)
    expect(wheelZoomFactor({ deltaY: -100, deltaMode: PIXEL, ctrlKey: false })).toBeGreaterThan(1)
    expect(wheelZoomFactor({ deltaY: 100, deltaMode: PIXEL, ctrlKey: false })).toBeLessThan(1)
  })

  it('makes one mouse wheel notch a comfortable step', () => {
    const notch = wheelZoomFactor({ deltaY: -100, deltaMode: PIXEL, ctrlKey: false })

    expect(notch).toBeGreaterThan(1.1)
    expect(notch).toBeLessThan(1.4)
  })

  it('is symmetric so scrolling back returns to the same zoom', () => {
    const zoomIn = wheelZoomFactor({ deltaY: -100, deltaMode: PIXEL, ctrlKey: false })
    const zoomOut = wheelZoomFactor({ deltaY: 100, deltaMode: PIXEL, ctrlKey: false })

    expect(zoomIn * zoomOut).toBeCloseTo(1)
  })

  it('normalises line and page deltas to a similar step', () => {
    const lines = wheelZoomFactor({ deltaY: -3, deltaMode: LINE, ctrlKey: false })
    const page = wheelZoomFactor({ deltaY: -1, deltaMode: PAGE, ctrlKey: false })

    expect(lines).toBeGreaterThan(1.1)
    expect(lines).toBeLessThan(1.4)
    expect(page).toBeGreaterThan(lines)
  })

  it('treats a trackpad pinch (ctrl + small deltas) as more sensitive per pixel', () => {
    const pinch = wheelZoomFactor({ deltaY: -10, deltaMode: PIXEL, ctrlKey: true })
    const scroll = wheelZoomFactor({ deltaY: -10, deltaMode: PIXEL, ctrlKey: false })

    expect(pinch).toBeGreaterThan(scroll)
    expect(pinch).toBeLessThan(1.25)
  })
})
