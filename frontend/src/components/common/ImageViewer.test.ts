import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { createRenderer, h, nextTick, ref, type RendererOptions } from 'vue'
import { fetchAuthenticatedImage } from '@/api/attachment'
import ImageViewer from './ImageViewer.vue'

vi.mock('@/api/attachment', () => ({ fetchAuthenticatedImage: vi.fn() }))
vi.mock('@/composables/useBodyScrollLock', () => ({ useBodyScrollLock: () => {} }))
vi.mock('@/composables/useEscapeKey', () => ({ useEscapeKey: () => {} }))
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => key }) }))

type Node = {
  type: string
  props: Record<string, unknown>
  children: Node[]
  parent: Node | null
  text?: string
  [layout: string]: unknown
}

function createNode(type: string): Node {
  return { type, props: {}, children: [], parent: null }
}

// ImageViewer teleports to "body", so this renderer resolves that target to a dedicated host node.
const body = createNode('body')
const options: RendererOptions<Node, Node> = {
  patchProp(node, key, _previous, next) { node.props[key] = next },
  insert(node, parent, anchor) {
    node.parent?.children.splice(node.parent.children.indexOf(node), 1)
    const anchorIndex = anchor ? parent.children.indexOf(anchor) : -1
    if (anchorIndex >= 0) parent.children.splice(anchorIndex, 0, node)
    else parent.children.push(node)
    node.parent = parent
  },
  remove(node) {
    node.parent?.children.splice(node.parent.children.indexOf(node), 1)
    node.parent = null
  },
  createElement: createNode,
  createText(text) { return { ...createNode('#text'), text } },
  createComment(text) { return { ...createNode('#comment'), text } },
  setText(node, text) { node.text = text },
  setElementText(node, text) { node.children = [{ ...createNode('#text'), text, parent: node }] },
  parentNode: (node) => node.parent,
  nextSibling(node) {
    return node.parent?.children[node.parent.children.indexOf(node) + 1] ?? null
  },
  querySelector: (selector) => (selector === 'body' ? body : null),
}
const renderer = createRenderer(options)

function findNode(node: Node, matches: (candidate: Node) => boolean): Node | null {
  if (matches(node)) return node
  for (const child of node.children) {
    const match = findNode(child, matches)
    if (match) return match
  }
  return null
}

function findImage(node: Node): Node | null {
  return findNode(node, (candidate) => candidate.type === 'img')
}

function findOverlay(): Node {
  const overlay = findNode(body, (candidate) => String(candidate.props.class ?? '').includes('fixed inset-0'))
  if (!overlay) throw new Error('overlay not rendered')
  return overlay
}

// A 1000×800 viewport with an 800×600 fitted image, as a browser would lay it out.
function layOutViewer() {
  Object.assign(findOverlay(), {
    clientWidth: 1000,
    clientHeight: 800,
    getBoundingClientRect: () => ({ left: 0, top: 0, width: 1000, height: 800 }),
  })
  Object.assign(findImage(body)!, { offsetLeft: 100, offsetTop: 50, offsetWidth: 800, offsetHeight: 600 })
}

function imageTransform() {
  return String((findImage(body)?.props.style as Record<string, unknown> | undefined)?.transform)
}

function imageTranslate() {
  const match = /translate\((-?[\d.]+)px, (-?[\d.]+)px\)/.exec(imageTransform())
  return { x: Number(match?.[1]), y: Number(match?.[2]) }
}

function windowListener(type: string) {
  const calls = vi.mocked(window.addEventListener).mock.calls as unknown as Array<[string, unknown]>
  return calls.find(([eventType]) => eventType === type)?.[1] as ((event: object) => void) | undefined
}

function pressKey(key: string) {
  windowListener('keydown')?.({ key, preventDefault: vi.fn() })
}

describe('ImageViewer image sources', () => {
  let app: ReturnType<typeof renderer.createApp> | null = null

  beforeEach(() => {
    body.children = []
    vi.mocked(fetchAuthenticatedImage).mockReset()
    vi.stubGlobal('window', { addEventListener: vi.fn(), removeEventListener: vi.fn() })
  })

  afterEach(() => {
    app?.unmount()
    app = null
    vi.unstubAllGlobals()
  })

  async function openViewer(images: Array<{ id: string; originalFilename: string; url?: string }>) {
    const isOpen = ref(false)
    app = renderer.createApp({ render: () => h(ImageViewer, { isOpen: isOpen.value, images }) })
    app.provide(Symbol.for('v-scx'), { modules: new Set<string>() })
    app.mount(createNode('root'))
    isOpen.value = true
    await nextTick()
    await Promise.resolve()
    await nextTick()
  }

  it('shows a provided local image without fetching it from the server', async () => {
    await openViewer([{ id: 'uppy-1', originalFilename: 'photo.png', url: 'blob:local-full' }])

    expect(fetchAuthenticatedImage).not.toHaveBeenCalled()
    expect(findImage(body)?.props.src).toBe('blob:local-full')
  })

  it('fetches the full image for a saved attachment', async () => {
    vi.mocked(fetchAuthenticatedImage).mockResolvedValue('blob:server-full')

    await openViewer([{ id: 'img-1', originalFilename: 'photo.png' }])

    expect(fetchAuthenticatedImage).toHaveBeenCalledWith('/api/attachments/img-1/download?inline=true')
    expect(findImage(body)?.props.src).toBe('blob:server-full')
  })

})

