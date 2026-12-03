/**
 * Zoom and pan math for the image viewer.
 *
 * The image is drawn with `transform: translate(x, y) scale(scale)` about its own centre, so an
 * image point p (relative to the fitted image's centre) appears at imageCenter + offset + scale * p.
 * Scale 1 is the fitted size, which is also the smallest zoom.
 */

export const MIN_ZOOM = 1
export const MAX_ZOOM = 6
export const ZOOM_STEP = 1.5
export const CLICK_ZOOM = 2.5

// Below this the image is treated as fitted, so repeated steps land exactly on 100%.
const FIT_EPSILON = 0.001
// exp(-deltaY * k): a 100 px mouse wheel notch is about ×1.22, and scrolling back undoes it.
const WHEEL_ZOOM_PER_PIXEL = 0.002
// Trackpad pinches arrive as ctrl + wheel with deltas a few pixels wide.
const PINCH_ZOOM_PER_PIXEL = 0.01
const WHEEL_LINE_HEIGHT = 33
const WHEEL_PAGE_HEIGHT = 800
const DOM_DELTA_LINE = 1
const DOM_DELTA_PAGE = 2

export interface Point {
  x: number
  y: number
}

export interface Size {
  width: number
  height: number
}

export interface ZoomState {
  scale: number
  /** Translation of the image centre from its fitted position, in viewport pixels. */
  x: number
  y: number
}

export interface ZoomGeometry {
  viewport: Size
  /** Centre of the fitted (unzoomed) image, in viewport coordinates. */
  imageCenter: Point
  /** Fitted (unzoomed) image size. */
  imageSize: Size
}

export const UNZOOMED: Readonly<ZoomState> = Object.freeze({ scale: MIN_ZOOM, x: 0, y: 0 })

function clamp(value: number, min: number, max: number) {
  return Math.min(Math.max(value, min), max)
}

export function clampScale(scale: number) {
  return clamp(scale, MIN_ZOOM, MAX_ZOOM)
}

function isFitted(scale: number) {
  return scale < MIN_ZOOM + FIT_EPSILON
}

function clampAxis(offset: number, fittedLength: number, scale: number, center: number, viewportLength: number) {
  const scaledLength = fittedLength * scale
  // Offsets at which the leading edge meets the viewport start and the trailing edge meets its end.
  const leadingAtStart = scaledLength / 2 - center
  const trailingAtEnd = viewportLength - center - scaledLength / 2
  if (scaledLength >= viewportLength) {
    return clamp(offset, trailingAtEnd, leadingAtStart)
  }
  // Smaller than the viewport: stay at the fitted position unless that would cross an edge.
  return clamp(0, leadingAtStart, trailingAtEnd)
}

export function clampOffset(state: ZoomState, geometry: ZoomGeometry): ZoomState {
  if (isFitted(state.scale)) return { ...UNZOOMED }
  const { viewport, imageCenter, imageSize } = geometry
  return {
    scale: state.scale,
    x: clampAxis(state.x, imageSize.width, state.scale, imageCenter.x, viewport.width),
    y: clampAxis(state.y, imageSize.height, state.scale, imageCenter.y, viewport.height),
  }
}

/** Zooms to `scale`, keeping the image point under `point` (viewport coordinates) where it is. */
export function zoomAt(state: ZoomState, scale: number, point: Point, geometry: ZoomGeometry): ZoomState {
  const target = clampScale(scale)
  if (isFitted(target)) return { ...UNZOOMED }
  const ratio = target / state.scale
  const fromCenterX = point.x - geometry.imageCenter.x
  const fromCenterY = point.y - geometry.imageCenter.y
  return clampOffset({
    scale: target,
    x: fromCenterX - ratio * (fromCenterX - state.x),
    y: fromCenterY - ratio * (fromCenterY - state.y),
  }, geometry)
}

export function panBy(state: ZoomState, dx: number, dy: number, geometry: ZoomGeometry): ZoomState {
  return clampOffset({ scale: state.scale, x: state.x + dx, y: state.y + dy }, geometry)
}

/** One toolbar or keyboard step in `direction` (1 in, -1 out) about the viewport centre. */
export function stepZoom(state: ZoomState, direction: 1 | -1, geometry: ZoomGeometry): ZoomState {
  const center = { x: geometry.viewport.width / 2, y: geometry.viewport.height / 2 }
  return zoomAt(state, state.scale * ZOOM_STEP ** direction, center, geometry)
}

export function canZoomIn(state: ZoomState) {
  return state.scale < MAX_ZOOM
}

export function canZoomOut(state: ZoomState) {
  return !isFitted(state.scale)
}

export function toggleClickZoom(state: ZoomState, point: Point, geometry: ZoomGeometry): ZoomState {
  if (!isFitted(state.scale)) return { ...UNZOOMED }
  return zoomAt(state, CLICK_ZOOM, point, geometry)
}

export function wheelZoomFactor(event: Pick<WheelEvent, 'deltaY' | 'deltaMode' | 'ctrlKey'>) {
  let delta = event.deltaY
  if (event.deltaMode === DOM_DELTA_LINE) delta *= WHEEL_LINE_HEIGHT
  else if (event.deltaMode === DOM_DELTA_PAGE) delta *= WHEEL_PAGE_HEIGHT
  const perPixel = event.ctrlKey ? PINCH_ZOOM_PER_PIXEL : WHEEL_ZOOM_PER_PIXEL
  return Math.exp(-delta * perPixel)
}