describe('ImageViewer zoom', () => {
  let app: ReturnType<typeof renderer.createApp> | null = null
  const images = [
    { id: 'local-1', originalFilename: 'first.png', url: 'blob:first' },
    { id: 'local-2', originalFilename: 'second.png', url: 'blob:second' },
  ]

  beforeEach(() => {
    body.children = []
    vi.stubGlobal('window', { addEventListener: vi.fn(), removeEventListener: vi.fn() })
  })

  afterEach(() => {
    app?.unmount()
    app = null
    vi.unstubAllGlobals()
  })

  async function openViewer() {
    const isOpen = ref(false)
    app = renderer.createApp({ render: () => h(ImageViewer, { isOpen: isOpen.value, images }) })
    app.provide(Symbol.for('v-scx'), { modules: new Set<string>() })
    app.mount(createNode('root'))
    isOpen.value = true
    await nextTick()
    layOutViewer()
    return isOpen
  }

  it('zooms with the keyboard and resets when the shown image changes', async () => {
    await openViewer()

    pressKey('+')
    await nextTick()
    expect(imageTransform()).toContain('scale(1.5)')

    pressKey('ArrowRight')
    await nextTick()
    expect(findImage(body)?.props.src).toBe('blob:second')
    expect(imageTransform()).toContain('scale(1)')
  })

  it('resets the zoom when the viewer is reopened', async () => {
    const isOpen = await openViewer()
    pressKey('+')
    await nextTick()

    isOpen.value = false
    await nextTick()
    isOpen.value = true
    await nextTick()

    expect(imageTransform()).toContain('scale(1)')
  })

  it('zooms with the wheel instead of scrolling the page', async () => {
    await openViewer()
    const preventDefault = vi.fn()

    const onWheel = findOverlay().props.onWheel as (event: Partial<WheelEvent>) => void
    onWheel({ deltaY: -100, deltaMode: 0, ctrlKey: false, clientX: 500, clientY: 350, preventDefault })
    await nextTick()

    expect(preventDefault).toHaveBeenCalled()
    expect(imageTransform()).not.toContain('scale(1)')
  })

  it('keeps a zoomed image inside the window after it is resized', async () => {
    await openViewer()
    const onWheel = findOverlay().props.onWheel as (event: Partial<WheelEvent>) => void
    // Zoom toward the image's top-left corner, which pans it right and down.
    onWheel({ deltaY: -500, deltaMode: 0, ctrlKey: false, clientX: 100, clientY: 50, preventDefault: vi.fn() })
    await nextTick()
    expect(imageTranslate().x).toBeGreaterThan(500)

    // A smaller window fits the image at 400×300, so that pan now overshoots its edge.
    Object.assign(findImage(body)!, { offsetLeft: 300, offsetTop: 200, offsetWidth: 400, offsetHeight: 300 })
    windowListener('resize')?.({})
    await nextTick()

    const scale = Number(/scale\(([\d.]+)\)/.exec(imageTransform())?.[1])
    expect(imageTranslate().x).toBeCloseTo((400 * scale) / 2 - 500)
  })

  function clickImage(event: Partial<MouseEvent> & { pointerType?: string } = {}) {
    const image = findImage(body)!
    const { pointerType = 'mouse', ...click } = event
    const pointer = { pointerId: 1, pointerType, button: 0, clientX: 600, clientY: 450, currentTarget: { setPointerCapture: vi.fn() } }
    ;(image.props.onPointerdown as (event: object) => void)(pointer)
    ;(image.props.onPointerup as (event: object) => void)(pointer)
    ;(image.props.onClick as (event: object) => void)({ detail: 1, clientX: 600, clientY: 450, ...click })
  }

  it('zooms in on the clicked point with a single mouse click and back out with another', async () => {
    await openViewer()

    clickImage()
    await nextTick()
    expect(imageTransform()).toContain('scale(2.5)')

    clickImage()
    await nextTick()
    expect(imageTransform()).toContain('scale(1)')
  })

  it('keeps the zoom from the first click of a double-click', async () => {
    await openViewer()

    clickImage()
    clickImage({ detail: 2 })
    await nextTick()

    expect(imageTransform()).toContain('scale(2.5)')
  })

  it('leaves a touch tap to the browser', async () => {
    await openViewer()

    clickImage({ pointerType: 'touch' })
    await nextTick()

    expect(imageTransform()).toContain('scale(1)')
  })

  it('does not swipe to another image while zoomed', async () => {
    await openViewer()
    pressKey('+')
    await nextTick()

    const overlay = findOverlay()
    ;(overlay.props.onTouchstart as (event: Partial<TouchEvent>) => void)({
      touches: [{ clientX: 300, clientY: 300 }] as unknown as TouchList,
    })
    ;(overlay.props.onTouchend as (event: Partial<TouchEvent>) => void)({
      changedTouches: [{ clientX: 100, clientY: 300 }] as unknown as TouchList,
    })
    await nextTick()

    expect(findImage(body)?.props.src).toBe('blob:first')
  })
})
